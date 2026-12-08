module Island.Server.Relay
  ( pairWith
  , answerWith
  , offersFor
  ) where

import Control.Concurrent.STM (STM, TMVar, atomically, check, modifyTVar', newEmptyTMVarIO, orElse, readTVar, readTVarIO, registerDelay, takeTMVar, tryPutTMVar, writeTVar)
import Control.Exception (bracket)
import Control.Monad (unless, void, when)
import Data.ByteString qualified as ByteString
import Data.Foldable (traverse_)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Authority (Caller (..))
import Island.Core.Mesh (pairAllowed)
import Island.Core.Offers (place)
import Island.Server.Caller (limitedKeys)
import Island.Server.Config (Coordinator (..), Machine (..))
import Island.Server.Edge (Edge (..), Offer (..))
import Island.Server.Kem (ciphertextLength, publicKeyLength)
import Island.Server.Random (Random (..))
import Island.Server.Roster (approvedKeys, lockdown)
import Island.Server.Rotation (partyOf)
import Island.Server.Store (Store (..), Stored (..))
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

{- | A call's deadline (docs/reactive.md, clock 6): how long the edge waits for the other side of a relayed pairing to
answer before it gives the call up; the caller pairs again on its next event.
-}
answerWithin :: Int
answerWithin = 10_000_000

pairWith :: Edge -> Rpc.Context -> Wire.PairRequest -> IO Wire.PairResponse
pairWith edge context request = do
  (me, _, caller) <- partyOf edge context
  unless (caller `elem` [Approved, Hub]) (Rpc.throwRpc Rpc.PermissionDenied "only approved members pair")
  approved <- approvedKeys <$> readTVarIO edge.roster
  stored <- edge.store.everyone
  let everyone = Set.fromList (fmap (.publicKey) stored)
      peer = request ^. #peerKey
      known = peer == edge.config.hub.publicKey || Set.member peer (if lockdown edge.trust then approved else everyone)
  unless (known && peer /= me) (Rpc.throwRpc Rpc.NotFound "no approved member has this key")
  unless (pairAllowed edge.config.hub.publicKey (limitedKeys edge stored) me peer) (Rpc.throwRpc Rpc.PermissionDenied "a limited member pairs only with the hub")
  unless (ByteString.length (request ^. #kemPublicKey) == publicKeyLength) (Rpc.throwRpc Rpc.InvalidArgument "the key is not an ML-KEM-768 encapsulation key")
  offer <- edge.random.rotation
  answer <- newEmptyTMVarIO
  let held = Offer{offer, from = me, to = peer, kemPublic = request ^. #kemPublicKey, proof = ByteString.take 32 (request ^. #proof), issued = request ^. #issuedUnix, answer}
      placing = atomically do
        placed <- place offer held <$> readTVar edge.offers
        traverse_ (writeTVar edge.offers) placed
        pure (isJust placed)
      withdrawing placed = when placed (atomically (modifyTVar' edge.offers (Map.delete offer)))
      waiting placed = if placed then awaitAnswer answer else Rpc.throwRpc Rpc.Unavailable "the offer's number is taken; offer again"
  answered <- bracket placing withdrawing waiting
  maybe (Rpc.throwRpc Rpc.Unavailable "the other side did not answer") (\reply -> pure (defMessage & #kemCiphertext .~ reply ^. #kemCiphertext & #proof .~ reply ^. #proof & #ed25519Signature .~ reply ^. #ed25519Signature & #mlDsaSignature .~ reply ^. #mlDsaSignature)) answered

awaitAnswer :: TMVar Wire.AnswerRequest -> IO (Maybe Wire.AnswerRequest)
awaitAnswer answer = do
  timer <- registerDelay answerWithin
  atomically ((Just <$> takeTMVar answer) `orElse` (Nothing <$ (readTVar timer >>= check)))

answerWith :: Edge -> Rpc.Context -> Wire.AnswerRequest -> IO Wire.AnswerResponse
answerWith edge context request = do
  (me, _, caller) <- partyOf edge context
  unless (caller `elem` [Approved, Hub]) (Rpc.throwRpc Rpc.PermissionDenied "only approved members pair")
  waiting <- Map.lookup (request ^. #offer) <$> readTVarIO edge.offers
  case waiting of
    Just offer | offer.to == me && ByteString.length (request ^. #kemCiphertext) == ciphertextLength -> do
      atomically (void (tryPutTMVar offer.answer request))
      pure defMessage
    _ -> Rpc.throwRpc Rpc.NotFound "no offer for this device has this number"

offersFor :: Edge -> T.Text -> STM [Wire.PairOffer]
offersFor edge key = do
  waiting <- readTVar edge.offers
  pure [defMessage & #offer .~ offer.offer & #fromKey .~ offer.from & #kemPublicKey .~ offer.kemPublic & #proof .~ offer.proof & #issuedUnix .~ offer.issued | offer <- Map.elems waiting, offer.to == key]
