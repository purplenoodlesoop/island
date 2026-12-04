module Island.Server.Member
  ( Following (..)
  , Pins (..)
  , Flags (..)
  , follow
  ) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (mapConcurrently_, race)
import Control.Exception (throwIO)
import Control.Monad (forever, replicateM_, unless, void)
import Data.ByteString qualified as ByteString
import Data.Foldable (fold)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Island.Core.Candidate (islandWith)
import Island.Core.Keys (answerBytes, offerProof, paired)
import Island.Server.Catchup (catchUp, movedFrom, pairDirectly)
import Island.Server.Config (Trusting (..), readConfig)
import Island.Server.Env (Clock (..), Journal (..), systemClock, trySync)
import Island.Server.IslandService (IslandClient (..))
import Island.Server.Kem (decapsulate, keyPair)
import Island.Server.Kernel (netlinkWg)
import Island.Server.Link (Link (..), keepRotating)
import Island.Server.Lock (LockPublic (..), Signature (..), verify)
import Island.Server.Neighbours (Mesh (..), Tables (..), adopt, currentKey, handshakeOf, identityKey, meet, newTables, pairNeighbours, rollBack)
import Island.Server.Network (Network (..), NetworkMachine (..), encodeNetwork, loadNetwork, trustingOf)
import Island.Server.Reach (choose, located, route)
import Island.Server.Roster (checkTrust)
import Island.Server.Tagged (Edgeward (..), Remote (..), briefly, calling)
import Island.Server.Trust (trustOf)
import Island.Server.Wg (Wg (..), describeWgError)
import Lens.Family2 ((&), (.~), (^.))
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
  }

pinnedOf :: Pins -> IO Pinned
pinnedOf = \case
  Given Flags{..} -> do
    signing <- LockPublic <$> ByteString.readFile (hubSigning </> "ed25519.pub") <*> ByteString.readFile (hubSigning </> "ml-dsa.pub")
    trusting <- readConfig trustFile >>= either (throwIO . userError . T.unpack) pure
    pure Pinned{host, port, hubKey, edgeKey, signing, trusting, prefix = 24, machines = Map.empty, edgeward = Clear, descriptor = Nothing}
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
  tables <- newTables
  let remote = Remote{host, port, base = edgeBase, edgeward}
      link = Link{interface, edgeKey, coordinator = host, port, every, base = edgeBase, baseIsFallback = True, pending = Nothing, edgeward}
      trust = trustOf trusting
      hub = (trusting.hubAddress, trusting.deliverPort)
      mesh = Mesh{journal, wg = netlinkWg, interface, own, hubKey, remote = Just remote, signing, trust, hub, fixed = [hubKey, edgeKey], island = islandWith trusting.hubAddress prefix, machines, tables}
  either Just (const Nothing)
    <$> race
      (maybe (forever (threadDelay maxBound)) (movedFrom tables.roster) descriptor)
      ( mapConcurrently_
          id
          [ streaming (calling remote "WatchMembers" Nothing \watched -> watched.watchMembers defMessage (meet mesh))
          , forever (route mesh >> choose mesh >> replicateM_ 5 (threadDelay 1_000_000 >> route mesh))
          , forever (trySync (located mesh) >>= either (\failure -> journal.write ("the hub's directory was not read: " <> T.pack (show failure)) >> threadDelay 5_000_000) (const (threadDelay 10_000_000)))
          , forever (pairNeighbours mesh >> threadDelay 5_000_000)
          , forever (rollBack mesh >> threadDelay 15_000_000)
          , forever (void (trySync (catchUp trust journal hub (Just remote) tables.roster)) >> threadDelay 30_000_000)
          , keepRotating systemClock journal netlinkWg link
          , forever (pairWithHub mesh signing hubKey >> threadDelay (every * 1_000_000))
          ]
      )
 where
  streaming watch = forever do
    outcome <- trySync watch
    journal.write ("the members stream ended: " <> either (T.pack . show) (const "closed") outcome)
    threadDelay 2_000_000
  pairWithHub mesh signing hubKey = do
    let offered send = do
          (public, private) <- keyPair >>= either (throwIO . userError . show) pure
          current <- identityKey mesh hubKey
          now <- systemClock.now
          response <- send (defMessage & #peerKey .~ hubKey & #kemPublicKey .~ public & #issuedUnix .~ fromIntegral now & #proof .~ fold (current >>= \key -> offerProof key mesh.own hubKey public now))
          pure (public, private, response)
    outcome <- trySync do
      previous <- currentKey mesh hubKey
      (public, private, response) <- trySync (offered (pairDirectly mesh.hub)) >>= either (const (offered \offer -> maybe (throwIO (userError "no edge to relay the offer")) (\remote -> calling remote "Pair" briefly \paring -> paring.pair offer) mesh.remote)) pure
      genuine <- verify signing (answerBytes mesh.own hubKey public (response ^. #kemCiphertext)) Signature{ed25519 = response ^. #ed25519Signature, mlDsa = response ^. #mlDsaSignature}
      unless genuine (throwIO (userError "the hub's answer is not signed by the hub"))
      secret <- decapsulate private (response ^. #kemCiphertext) >>= either (throwIO . userError . show) pure
      either (throwIO . userError . show) (adopt mesh hubKey previous) (paired mesh.own hubKey secret)
    now <- systemClock.now
    handshake <- handshakeOf mesh hubKey
    either (\failure -> journal.write ("pairing with the hub failed: " <> T.pack (show failure) <> " (handshake " <> T.pack (show (now - handshake)) <> " s ago)")) pure outcome
