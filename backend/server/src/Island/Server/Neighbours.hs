module Island.Server.Neighbours
  ( Mesh (..)
  , Tables (..)
  , newTables
  , meet
  , pairNeighbours
  , rollBack
  , prune
  , forget
  , setPsk
  , currentKey
  , handshakeOf
  , adopt
  , identityKey
  , offers
  , neighbours
  , neighboursOf
  , publicOf
  , handshakes
  , report
  , changedBy
  ) where

import Control.Applicative ((<|>))
import Control.Concurrent.STM (TMVar, TVar, atomically, modifyTVar', newTMVarIO, newTVarIO, putTMVar, readTVar, readTVarIO, takeTMVar, writeTVar)
import Control.Exception (bracket_, throwIO)
import Control.Monad (unless, void, when)
import Data.ByteString qualified as ByteString
import Data.Foldable (fold, for_)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Candidate (Trial, chosen, observed, retryBackstop)
import Island.Core.Dump (Endpoint (..), PeerState (..))
import Island.Core.Keys (answerBytes, answerProof, identityProof, offerDigest, offerProof, paired)
import Island.Core.Roster (Admitted (..), Roster (..))
import Island.Core.WireGuard (Allowed, IpAddress)
import Island.Server.Catchup (catchUp, heard)
import Island.Server.Env (Clock (..), Journal (..), systemClock, trySync)
import Island.Server.IslandService (IslandClient (..))
import Island.Server.Kem (Encapsulated (..), decapsulate, encapsulate, keyPair)
import Island.Server.Lock (LockPublic)
import Island.Server.MachineService (MachineClient (..), withMachine)
import Island.Server.Roster (Trust, Verified (..))
import Island.Server.Sightings (verifyDirectory)
import Island.Server.Tagged (Remote, briefly, calling)
import Island.Server.Wg (Wg (..), WgError, describeWgError)
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire
import System.Entropy (getEntropy)

data Mesh = Mesh
  { journal :: Journal
  , wg :: Wg
  , interface :: T.Text
  , own :: T.Text
  , hubKey :: T.Text
  , remote :: Maybe Remote
  , signing :: LockPublic
  , trust :: Trust
  , hub :: (T.Text, Int)
  , fixed :: [T.Text]
  , island :: Allowed
  , machines :: Map.Map T.Text T.Text
  , limited :: Set.Set T.Text
  , tables :: Tables
  }

data Tables = Tables
  { start :: ByteString.ByteString
  , roster :: TVar (Maybe Verified)
  , pairs :: TVar (Map.Map T.Text T.Text)
  , endpoints :: TVar (Map.Map T.Text Endpoint)
  , answered :: TVar (Set.Set ByteString.ByteString)
  , routed :: TVar (Set.Set T.Text)
  , pending :: TVar (Map.Map T.Text (T.Text, Integer, T.Text))
  , confirmed :: TVar (Map.Map T.Text T.Text)
  , candidates :: TVar (Map.Map T.Text [Endpoint])
  , taking :: TVar (Map.Map T.Text Endpoint)
  , trials :: TVar (Map.Map T.Text Trial)
  , addresses :: TVar [IpAddress]
  , left :: TVar (Map.Map T.Text Integer)
  , failures :: TVar (Map.Map T.Text (Int, Integer))
  , observed :: TVar (Map.Map T.Text Endpoint)
  , starts :: TVar (Map.Map T.Text ByteString.ByteString)
  , restarts :: TVar (Set.Set T.Text)
  , keying :: TMVar ()
  -- ^ Held while a new key is adopted or a pending one rolled back, so neither undoes the other.
  }

newTables :: IO Tables
newTables =
  Tables
    <$> getEntropy 16
    <*> newTVarIO Nothing
    <*> newTVarIO Map.empty
    <*> newTVarIO Map.empty
    <*> newTVarIO Set.empty
    <*> newTVarIO Set.empty
    <*> newTVarIO Map.empty
    <*> newTVarIO Map.empty
    <*> newTVarIO Map.empty
    <*> newTVarIO Map.empty
    <*> newTVarIO Map.empty
    <*> newTVarIO []
    <*> newTVarIO Map.empty
    <*> newTVarIO Map.empty
    <*> newTVarIO Map.empty
    <*> newTVarIO Map.empty
    <*> newTVarIO Set.empty
    <*> newTMVarIO ()

neighbours :: Mesh -> IO (Map.Map T.Text T.Text)
neighbours mesh = do
  held <- readTVarIO mesh.tables.roster
  taking <- readTVarIO mesh.tables.taking
  pure (neighboursOf (mesh.own : mesh.fixed) mesh.limited (foldMap (.roster.members) held) (Map.restrictKeys mesh.machines (Map.keysSet taking)))

neighboursOf :: [T.Text] -> Set.Set T.Text -> [Admitted] -> Map.Map T.Text T.Text -> Map.Map T.Text T.Text
neighboursOf kept limited members machines =
  Map.filterWithKey (\key _ -> key `notElem` kept) (Map.fromList [(member.publicKey, member.address) | member <- members, Set.notMember member.address limited] <> machines)

publicOf :: Mesh -> T.Text -> IO (Maybe Endpoint)
publicOf mesh peer = do
  seen <- (<|>) . Map.lookup peer <$> readTVarIO mesh.tables.endpoints <*> (Map.lookup peer <$> readTVarIO mesh.tables.taking)
  local <- Map.findWithDefault [] peer <$> readTVarIO mesh.tables.candidates
  pure (seen >>= observed local)

install :: Mesh -> T.Text -> IO ()
install mesh peer = do
  key <- Map.lookup peer <$> readTVarIO mesh.tables.pairs
  trial <- Map.lookup peer <$> readTVarIO mesh.tables.trials
  public <- publicOf mesh peer
  states <- mesh.wg.peers mesh.interface
  let present = [at | Right listed <- [states], state <- listed, state.publicKey == peer, Just at <- [state.endpoint]]
  for_ key \psk -> setPsk mesh peer psk (if null present then fmap chosen trial <|> public else Nothing)

adopt :: Mesh -> T.Text -> Maybe T.Text -> T.Text -> IO ()
adopt mesh peer previous key = keyed mesh do
  now <- systemClock.now
  proven <- Map.lookup peer <$> readTVarIO mesh.tables.confirmed
  for_ (proven <|> previous) \old -> atomically (modifyTVar' mesh.tables.pending (Map.alter (\held -> Just (maybe old (\(kept, _, _) -> kept) held, now, key)) peer))
  if peer == mesh.hubKey
    then -- Restarted, not set in place: a handshake already sent on the previous key (a pairing just before a sleep, or
    -- one a moment ago) would otherwise hold the next for WireGuard's five-second retry. The link to home handshakes
    -- at once on the new key, as it would at its next rekey anyway.
      report mesh (mesh.wg.restartPeer mesh.interface peer key)
    else do
      atomically (modifyTVar' mesh.tables.pairs (Map.insert peer key))
      install mesh peer
  mesh.journal.write ((if peer == mesh.hubKey then "paired with the hub" else "paired with a neighbour ") <> (if peer == mesh.hubKey then "" else peer))

prune :: Mesh -> IO ()
prune mesh = do
  wanted <- neighbours mesh
  listed <- readTVarIO mesh.tables.pairs
  for_ (Map.keys (Map.difference listed wanted)) \gone -> do
    atomically do
      modifyTVar' mesh.tables.pairs (Map.delete gone)
      modifyTVar' mesh.tables.trials (Map.delete gone)
      modifyTVar' mesh.tables.left (Map.delete gone)
      modifyTVar' mesh.tables.failures (Map.delete gone)
    report mesh (mesh.wg.removePeer mesh.interface gone)

forget :: Mesh -> IO ()
forget mesh =
  mesh.wg.peers mesh.interface >>= \case
    Left failure -> mesh.journal.write (describeWgError failure)
    Right states -> for_ [state.publicKey | state <- states, state.publicKey `notElem` (mesh.own : mesh.fixed)] (report mesh . mesh.wg.removePeer mesh.interface)

meet :: Mesh -> Wire.WatchMembersResponse -> IO ()
meet mesh message = do
  now <- systemClock.now
  for_ (message ^. #maybe'roster) \signed -> do
    taken <- heard mesh.trust mesh.journal mesh.tables.roster signed
    unless taken (void (trySync (catchUp mesh.trust mesh.journal mesh.hub mesh.remote mesh.tables.roster)))
  seen <- maybe (pure Nothing) (verifyDirectory mesh.signing now) (message ^. #maybe'directory)
  for_ seen \directory -> do
    atomically (writeTVar mesh.tables.endpoints (Map.fromList [(entry ^. #publicKey, Endpoint{host = entry ^. #host, port = fromIntegral (entry ^. #port)}) | entry <- directory ^. #seen, entry ^. #publicKey /= mesh.own]))
    unless (T.null (directory ^. #hubHost)) do
      report mesh (mesh.wg.setEndpoint mesh.interface mesh.hubKey Endpoint{host = directory ^. #hubHost, port = fromIntegral (directory ^. #hubPort)} Nothing)
  prune mesh
  wanted <- neighbours mesh
  for_ (take 16 (message ^. #offers)) \offer -> do
    let from = offer ^. #fromKey
    fresh <- atomically do
      done <- readTVar mesh.tables.answered
      let digest = offerDigest (offer ^. #kemPublicKey)
          unseen = Set.notMember digest done
      when unseen (writeTVar mesh.tables.answered (Set.insert digest (if Set.size done > 1024 then Set.empty else done)))
      pure unseen
    current <- Map.lookup from <$> readTVarIO mesh.tables.confirmed
    identity <- identityKey mesh from
    let issued = fromIntegral (offer ^. #issuedUnix)
        proven = any (\key -> offerProof key from mesh.own (offer ^. #kemPublicKey) issued == Just (offer ^. #proof)) identity
    when (fresh && abs (now - issued) <= 30 && Map.member from wanted && proven) do
      outcome <- trySync do
        encapsulated <- encapsulate (offer ^. #kemPublicKey) >>= either (throwIO . userError . show) pure
        key <- either (throwIO . userError . show) pure (paired mesh.own from encapsulated.secret)
        let bytes = answerBytes from mesh.own (offer ^. #kemPublicKey) encapsulated.ciphertext
        for_ mesh.remote \remote -> void (calling remote "Answer" briefly \relay -> relay.answer (defMessage & #offer .~ offer ^. #offer & #kemCiphertext .~ encapsulated.ciphertext & #proof .~ fold (identity >>= (`answerProof` bytes))))
        adopt mesh from current key
      either (\failure -> mesh.journal.write ("a neighbour's pair offer was not answered: " <> T.pack (show failure))) pure outcome
  for_ (Map.keys wanted) (install mesh)

pairNeighbours :: Mesh -> IO ()
pairNeighbours mesh = do
  wanted <- neighbours mesh
  kept <- readTVarIO mesh.tables.pairs
  now <- systemClock.now
  waiting <- readTVarIO mesh.tables.failures
  again <- readTVarIO mesh.tables.restarts
  for_ [peer | peer <- Map.keys wanted, Map.notMember peer kept || Set.member peer again, offers mesh peer, all ((<= now) . snd) (Map.lookup peer waiting)] \peer -> do
    outcome <- trySync do
      (public, private) <- keyPair >>= either (throwIO . userError . show) pure
      previous <- currentKey mesh peer
      identity <- identityKey mesh peer
      let offer = defMessage & #peerKey .~ peer & #kemPublicKey .~ public & #issuedUnix .~ fromIntegral now & #proof .~ fold (identity >>= \key -> offerProof key mesh.own peer public now)
      response <- case (Map.lookup peer mesh.machines, mesh.remote) of
        (Just address, _) -> withMachine address (snd mesh.hub) \machine -> (^. #answer) <$> machine.pair (defMessage & #offer .~ offer)
        (Nothing, Just remote) -> calling remote "Pair" briefly \relay -> relay.pair offer
        (Nothing, Nothing) -> throwIO (userError "no way to reach the neighbour")
      let bytes = answerBytes mesh.own peer public (response ^. #kemCiphertext)
          proven = any (\key -> answerProof key bytes == Just (response ^. #proof)) identity
      unless proven (throwIO (userError "the answer carries no valid proof"))
      secret <- decapsulate private (response ^. #kemCiphertext) >>= either (throwIO . userError . show) pure
      either (throwIO . userError . show) (adopt mesh peer previous) (paired mesh.own peer secret)
    case outcome of
      Left failure -> do
        let failed = maybe 1 ((+ 1) . fst) (Map.lookup peer waiting)
        atomically (modifyTVar' mesh.tables.failures (Map.insert peer (failed, now + retryBackstop)))
        mesh.journal.write ("pairing with a neighbour failed: " <> T.pack (show failure) <> "; trying again on the next event, or in " <> T.pack (show retryBackstop) <> " s")
      Right () -> atomically do
        modifyTVar' mesh.tables.failures (Map.delete peer)
        modifyTVar' mesh.tables.restarts (Set.delete peer)

offers :: Mesh -> T.Text -> Bool
offers mesh peer = mesh.own < peer || Map.member peer mesh.machines

rollBack :: Mesh -> IO ()
rollBack mesh = keyed mesh do
  now <- systemClock.now
  waiting <- readTVarIO mesh.tables.pending
  seen <- handshakes mesh
  known <- readTVarIO mesh.tables.confirmed
  -- A key to home is installed by restarting the peer, which clears its handshake, so a handshake in the very second
  -- of the pairing followed the new key, provided it was read after the key: then the restart had already happened.
  -- A neighbour's key is set in place, where only a later second proves it.
  let followed peer handshake at = handshake > at || peer == mesh.hubKey && handshake > 0 && handshake == at
  for_ seen \(peer, seenFirst) -> do
    key <- currentKey mesh peer
    handshake <- if Map.member peer waiting then handshakeOf mesh peer else pure seenFirst
    let after = case Map.lookup peer waiting of
          Just (_, at, expected) -> followed peer handshake at && key == Just expected
          Nothing -> Map.notMember peer known && handshake > 0 && now - handshake < 120
    when after do
      for_ key (atomically . modifyTVar' mesh.tables.confirmed . Map.insert peer)
      atomically (modifyTVar' mesh.tables.pending (Map.delete peer))
  for_ (Map.toList waiting) \(peer, entry@(previous, at, _)) -> do
    handshake <- handshakeOf mesh peer
    -- Taken only if the pending key is still the one read above: a pairing that has since replaced it is not undone.
    taken <-
      atomically do
        still <- (== Just entry) . Map.lookup peer <$> readTVar mesh.tables.pending
        let due = still && not (followed peer handshake at) && now - at > 180
        when due (modifyTVar' mesh.tables.pending (Map.delete peer))
        pure due
    when taken do
      unless (peer == mesh.hubKey) (atomically (modifyTVar' mesh.tables.pairs (Map.insert peer previous)))
      -- Restarted, not set in place: a handshake sent on the rolled-back key would hold the next one for five seconds.
      report mesh (mesh.wg.restartPeer mesh.interface peer previous)
      mesh.journal.write ("no handshake followed the new key with " <> peer <> "; back to the previous one")

handshakeOf :: Mesh -> T.Text -> IO Integer
handshakeOf mesh peer = sum . lookup peer <$> handshakes mesh

handshakes :: Mesh -> IO [(T.Text, Integer)]
handshakes mesh =
  mesh.wg.peers mesh.interface >>= \case
    Left failure -> [] <$ mesh.journal.write (describeWgError failure)
    Right states -> pure [(state.publicKey, state.latestHandshake) | state <- states]

report :: Mesh -> IO (Either WgError ()) -> IO ()
report mesh action = action >>= either (mesh.journal.write . describeWgError) pure

identityKey :: Mesh -> T.Text -> IO (Maybe T.Text)
identityKey mesh peer =
  mesh.wg.privateKey mesh.interface >>= \case
    Left failure -> Nothing <$ mesh.journal.write (describeWgError failure)
    Right key -> pure case identityProof (T.strip key) peer of
      Right proof -> Just proof
      Left _ -> Nothing

currentKey :: Mesh -> T.Text -> IO (Maybe T.Text)
currentKey mesh peer =
  mesh.wg.presharedKeys mesh.interface >>= \case
    Left failure -> Nothing <$ mesh.journal.write (describeWgError failure)
    Right keys -> pure (Map.lookup peer keys)

setPsk :: Mesh -> T.Text -> T.Text -> Maybe Endpoint -> IO ()
setPsk mesh peer key endpoint = do
  report mesh (mesh.wg.setKey mesh.interface peer key)
  for_ endpoint \at -> report mesh (mesh.wg.setEndpoint mesh.interface peer at (Just 5))

{- | Runs what a directory or a members message brings, and says whether it changed anything routing or pairing read. A
message that changes none of it, as a stream's heartbeat, is no news: it wakes neither pass and gives no failed pairing a
try before an event that could make it succeed, or its backstop.
-}
changedBy :: Tables -> IO () -> IO Bool
changedBy tables handled = do
  before <- atomically held
  handled
  (/= before) <$> atomically held
 where
  held = do
    roster <- fmap (.roster.version) <$> readTVar tables.roster
    pairs <- readTVar tables.pairs
    endpoints <- readTVar tables.endpoints
    candidates <- readTVar tables.candidates
    seen <- readTVar tables.observed
    starts <- readTVar tables.starts
    pending <- readTVar tables.pending
    confirmed <- readTVar tables.confirmed
    restarts <- readTVar tables.restarts
    left <- readTVar tables.left
    taken <- readTVar tables.taking
    routed <- readTVar tables.routed
    pure (roster, pairs, endpoints, candidates, seen, (starts, pending, confirmed, restarts, left), (taken, routed))

keyed :: Mesh -> IO a -> IO a
keyed mesh = bracket_ (atomically (takeTMVar mesh.tables.keying)) (atomically (putTMVar mesh.tables.keying ()))
