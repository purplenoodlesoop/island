module Island.Server.Member
  ( Following (..)
  , Pins (..)
  , Flags (..)
  , follow
  ) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (mapConcurrently_, race)
import Control.Concurrent.STM (TVar, atomically, check, modifyTVar', newTVarIO, orElse, readTVar, readTVarIO, registerDelay, writeTVar)
import Control.Exception (throwIO)
import Control.Monad (forever, unless, when)
import Data.ByteString qualified as ByteString
import Data.Either (isRight)
import Data.Foldable (fold)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Island.Core.Candidate (islandWith, retryBackstop)
import Island.Core.Keys (answerBytes, offerProof, paired)
import Island.Core.Sampler (Transition (..), concerning, revives)
import Island.Core.Streams (reopenAfter, reopensAtOnce)
import Island.Server.Catchup (movedFrom, pairDirectly)
import Island.Server.Config (Trusting (..), readConfig)
import Island.Server.Env (Clock (..), Journal (..), systemClock, trySync)
import Island.Server.IslandService (IslandClient (..))
import Island.Server.Kem (decapsulate, keyPair)
import Island.Server.Kernel (netlinkWg)
import Island.Server.Link (Enrolling (..), Link (..), keepRotating, rejoinEdge)
import Island.Server.Lock (LockPublic (..), Signature (..), verify)
import Island.Server.MachineEvents (keepRoutingWith, quietFor, watchDirectory)
import Island.Server.Neighbours (Mesh (..), Tables (..), adopt, currentKey, handshakeOf, identityKey, meet, newTables, pairNeighbours, rollBack)
import Island.Server.Network (Network (..), NetworkMachine (..), encodeNetwork, loadNetwork, trustingOf)
import Island.Server.NetworkEvents (onNetworkEvents)
import Island.Server.Reach (choose, route)
import Island.Server.Roster (checkTrust)
import Island.Server.Sampler (Sampler, heard, keepSampling, listen, newSampler)
import Island.Server.Tagged (Edgeward (..), Remote (..), briefly, calling)
import Island.Server.Trust (trustOf)
import Island.Server.Tunneld.Wake (onResume)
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
  tables <- newTables
  let remote = Remote{host, port, base = edgeBase, edgeward}
      link = Link{interface, edgeKey, coordinator = host, port, every, base = edgeBase, baseIsFallback = True, pending = Nothing, edgeward, enrolment = (\(at, on) -> Enrolling{host = at, port = on, own}) <$> enrolAt}
      trust = trustOf trusting
      hub = (trusting.hubAddress, trusting.deliverPort)
      mesh = Mesh{journal, wg = netlinkWg, interface, own, hubKey, remote = Just remote, signing, trust, hub, fixed = [hubKey, edgeKey], island = islandWith trusting.hubAddress prefix, machines, limited = mempty, tables}
  sampler <- newSampler
  changed <- newTVarIO False
  news <- newTVarIO False
  membersAgain <- newTVarIO False
  hubAgain <- newTVarIO False
  routing <- listen sampler
  -- A network change or a wake from sleep: home's directory stream and the edge's members stream are opened again
  -- with what is true now, and home is paired with at once. Rejoining the edge is the link's own reaction to them.
  let event = atomically (writeTVar changed True >> writeTVar membersAgain True >> writeTVar hubAgain True)
      -- What woke the pass could make a failed pairing succeed, so it is tried now rather than at its backstop.
      retried hopeful = when hopeful (atomically (writeTVar tables.failures Map.empty))
  rejoinEdge journal netlinkWg link
  either Just (const Nothing)
    <$> race
      (maybe (forever (threadDelay maxBound)) (movedFrom tables.roster) descriptor)
      ( mapConcurrently_
          id
          [ keepSampling systemClock journal netlinkWg interface sampler
          , keepRotating systemClock journal netlinkWg sampler link
          , onNetworkEvents journal event
          , onResume journal event
          , watchMembers mesh remote edgeKey sampler membersAgain news
          , watchDirectory mesh sampler changed news
          , keepRoutingWith mesh (\hopeful -> route mesh >> choose mesh >> retried hopeful >> pairNeighbours mesh >> rollBack mesh) routing news
          , keepPairedWithHub mesh signing every sampler hubAgain
          ]
      )

{- | The edge's members stream: opened on start, again at once after one that served and lasted, and otherwise when the
link to the edge comes alive or moves, or on a network change or a wake. The coordinator speaks at least every 25 s,
so three times that in silence means the stream is gone. The one backstop, logged, is reopenAfter seconds.
-}
watchMembers :: Mesh -> Remote -> T.Text -> Sampler -> TVar Bool -> TVar Bool -> IO ()
watchMembers mesh remote edgeKey sampler again news = forever do
  atomically (writeTVar again False)
  served <- newTVarIO (0 :: Int)
  opened <- systemClock.now
  let stream = calling remote "WatchMembers" Nothing \watched -> watched.watchMembers defMessage \message -> do
        atomically (modifyTVar' served (+ 1))
        meet mesh message
        atomically (writeTVar news True)
  outcome <- race (atomically (readTVar again >>= check)) (race (quietFor 75 served) (trySync stream))
  closed <- systemClock.now
  healthy <- (> 0) <$> readTVarIO served
  case outcome of
    Left () -> mesh.journal.write "the network changed: opening the members stream again"
    Right ended -> do
      mesh.journal.write ("the members stream ended: " <> either (const "it went quiet") (either (T.pack . show) (const "closed")) ended)
      unless (reopensAtOnce healthy (closed - opened)) do
        listener <- listen sampler
        backstop <- registerDelay (fromIntegral reopenAfter * 1_000_000)
        let waiting =
              atomically ((Just <$> heard listener) `orElse` (Nothing <$ (readTVar again >>= check)) `orElse` (Just [] <$ (readTVar backstop >>= check))) >>= \case
                Just [] -> mesh.journal.write "no news of the link to the edge or the network; opening the members stream again"
                Just transitions | not (any (\transition -> concerning edgeKey transition && revives transition) transitions) -> waiting
                _ -> pure ()
        waiting

{- | Pairs with home on the key-freshness policy, every `every` seconds, and at once when the link to home goes silent,
or the device wakes or changes network. A failed pairing is tried again on the next of those or when the link to home
comes alive, with one logged backstop after retryBackstop seconds.
-}
keepPairedWithHub :: Mesh -> LockPublic -> Int -> Sampler -> TVar Bool -> IO ()
keepPairedWithHub mesh signing every sampler again = do
  listener <- listen sampler
  forever do
    atomically (writeTVar again False)
    succeeded <- pairWithHub mesh signing
    due <- registerDelay (if succeeded then every * 1_000_000 else fromIntegral retryBackstop * 1_000_000)
    let wanted transition = case transition of
          Silent key -> key == mesh.hubKey
          _ -> not succeeded && concerning mesh.hubKey transition && revives transition
        waiting =
          atomically ((Just <$> heard listener) `orElse` (Nothing <$ (readTVar again >>= check)) `orElse` (Just [] <$ (readTVar due >>= check))) >>= \case
            Just [] -> unless succeeded (mesh.journal.write "no event came after a failed pairing with the hub; trying again")
            Just transitions | not (any wanted transitions) -> waiting
            _ -> pure ()
    waiting

pairWithHub :: Mesh -> LockPublic -> IO Bool
pairWithHub mesh signing = do
  let hubKey = mesh.hubKey
      offered send = do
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
  either (\failure -> mesh.journal.write ("pairing with the hub failed: " <> T.pack (show failure) <> " (handshake " <> T.pack (show (now - handshake)) <> " s ago)")) pure outcome
  pure (isRight outcome)
