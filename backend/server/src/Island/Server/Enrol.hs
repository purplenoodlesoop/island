module Island.Server.Enrol
  ( enrolWith
  , throttle
  , refuse
  , rejoinWith
  ) where

import Control.Concurrent (withMVar)
import Control.Concurrent.STM (atomically, modifyTVar', readTVar, writeTVar)
import Control.Monad (unless, when)
import Data.Either.Extra (eitherToMaybe)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.ProtoLens (decodeMessage, defMessage, encodeMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Address (Address, allocateOrdinary, fixedAt, parseAddress, renderAddress)
import Island.Core.Invite (Attempt (..), Invitation (..), redeem)
import Island.Core.Keys (Enrolled (..), enrolled, seal, unseal)
import Island.Core.Mesh (label)
import Island.Core.Rejoin (Rejoin (..), checkRejoin)
import Island.Core.Roster (Policy (..), printableName)
import Island.Server.Caller (addressOf, limitedAddresses, poolOf, takenBy)
import Island.Server.Config (Coordinator (..), Machine (..))
import Island.Server.Edge (Edge (..), reconcileEdge)
import Island.Server.Env (Clock (..), Journal (..))
import Island.Server.Kem (Encapsulated (..), decapsulate)
import Island.Server.Messages (validKey)
import Island.Server.Roster (Trust (..))
import Island.Server.Rotation (encapsulateOrFail)
import Island.Server.Store (Store (..), Stored (..))
import Island.Server.Wg (Wg (..), describeWgError)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire
import System.Entropy (getEntropy)

enrolWith :: Edge -> Rpc.Context -> Wire.EnrolRequest -> IO Wire.EnrolResponse
enrolWith edge context request = do
  throttle edge (fromMaybe "unknown" (addressOf context))
  shared <- decapsulate edge.kem (request ^. #edgeKemCiphertext) >>= either (const refuse) pure
  secrets :: Wire.EnrolSecrets <- maybe refuse pure (unseal shared "island/v1 enrol request" (request ^. #sealed) >>= eitherToMaybe . decodeMessage)
  let key = secrets ^. #publicKey
      name = T.strip (secrets ^. #name)
  attempt <- case secrets ^. #maybe'invitation of
    Just (Wire.EnrolSecrets'Code code) -> pure (ByCode code)
    Just (Wire.EnrolSecrets'Pin pin) -> pure (ByPin pin)
    Nothing -> refuse
  labelled <- maybe refuse pure (label name)
  when (not (validKey key) || not (printableName name)) refuse
  encapsulated <- encapsulateOrFail edge (secrets ^. #kemPublicKey)
  keys <- either (const (Rpc.throwRpc Rpc.Internal "the edge could not derive keys")) pure (enrolled encapsulated.secret)
  now <- edge.clock.now
  redeemed <- atomically do
    (result, invitations) <- redeem now attempt <$> readTVar edge.invitations
    writeTVar edge.invitations invitations
    pure result
  invitation <- either (const refuse) pure redeemed
  everyone <- edge.store.everyone
  when (Set.member key edge.trust.policy.reservedKeys || any (\stored -> stored.publicKey == key || label stored.name == Just labelled) everyone) refuse
  address <- maybe (Rpc.throwRpc Rpc.ResourceExhausted "the island has no free address") pure (allocateFor edge everyone invitation.address)
  let stored = Stored{publicKey = key, name, address = renderAddress address, hubKey = "", edgeKey = keys.edge, edgeBase = keys.edge, joined = now, rejoined = 0}
  withMVar edge.writing \_ -> edge.store.admit stored
  reconcileEdge edge
  atomically (modifyTVar' edge.generation (+ 1) >> modifyTVar' edge.neighbourhood (+ 1))
  edge.journal.write ("enrolled " <> labelled <> " at " <> stored.address)
  let response = membership edge stored & #kemCiphertext .~ encapsulated.ciphertext
  nonce <- getEntropy 12
  pure (defMessage & #sealed .~ seal shared "island/v1 enrol reply" nonce (encodeMessage response))

rejoinWith :: Edge -> Rpc.Context -> Wire.RejoinRequest -> IO Wire.RejoinResponse
rejoinWith edge _ request = do
  now <- edge.clock.now
  let rejoin = Rejoin{publicKey = request ^. #publicKey, issued = fromIntegral (request ^. #issuedUnix), proof = request ^. #proof}
  taken <- withMVar edge.writing \_ -> do
    everyone <- edge.store.everyone
    case [stored | stored <- everyone, stored.publicKey == rejoin.publicKey] of
      stored : _ | Right () <- checkRejoin stored.edgeBase stored.rejoined now rejoin -> do
        edge.store.rejoin stored.publicKey rejoin.issued
        edge.wg.setKey edge.config.interface stored.publicKey stored.edgeBase >>= either (edge.journal.write . describeWgError) pure
        pure (Just stored)
      _ -> pure Nothing
  stored <- maybe refuse pure taken
  edge.journal.write ("the link to " <> stored.address <> " rejoined on its base key")
  pure defMessage

refuse :: IO a
refuse = Rpc.throwRpc Rpc.PermissionDenied "enrolment refused"

throttle :: Edge -> T.Text -> IO ()
throttle edge source = do
  now <- edge.clock.now
  allowed <- atomically do
    seen <- readTVar edge.attempts
    let fresh = Map.filter (\(first, _) -> now - first < 600) seen
        (since, count) = Map.findWithDefault (now, 0) source fresh
    writeTVar edge.attempts (Map.insert source (since, count + 1) fresh)
    pure (count < 10)
  unless allowed (Rpc.throwRpc Rpc.ResourceExhausted "too many enrolment attempts; try again later")

allocateFor :: Edge -> [Stored] -> Maybe T.Text -> Maybe Address
allocateFor edge everyone fixed = do
  pool <- poolOf edge
  let taken = takenBy edge everyone
  case fixed of
    Just text -> parseAddress text >>= eitherToMaybe . fixedAt pool taken
    Nothing -> eitherToMaybe (allocateOrdinary pool (limitedAddresses edge) taken)

membership :: Edge -> Stored -> Wire.Membership
membership edge stored =
  defMessage
    & #address .~ stored.address
    & #prefix .~ fromIntegral edge.config.prefix
    & #dns .~ edge.config.dns
    & #hub
      .~ ( defMessage
             & #publicKey .~ edge.config.hub.publicKey
             & #allowedIps .~ [subnet edge]
         )
    & #edge
      .~ ( defMessage
             & #publicKey .~ edge.config.edge.publicKey
             & #host .~ edge.config.edgeHost
             & #port .~ fromIntegral edge.config.edgePort
             & #allowedIps .~ [edge.config.edge.address <> "/32"]
         )
    & #coordinator .~ edge.config.edge.address <> ":" <> T.pack (show edge.config.listen)

subnet :: Edge -> T.Text
subnet edge = case T.splitOn "." edge.config.hub.address of
  [a, b, c, _] -> T.intercalate "." [a, b, c, "0"] <> "/" <> T.pack (show edge.config.prefix)
  _ -> edge.config.hub.address <> "/32"
