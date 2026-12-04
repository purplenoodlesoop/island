module Island.Server.Delivery
  ( delivery
  , accepted
  , watching
  ) where

import Control.Concurrent (threadDelay, withMVar)
import Control.Concurrent.STM (TVar, atomically, readTVarIO, writeTVar)
import Control.Monad (forever, when)
import Data.ByteString qualified as ByteString
import Data.Either.Extra (eitherToMaybe)
import Data.Foldable (find, for_)
import Data.ProtoLens (decodeMessage, defMessage, encodeMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Roster (Admitted (..), Roster (..))
import Island.Server.Answer (answerDirect, answerOffers)
import Island.Server.Caller (addressOf)
import Island.Server.Config (Agent (..))
import Island.Server.Env (Journal (..), trySync)
import Island.Server.History (historyAfter, historyBefore, keepHistory)
import Island.Server.Hub (Hub (..), admittedOf, applyMembers)
import Island.Server.HubService (HubServer (..))
import Island.Server.IslandService (IslandClient (..))
import Island.Server.Pairs (durably)
import Island.Server.Roster (Verified (..), lockdown, verifySigned)
import Island.Server.Sightings (directoryWith)
import Island.Server.Tagged (briefly, calling)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire
import System.FilePath ((</>))

delivery :: Hub -> TVar (Maybe Verified) -> HubServer
delivery hub current =
  HubServer
    { deliver = \_ request -> deliverWith hub current request
    , current = \_ _ -> (\held -> defMessage & #maybe'roster .~ fmap (.signed) held) <$> readTVarIO current
    , history = \_ request -> (\rosters -> defMessage & #rosters .~ rosters) <$> historyAfter hub (request ^. #after)
    , pair = pairDirect hub current
    , directory = directoryWith hub current
    }

pairDirect :: Hub -> TVar (Maybe Verified) -> Rpc.Context -> Wire.HubPairRequest -> IO Wire.HubPairResponse
pairDirect hub current context request = do
  members <- foldMap (.roster.members) <$> readTVarIO current
  member <- maybe (Rpc.throwRpc Rpc.PermissionDenied "this call is for island members") pure (find (\admitted -> Just admitted.address == addressOf context) members)
  let offered = request ^. #offer
      kem = offered ^. #kemPublicKey
      offer =
        defMessage
          & #offer .~ ByteString.foldl' (\acc byte -> acc * 256 + fromIntegral byte) 0 (ByteString.take 8 kem)
          & #fromKey .~ member.publicKey
          & #kemPublicKey .~ kem
          & #proof .~ offered ^. #proof
          & #issuedUnix .~ offered ^. #issuedUnix
  answer <- answerDirect hub (Set.singleton member.publicKey) offer
  case answer of
    Just answered ->
      pure
        ( defMessage
            & #answer
              .~ ( defMessage
                     & #kemCiphertext .~ answered ^. #kemCiphertext
                     & #proof .~ answered ^. #proof
                     & #ed25519Signature .~ answered ^. #ed25519Signature
                     & #mlDsaSignature .~ answered ^. #mlDsaSignature
                 )
        )
    Nothing -> Rpc.throwRpc Rpc.FailedPrecondition "the offer was refused"

deliverWith :: Hub -> TVar (Maybe Verified) -> Wire.DeliverRequest -> IO Wire.DeliverResponse
deliverWith hub current request = do
  before <- fmap (.roster.version) <$> readTVarIO current
  after <- accepted hub current (request ^. #roster)
  case after of
    Just verified
      | verified.signed ^. #roster /= request ^. #roster . #roster -> Rpc.throwRpc Rpc.FailedPrecondition "the roster was refused"
      | Just verified.roster.version /= before -> applyMembers hub verified.roster.members
      | otherwise -> pure ()
    Nothing -> Rpc.throwRpc Rpc.FailedPrecondition "the roster was refused"
  pure defMessage

accepted :: Hub -> TVar (Maybe Verified) -> Wire.SignedRoster -> IO (Maybe Verified)
accepted hub current signed = withMVar hub.accepting \_ -> do
  previous <- readTVarIO current
  if fmap (\verified -> verified.signed ^. #roster) previous == Just (signed ^. #roster)
    then pure previous
    else
      verifySigned hub.trust previous signed >>= \case
        Left problem -> do
          hub.journal.write ("a roster was refused: " <> T.pack (show problem))
          pure previous
        Right verified -> do
          durably (hub.config.state </> "roster") (encodeMessage signed)
          keepHistory hub verified
          atomically (writeTVar current (Just verified))
          hub.journal.write ("roster version " <> T.pack (show verified.roster.version) <> " accepted")
          pure (Just verified)

watching :: Hub -> TVar (Maybe Verified) -> IO ()
watching hub current = forever do
  outcome <- trySync (calling hub.remote "WatchPeers" Nothing \remote -> remote.watchPeers defMessage (received hub current))
  hub.journal.write ("the coordinator's stream ended: " <> either (T.pack . show) (const "closed") outcome)
  threadDelay 5_000_000

received :: Hub -> TVar (Maybe Verified) -> Wire.WatchPeersResponse -> IO ()
received hub current message = do
  members <-
    if lockdown hub.trust
      then
        traverse (accepted hub current) (message ^. #maybe'roster) >>= \case
          Just (Just verified) -> pure (Just verified.roster.members)
          _ -> pure Nothing
      else pure (Just (admittedOf hub message))
  for_ members (applyMembers hub)
  held <- readTVarIO current
  for_ held \verified -> do
    let edgeAt = maybe 0 (^. #version) (message ^. #maybe'roster >>= eitherToMaybe . decodeMessage . (^. #roster) :: Maybe Wire.Roster)
    when (edgeAt < verified.roster.version) do
      behind <- historyAfter hub edgeAt
      for_ behind \signed -> trySync (calling hub.remote "Sign" briefly \remote -> remote.sign (defMessage & #roster .~ signed))
    when (message ^. #earliest > 0) (historyBefore hub (message ^. #earliest) >>= handOlder hub)
  known <- maybe Set.empty (Set.fromList . fmap (.publicKey) . (.roster.members)) <$> readTVarIO current
  answerOffers hub (if lockdown hub.trust then known else Set.fromList (foldMap (fmap (.publicKey)) members)) (message ^. #offers)

handOlder :: Hub -> [Wire.SignedRoster] -> IO ()
handOlder hub = \case
  [] -> pure ()
  signed : older ->
    trySync (calling hub.remote "Keep" briefly \remote -> remote.keep (defMessage & #roster .~ signed)) >>= \case
      Left failure -> hub.journal.write ("the edge was not handed an older roster: " <> T.pack (show failure))
      Right _ -> do
        hub.journal.write ("handed the edge roster version " <> T.pack (show (maybe 0 (^. #version) (eitherToMaybe (decodeMessage (signed ^. #roster)) :: Maybe Wire.Roster))))
        handOlder hub older
