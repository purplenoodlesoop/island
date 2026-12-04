module Island.Server.Edge
  ( Edge (..)
  , Pending (..)
  , Party (..)
  , Offer (..)
  , Capabilities (..)
  , newEdge
  , reconcileEdge
  , watchSightings
  , healMembers
  , trustOf
  ) where

import Control.Concurrent (MVar, newMVar, threadDelay, withMVar)
import Control.Concurrent.STM (TMVar, TVar, atomically, modifyTVar', newTVarIO, readTVar, writeTVar)
import Control.Monad (forever, when, (>=>))
import Data.Bits (testBit)
import Data.ByteString qualified as ByteString
import Data.Foldable (find, for_)
import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Word (Word64)
import Island.Core.Address (Address (..), Pool (..), parseAddress)
import Island.Core.Dump (Endpoint, PeerState (..))
import Island.Core.Hub (Sighting, hubEndpoint, observe)
import Island.Core.Invite (Invitations)
import Island.Core.Peers (Plan (..), Wanted (..), plan)
import Island.Core.Roster (Policy (..))
import Island.Server.Config (Coordinator (..), Machine (..), Range (..))
import Island.Server.Env (Clock (..), Journal (..))
import Island.Server.Kem (Decapsulation)
import Island.Server.Random (Random)
import Island.Server.Roster (Trust (..), Verified, digestOf, lockKeyOf)
import Island.Server.Store (Store (..), Stored (..))
import Island.Server.Wg (Wg (..), describeWgError)
import Proto.Island.V1.Island qualified as Wire

data Edge = Edge
  { config :: Coordinator
  , clock :: Clock
  , journal :: Journal
  , wg :: Wg
  , store :: Store
  , random :: Random
  , trust :: Trust
  , invitations :: TVar Invitations
  , sighting :: TVar (Maybe Sighting)
  , generation :: TVar Int
  , endpoints :: TVar (Map.Map T.Text Endpoint)
  , neighbourhood :: TVar Int
  , rotations :: TVar (Map.Map T.Text Pending)
  , confirmed :: TVar (Map.Map T.Text Word64)
  , roster :: TVar (Maybe Verified)
  , offers :: TVar (Map.Map Word64 Offer)
  , proposal :: TVar (Maybe Wire.SignedRoster)
  , offeredNetworks :: TVar [ByteString.ByteString]
  , directory :: TVar (Maybe Wire.SignedDirectory)
  , attempts :: TVar (Map.Map T.Text (Integer, Int))
  , writing :: MVar ()
  , hubBase :: Maybe T.Text
  , kem :: Decapsulation
  }

data Pending = Pending
  { rotation :: Word64
  , key :: T.Text
  , expires :: Integer
  }

data Offer = Offer
  { offer :: Word64
  , from :: T.Text
  , to :: T.Text
  , kemPublic :: ByteString.ByteString
  , proof :: ByteString.ByteString
  , issued :: Int64
  , answer :: TMVar Wire.AnswerRequest
  }

data Party
  = MemberParty Stored
  | HubParty

data Capabilities = Capabilities
  { clock :: Clock
  , journal :: Journal
  , wg :: Wg
  , store :: Store
  , random :: Random
  , hubBase :: Maybe T.Text
  , current :: Maybe Verified
  , kem :: Decapsulation
  }

trustOf :: Coordinator -> Trust
trustOf config =
  Trust
    { policy =
        Policy
          { pool = Pool{first = address config.pool.first, last = address config.pool.last}
          , reservedKeys = Set.fromList (config.hub.publicKey : config.edge.publicKey : fmap (.publicKey) config.machines)
          , reservedAddresses = Set.fromList (config.hub.address : config.edge.address : fmap (.address) config.machines)
          , minVersion = sum config.minRosterVersion
          , pinnedDigest = digestOf config.rosterDigest
          }
    , genesis = mapMaybe lockKeyOf config.lockKeys
    }
 where
  address = fromMaybe (Address 0) . parseAddress

newEdge :: Coordinator -> Capabilities -> IO Edge
newEdge config Capabilities{..} = do
  invitations <- newTVarIO mempty
  sighting <- newTVarIO Nothing
  generation <- newTVarIO 0
  endpoints <- newTVarIO Map.empty
  neighbourhood <- newTVarIO 0
  rotations <- newTVarIO Map.empty
  confirmed <- newTVarIO Map.empty
  roster <- newTVarIO current
  offers <- newTVarIO Map.empty
  proposal <- newTVarIO Nothing
  offeredNetworks <- newTVarIO []
  directory <- newTVarIO Nothing
  attempts <- newTVarIO Map.empty
  writing <- newMVar ()
  let trust = trustOf config
  pure Edge{..}

reconcileEdge :: Edge -> IO ()
reconcileEdge edge = withMVar edge.writing \_ -> do
  everyone <- edge.store.everyone
  edge.wg.peers edge.config.interface >>= \case
    Left failure -> edge.journal.write (describeWgError failure)
    Right actual -> do
      let fixed = Set.fromList (edge.config.hub.publicKey : fmap (.publicKey) edge.config.machines)
          wanted = [Wanted{publicKey = stored.publicKey, address = stored.address, presharedKey = stored.edgeKey} | stored <- everyone, Set.notMember stored.publicKey edge.trust.policy.reservedKeys]
          steps = plan fixed wanted actual
      for_ steps.set (edge.wg.setPeer edge.config.interface >=> either (edge.journal.write . describeWgError) pure)
      for_ steps.remove (edge.wg.removePeer edge.config.interface >=> either (edge.journal.write . describeWgError) pure)

watchSightings :: Edge -> IO ()
watchSightings edge = forever do
  edge.wg.peers edge.config.interface >>= \case
    Left failure -> edge.journal.write (describeWgError failure)
    Right peers -> do
      now <- edge.clock.now
      changed <- atomically do
        previous <- readTVar edge.sighting
        let next = observe now (hubEndpoint edge.config.hub.publicKey peers) previous
        writeTVar edge.sighting next
        let fixed = edge.config.hub.publicKey : fmap (.publicKey) edge.config.machines
            seen = Map.fromList [(state.publicKey, endpoint) | state <- peers, state.publicKey `notElem` fixed, Just endpoint <- [state.endpoint]]
        known <- readTVar edge.endpoints
        when (seen /= known) do
          writeTVar edge.endpoints seen
          modifyTVar' edge.neighbourhood (+ 1)
        pure (if next /= previous then next else Nothing)
      for_ changed \_ -> edge.journal.write "the hub moved"
  threadDelay 2_000_000

healMembers :: Edge -> IO ()
healMembers edge = withMVar edge.writing \_ -> do
  now <- edge.clock.now
  everyone <- edge.store.everyone
  keys <- edge.wg.presharedKeys edge.config.interface
  states <- edge.wg.peers edge.config.interface
  for_ everyone \stored -> for_ (either (const Nothing) (find (\state -> state.publicKey == stored.publicKey)) states) \state -> do
    let current = either (const Nothing) (Map.lookup stored.publicKey) keys
        silent = now - (if state.latestHandshake == 0 then stored.joined else state.latestHandshake) > 300
        settle key = edge.wg.setKey edge.config.interface stored.publicKey key >>= either (edge.journal.write . describeWgError) pure
    when (stored.edgeKey /= stored.edgeBase) do
      when silent (settle (if testBit now 6 then stored.edgeBase else stored.edgeKey))
      when (not silent && current == Just stored.edgeBase) do
        edge.store.rekeyEdge stored.publicKey stored.edgeBase
        edge.journal.write ("the link to " <> stored.address <> " healed on its base key")
