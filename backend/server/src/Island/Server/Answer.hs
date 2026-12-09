module Island.Server.Answer
  ( answerOffers
  , answerDirect
  , keepRollingBack
  ) where

import Control.Applicative ((<|>))
import Control.Concurrent.STM (atomically, check, modifyTVar', newTVarIO, orElse, readTVar, readTVarIO, registerDelay, writeTVar)
import Control.Exception (throwIO)
import Control.Monad (forever, void, when, (>=>))
import Data.Either.Extra (eitherToMaybe, fromRight)
import Data.Foldable (find, fold, for_)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Dump (PeerState (..))
import Island.Core.Keys (answerBytes, answerProof, identityProof, offerDigest, offerProof, paired)
import Island.Server.Config (Agent (..))
import Island.Server.Env (Clock (..), Journal (..), systemClock, trySync)
import Island.Server.Hub (Hub (..))
import Island.Server.IslandService (IslandClient (..))
import Island.Server.Kem (Encapsulated (..), encapsulate)
import Island.Server.Lock (Signature (..), sign)
import Island.Server.Pairs (keepPending, updatePairs)
import Island.Server.Sampler (Sampler (..), heard, listen)
import Island.Server.Tagged (briefly, calling)
import Island.Server.Wg (Wg (..), describeWgError)
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire

answerOffers :: Hub -> Set.Set T.Text -> [Wire.PairOffer] -> IO ()
answerOffers _ _ [] = pure ()
answerOffers hub known offers = for_ (take 16 offers) (answerOne hub known Restart relay)
 where
  relay answer = void (calling hub.remote "Answer" briefly \remote -> remote.answer answer)

answerDirect :: Hub -> Set.Set T.Text -> Wire.PairOffer -> IO (Maybe Wire.AnswerRequest)
answerDirect hub known offer = do
  answered <- newIORef Nothing
  answerOne hub known InPlace (writeIORef answered . Just) offer
  readIORef answered

answerOne :: Hub -> Set.Set T.Text -> Setting -> (Wire.AnswerRequest -> IO ()) -> Wire.PairOffer -> IO ()
answerOne hub known setting deliver offer = do
  keys <- hub.wg.presharedKeys hub.config.interface
  now <- systemClock.now
  provenKey <- Map.lookup (offer ^. #fromKey) <$> readTVarIO hub.confirmed
  identity <- either (const Nothing) (eitherToMaybe . (`identityProof` (offer ^. #fromKey))) <$> hub.wg.privateKey hub.config.interface
  let from = offer ^. #fromKey
      current = either (const Nothing) (Map.lookup from) keys
      issued = fromIntegral (offer ^. #issuedUnix)
      timely = abs (now - issued) <= 30
      proven = any (\key -> offerProof key from hub.own (offer ^. #kemPublicKey) issued == Just (offer ^. #proof)) identity
  let digest = offerDigest (offer ^. #kemPublicKey)
      acceptable = timely && Set.member from known && proven
  fresh <- atomically do
    seen <- readTVar hub.answered
    let unseen = Set.notMember digest seen
    when (unseen && acceptable) (writeTVar hub.answered (Set.insert digest (if Set.size seen > 1024 then Set.empty else seen)))
    pure unseen
  when (fresh && Set.member from known && not acceptable) do
    hub.journal.write
      ( "a pair offer from "
          <> from
          <> " was refused: "
          <> T.intercalate ", " (fmap snd (filter fst [(not timely, "stale by " <> T.pack (show (now - issued)) <> " s"), (not proven, maybe "the hub's own key could not be read" (const "the proof does not match the two peers' keys") identity)]))
      )
  when (fresh && acceptable) do
    outcome <- trySync do
      encapsulated <- encapsulate (offer ^. #kemPublicKey) >>= either (throwIO . userError . show) pure
      key <- either (throwIO . userError . show) pure (paired hub.own from encapsulated.secret)
      let bytes = answerBytes from hub.own (offer ^. #kemPublicKey) encapsulated.ciphertext
      signature <- sign hub.signing bytes >>= maybe (throwIO (userError "the answer could not be signed")) pure
      switchTo hub Switch{from, key, fallback = provenKey <|> current, current, at = now, setting} $
        deliver
          ( defMessage
              & #offer .~ offer ^. #offer
              & #kemCiphertext .~ encapsulated.ciphertext
              & #proof .~ fold (identity >>= (`answerProof` bytes))
              & #ed25519Signature .~ signature.ed25519
              & #mlDsaSignature .~ signature.mlDsa
          )
      updatePairs hub.pairLock hub.config.state "pairs" hub.pairs (Map.insert from key)
    either (\failure -> hub.journal.write ("a pair offer was not answered: " <> T.pack (show failure))) (const (hub.journal.write ("paired with " <> from))) outcome

{- | A member's new key, with what it replaces: the key to fall back to if no handshake follows, the key WireGuard
holds now, and when the answer was made.
-}
data Switch = Switch
  { from :: T.Text
  , key :: T.Text
  , fallback :: Maybe T.Text
  , current :: Maybe T.Text
  , at :: Integer
  , setting :: Setting
  }

{- | How the hub puts a member's new key on its peer.

'Restart' removes and adds the peer on the new key, for an answer the edge carries: every session and every handshake
the old key made is gone with it, so the only handshake the hub can finish afterwards is one on the new key. It costs
little, since a member sends its offer through the edge only while its link to home is down.

'InPlace' sets the key on the live session, for an answer that travels on that session (Hub.Pair), which a new
pre-shared key does not end.
-}
data Setting = Restart | InPlace

{- | Sets a member's new key, then sends the answer that gives the member the same key. The key is set first: the member
restarts its link on the new key the moment it reads the answer, and an initiation that reached the hub still on the
previous key would wait out WireGuard's five-second retry.

The handshake read right after the key is set, to the nanosecond, is the key's baseline, and only a later handshake
confirms the key (keepRollingBack). The kernel stamps a handshake it answered only when the first data comes on it, and
the pre-shared key went into that handshake when it was answered, so one answered on the old key just before the key
was set can still pass the baseline. A restarted peer has no such handshake left: its baseline is none, and every later
handshake is on the new key. A key set in place keeps it: there the member's request came on a session the hub had
already stamped, and an old-key handshake passes the baseline only when the member began another one between sending
the request and the hub setting the key, which it does only on a rekey or after a wake or a network change, and those
make it pair again at once.

An answer that never left leaves the member where it was, so the hub is put back as it was at once: WireGuard on the key
it held, and the pending key and baseline as they were.
-}
switchTo :: Hub -> Switch -> IO () -> IO ()
switchTo hub switch send = do
  before <- Map.lookup switch.from <$> readTVarIO hub.pending
  baselineBefore <- Map.lookup switch.from <$> readTVarIO hub.baselines
  setOrSay switch.key >>= either (throwIO . userError . T.unpack . describeWgError) pure
  baseline <- eitherToMaybe <$> hub.wg.handshakeAt hub.config.interface switch.from
  atomically (modifyTVar' hub.baselines (Map.alter (const baseline) switch.from))
  -- The baseline is in place before the pending key shows, so rollBackOnce never judges this key by whole seconds.
  for_ switch.fallback \fallback -> keepPending hub.pairLock hub.config.state hub.pending (Map.alter (\held -> Just (maybe fallback (\(kept, _, _) -> kept) held, switch.at, switch.key)) switch.from)
  delivered <- trySync send
  for_ (either Just (const Nothing) delivered) \failure -> do
    for_ switch.current (setOrSay >=> either (hub.journal.write . describeWgError) pure)
    keepPending hub.pairLock hub.config.state hub.pending (Map.alter (const before) switch.from)
    atomically (modifyTVar' hub.baselines (Map.alter (const baselineBefore) switch.from))
    throwIO failure
 where
  setOrSay = case switch.setting of
    Restart -> hub.wg.restartPeer hub.config.interface switch.from
    InPlace -> hub.wg.setKey hub.config.interface switch.from

keepRollingBack :: Hub -> IO ()
keepRollingBack hub =
  listen hub.sampler >>= \listener -> forever do
    rollBackOnce hub
    waiting <- readTVarIO hub.pending
    now <- systemClock.now
    -- Driven by the sampler's handshakes and by new pending keys. The one backstop is the earliest pending key's
    -- deadline: no transition says a handshake did not come, so the agent looks again then and rolls back. A key
    -- already past its deadline that could not be rolled back waits for the next event, never on a timer.
    deadline <- case [due | (_, at, _) <- Map.elems waiting, let due = max at hub.started + 181 - now, due > 0] of
      [] -> newTVarIO False
      first : rest -> registerDelay (fromIntegral (foldl' min first rest) * 1_000_000)
    atomically (void (heard listener) `orElse` (readTVar hub.pending >>= check . (/= waiting)) `orElse` (readTVar deadline >>= check))

rollBackOnce :: Hub -> IO ()
rollBackOnce hub = do
  now <- systemClock.now
  states <- readTVarIO hub.sampler.latest
  keys <- hub.wg.presharedKeys hub.config.interface
  waiting <- readTVarIO hub.pending
  baselines <- readTVarIO hub.baselines
  -- Read after the keys: a handshake later than the key's baseline came after the key was set, so it is on that key.
  -- A key with no baseline (pending from before the agent started) is followed only in a later second.
  let followed peer (_, at, _) seconds = case Map.lookup peer baselines of
        Just baseline -> (> baseline) . fromRight 0 <$> hub.wg.handshakeAt hub.config.interface peer
        Nothing -> pure (seconds > at)
      settled peer seen = do
        keepPending hub.pairLock hub.config.state hub.pending (Map.update (\held -> if held == seen then Nothing else Just held) peer)
        atomically (modifyTVar' hub.baselines (Map.delete peer))
  for_ states \state -> for_ (either (const Nothing) (Map.lookup state.publicKey) keys) \key -> do
    proven <- Map.lookup state.publicKey <$> readTVarIO hub.confirmed
    after <- case Map.lookup state.publicKey waiting of
      Just seen@(_, _, expected) -> (&& key == expected) <$> followed state.publicKey seen state.latestHandshake
      Nothing -> pure (null proven && state.latestHandshake > 0 && now - state.latestHandshake < 120)
    when after do
      when (proven /= Just key) (updatePairs hub.pairLock hub.config.state "confirmed" hub.confirmed (Map.insert state.publicKey key))
      for_ (Map.lookup state.publicKey waiting) (settled state.publicKey)
  for_ (Map.toList waiting) \(peer, seen@(fallback, at, _)) -> do
    let handshake = maybe 0 (.latestHandshake) (find (\state -> state.publicKey == peer) states)
    unchanged <- (== Just seen) . Map.lookup peer <$> readTVarIO hub.pending
    came <- followed peer seen handshake
    when (not came && now - max at hub.started > 180 && unchanged) do
      hub.wg.setKey hub.config.interface peer fallback >>= either (hub.journal.write . describeWgError) pure
      updatePairs hub.pairLock hub.config.state "pairs" hub.pairs (Map.insert peer fallback)
      settled peer seen
      hub.journal.write ("no handshake followed the new key with " <> peer <> "; back to the last one that worked")
