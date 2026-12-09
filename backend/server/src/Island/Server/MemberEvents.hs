module Island.Server.MemberEvents
  ( watchMembers
  , keepPairedWithHub
  ) where

import Control.Concurrent.Async (race)
import Control.Concurrent.STM (TVar, atomically, check, modifyTVar', newTVarIO, orElse, readTVar, readTVarIO, registerDelay, writeTVar)
import Control.Exception (mask_, throwIO)
import Control.Monad (forever, unless, when)
import Data.Either (isRight)
import Data.Foldable (fold, for_, traverse_)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Island.Core.Candidate (retryBackstop)
import Island.Core.Keys (answerBytes, offerProof, paired)
import Island.Core.Sampler (Transition (..), concerning, revives)
import Island.Core.Streams (reopenAfter, reopensAtOnce)
import Island.Server.Catchup (pairDirectly)
import Island.Server.Env (Clock (..), Journal (..), systemClock, trySync)
import Island.Server.IslandService (IslandClient (..))
import Island.Server.Kem (decapsulate, keyPair)
import Island.Server.Lock (LockPublic (..), Signature (..), verify)
import Island.Server.MachineEvents (quietFor)
import Island.Server.Neighbours (Mesh (..), adopt, changedBy, currentKey, handshakeOf, identityKey, meet, report, rollBack)
import Island.Server.Sampler (Sampler, heard, listen)
import Island.Server.Tagged (briefly, calling)
import Island.Server.Wg (Wg (..))
import Lens.Family2 ((&), (.~), (^.))

{- | The edge's members stream: opened on start, again at once after one that served and lasted, and otherwise when the
link to the edge comes alive or moves, or on a network change or a wake. The coordinator speaks at least every 25 s,
so three times that in silence means the stream is gone. The one backstop, logged, is reopenAfter seconds.
-}
watchMembers :: Mesh -> T.Text -> Sampler -> TVar Bool -> TVar Bool -> IO ()
watchMembers mesh edgeKey sampler again news = for_ mesh.remote \remote -> forever do
  atomically (writeTVar again False)
  served <- newTVarIO (0 :: Int)
  opened <- systemClock.now
  let stream = calling remote "WatchMembers" Nothing \watched -> watched.watchMembers defMessage \message -> do
        atomically (modifyTVar' served (+ 1))
        -- A heartbeat that changes nothing is no news (changedBy).
        fresh <- changedBy mesh.tables (meet mesh message)
        when fresh (atomically (writeTVar news True))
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
  let go woken = do
        atomically (writeTVar again False)
        -- A key to home that no handshake followed in time (one paired just before a sleep) is rolled back first, so the
        -- pairing does not start its handshake on a key that is about to be replaced and wait out WireGuard's retry.
        rollBack mesh
        -- After a wake or a network change the link to home starts afresh on its key: a handshake sent before the sleep
        -- or on the old network keeps WireGuard's five-second retry, whose clock stands still while the device sleeps,
        -- and would hold the pairing's first packet until it runs out.
        when woken (currentKey mesh mesh.hubKey >>= traverse_ (report mesh . mesh.wg.restartPeer mesh.interface mesh.hubKey))
        -- A wake or a network change during a pairing ends it and starts afresh: the pairing in flight was sent on the
        -- old network, or just before the sleep, and its connection would wait out TCP's retries.
        race (atomically (readTVar again >>= check)) (pairWithHub mesh signing) >>= \case
          Left () -> go True
          Right succeeded -> do
            due <- registerDelay (if succeeded then every * 1_000_000 else fromIntegral retryBackstop * 1_000_000)
            let wanted transition = case transition of
                  Silent key -> key == mesh.hubKey
                  _ -> not succeeded && concerning mesh.hubKey transition && revives transition
                waiting =
                  atomically ((Just <$> heard listener) `orElse` (Nothing <$ (readTVar again >>= check)) `orElse` (Just [] <$ (readTVar due >>= check))) >>= \case
                    Just [] -> False <$ unless succeeded (mesh.journal.write "no event came after a failed pairing with the hub; trying again")
                    Just transitions | not (any wanted transitions) -> waiting
                    Just _ -> pure False
                    Nothing -> pure True
            waiting >>= go
  go False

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
    -- Whole or not at all: a wake that cancels the pairing never leaves a key half adopted.
    either (throwIO . userError . show) (mask_ . adopt mesh hubKey previous) (paired mesh.own hubKey secret)
  now <- systemClock.now
  handshake <- handshakeOf mesh hubKey
  either (\failure -> mesh.journal.write ("pairing with the hub failed: " <> T.pack (show failure) <> " (handshake " <> T.pack (show (now - handshake)) <> " s ago)")) pure outcome
  pure (isRight outcome)
