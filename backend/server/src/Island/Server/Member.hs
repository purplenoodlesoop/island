module Island.Server.Member
  ( Following (..)
  , Pins (..)
  , Flags (..)
  , follow
  ) where

import Control.Concurrent (newMVar, threadDelay)
import Control.Concurrent.Async (mapConcurrently_, race)
import Control.Concurrent.STM (atomically, check, newTVarIO, readTVar, writeTVar)
import Control.Exception (throwIO)
import Control.Monad (forever, when)
import Data.ByteString qualified as ByteString
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Island.Core.Candidate (islandWith)
import Island.Server.Catchup (movedFrom)
import Island.Server.Config (Trusting (..), readConfig)
import Island.Server.Env (Journal (..), systemClock)
import Island.Server.Kernel (netlinkWg)
import Island.Server.Link (Enrolling (..), Link (..), keepRotating, rejoinEdge)
import Island.Server.Lock (LockPublic (..))
import Island.Server.MachineEvents (keepRoutingWith, watchDirectory)
import Island.Server.MemberEvents (keepPairedWithHub, watchMembers)
import Island.Server.Neighbours (Mesh (..), Tables (..), newTables, pairNeighbours, rollBack)
import Island.Server.Network (Network (..), NetworkMachine (..), encodeNetwork, loadNetwork, trustingOf)
import Island.Server.NetworkEvents (onNetworkEvents, onResume)
import Island.Server.Reach (choose, route)
import Island.Server.Roster (checkTrust)
import Island.Server.Sampler (keepSampling, listen, newSampler)
import Island.Server.Tagged (Edgeward (..), Remote (..))
import Island.Server.Trust (trustOf)
import Island.Server.Wg (Wg (..), describeWgError, serialized)
import System.FilePath ((</>))

data Flags = Flags
  { host :: T.Text
  , port :: Int
  , hubKey :: T.Text
  , edgeKey :: T.Text
  , hubSigning :: FilePath
  , trustFile :: FilePath
  }

data Pins
  = Given Flags
  | Described FilePath

data Following = Following
  { pins :: Pins
  , interface :: T.Text
  , edgeBase :: T.Text
  , every :: Int
  }

data Pinned = Pinned
  { host :: T.Text
  , port :: Int
  , hubKey :: T.Text
  , edgeKey :: T.Text
  , signing :: LockPublic
  , trusting :: Trusting
  , prefix :: Int
  , machines :: Map.Map T.Text T.Text
  , edgeward :: Edgeward
  , descriptor :: Maybe ByteString.ByteString
  , enrolAt :: Maybe (T.Text, Int)
  }

pinnedOf :: Pins -> IO Pinned
pinnedOf = \case
  Given Flags{..} -> do
    signing <- LockPublic <$> ByteString.readFile (hubSigning </> "ed25519.pub") <*> ByteString.readFile (hubSigning </> "ml-dsa.pub")
    trusting <- readConfig trustFile >>= either (throwIO . userError . T.unpack) pure
    pure Pinned{host, port, hubKey, edgeKey, signing, trusting, prefix = 24, machines = Map.empty, edgeward = Clear, descriptor = Nothing, enrolAt = Nothing}
  Described path -> do
    network <- loadNetwork path
    pure
      Pinned
        { host = network.edgeAddress
        , port = fromIntegral network.coordinatorPort
        , hubKey = network.hubKey
        , edgeKey = network.edgeKey
        , signing = network.hubSigning
        , trusting = trustingOf network
        , prefix = fromIntegral network.prefix
        , machines = Map.fromList [(machine.publicKey, machine.address) | machine <- network.machines]
        , edgeward = if ByteString.null network.certificate then Clear else PinnedTo network.certificate
        , descriptor = Just (encodeNetwork network)
        , enrolAt = Just (network.host, fromIntegral network.port)
        }

follow :: Journal -> Following -> IO ()
follow journal following =
  followOnce journal following >>= \case
    Nothing -> pure ()
    Just bytes -> case following.pins of
      Described path -> do
        ByteString.writeFile path bytes
        journal.write "the roster names another network descriptor: following it"
        follow journal following
      Given _ -> pure ()

followOnce :: Journal -> Following -> IO (Maybe ByteString.ByteString)
followOnce journal Following{..} = do
  Pinned{..} <- pinnedOf pins
  either (throwIO . userError . T.unpack) pure (checkTrust trusting.lockKeys trusting.recoveryKey trusting.rosterDigest)
  own <- netlinkWg.ownKey interface >>= either (throwIO . userError . T.unpack . describeWgError) pure
  -- The loops below change the same peers; one change at a time, so a restarted peer undoes no other loop's change.
  kernel <- (`serialized` netlinkWg) <$> newMVar ()
  issued <- newMVar 0
  tables <- newTables
  let remote = Remote{host, port, base = edgeBase, edgeward}
      link = Link{interface, edgeKey, coordinator = host, port, every, base = edgeBase, baseIsFallback = True, pending = Nothing, edgeward, enrolment = (\(at, on) -> Enrolling{host = at, port = on, own, issued}) <$> enrolAt}
      trust = trustOf trusting
      hub = (trusting.hubAddress, trusting.deliverPort)
      mesh = Mesh{journal, wg = kernel, interface, own, hubKey, remote = Just remote, signing, trust, hub, fixed = [hubKey, edgeKey], island = islandWith trusting.hubAddress prefix, machines, limited = mempty, tables}
  sampler <- newSampler
  changed <- newTVarIO False
  news <- newTVarIO False
  membersAgain <- newTVarIO False
  hubAgain <- newTVarIO False
  routing <- listen sampler
  pairing <- listen sampler
  routeNews <- newTVarIO False
  pairNews <- newTVarIO False
  -- A network change or a wake from sleep: home's directory stream and the edge's members stream are opened again
  -- with what is true now, home is paired with at once, and a failed neighbour pairing is tried again. Rejoining the
  -- edge is the link's own reaction to them.
  let event = atomically (writeTVar changed True >> writeTVar membersAgain True >> writeTVar hubAgain True >> writeTVar news True)
      -- What woke the pass could make a failed pairing succeed, so it is tried now rather than at its backstop.
      retried hopeful = when hopeful (atomically (writeTVar tables.failures Map.empty))
  rejoinEdge journal kernel link
  either Just (const Nothing)
    <$> race
      (maybe (forever (threadDelay maxBound)) (movedFrom tables.roster) descriptor)
      ( mapConcurrently_
          id
          [ keepSampling systemClock journal netlinkWg interface sampler
          , keepRotating systemClock journal kernel sampler link
          , onNetworkEvents journal event
          , onResume journal event
          , watchMembers mesh edgeKey sampler membersAgain news
          , watchDirectory mesh sampler changed news
          , -- News wakes both loops below. Pairing calls the neighbour or the edge, so it runs apart from routing,
            -- which reads only local state and must follow a handshake at once.
            forever (atomically (readTVar news >>= check >> writeTVar news False >> writeTVar routeNews True >> writeTVar pairNews True))
          , keepRoutingWith mesh (const (route mesh >> choose mesh >> rollBack mesh)) routing routeNews
          , keepRoutingWith mesh (\hopeful -> retried hopeful >> pairNeighbours mesh) pairing pairNews
          , keepPairedWithHub mesh signing every sampler hubAgain
          ]
      )
