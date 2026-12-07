module Island.Server.Sightings
  ( Sighting (..)
  , View (..)
  , Drained (..)
  , signView
  , sightingsOf
  , verifyDirectory
  , viewOf
  , directoryWith
  , reachable
  , shownTo
  , islandOf
  ) where

import Control.Applicative ((<|>))
import Control.Concurrent.STM (TVar, atomically, modifyTVar', readTVarIO)
import Data.ByteString qualified as ByteString
import Data.Either (fromRight)
import Data.Either.Extra (eitherToMaybe)
import Data.Foldable (find)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.ProtoLens (decodeMessage, defMessage, encodeMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Word (Word64)
import Island.Core.Candidate (accepted, candidatesOf, islandWith)
import Island.Core.Dump (Endpoint (..), PeerState (..))
import Island.Core.Mesh (partners)
import Island.Core.Roster (Admitted (..), Roster (..), directoryBytes, rosterDigest)
import Island.Core.WireGuard (Allowed)
import Island.Server.Caller (addressOf)
import Island.Server.Config (Agent (..), AgentDrain (..), Machine (..), Service (..))
import Island.Server.DrainFiles (drainPublic)
import Island.Server.Env (Clock (..), systemClock)
import Island.Server.Hub (Hub (..))
import Island.Server.Kernel (localAddresses)
import Island.Server.Lock (LockPrivate, LockPublic, Signature (..), sign, verify)
import Island.Server.Roster (Verified (..))
import Island.Server.Wg (Wg (..))
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

data Sighting = Sighting
  { publicKey :: T.Text
  , endpoint :: Endpoint
  , candidates :: [Endpoint]
  , start :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

data View = View
  { issued :: Integer
  , seen :: [Sighting]
  , version :: Word64
  , digest :: ByteString.ByteString
  , hub :: Maybe (T.Text, Int)
  , heard :: [(T.Text, Integer)]
  , near :: [Endpoint]
  , services :: [Service]
  , hubName :: T.Text
  , drain :: Maybe Drained
  }
  deriving stock (Eq, Show)

data Drained = Drained
  { url :: T.Text
  , agreement :: ByteString.ByteString
  , kem :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

signView :: LockPrivate -> View -> IO (Maybe Wire.SignedDirectory)
signView private view = do
  let directory =
        encodeMessage
          ( defMessage
              & #issuedUnix .~ fromIntegral view.issued
              & #seen .~ fmap seenOf view.seen
              & #rosterVersion .~ view.version
              & #rosterDigest .~ view.digest
              & #hubHost .~ maybe "" fst view.hub
              & #hubPort .~ maybe 0 (fromIntegral . snd) view.hub
              & #heard .~ [defMessage & #publicKey .~ key & #handshakeUnix .~ fromIntegral at | (key, at) <- view.heard]
              & #hubCandidates .~ [defMessage & #host .~ candidate.host & #port .~ fromIntegral candidate.port | candidate <- view.near]
              & #services .~ [defMessage & #address .~ service.address & #name .~ service.name & #url .~ service.url | service <- view.services]
              & #hubName .~ view.hubName
              & #maybe'logDrain .~ fmap (\drained -> defMessage & #url .~ drained.url & #x25519PublicKey .~ drained.agreement & #kemPublicKey .~ drained.kem) view.drain
              :: Wire.Directory
          )
  fmap (\signature -> defMessage & #directory .~ directory & #ed25519Signature .~ signature.ed25519 & #mlDsaSignature .~ signature.mlDsa) <$> sign private (directoryBytes directory)
 where
  seenOf sighting =
    defMessage
      & #publicKey .~ sighting.publicKey
      & #host .~ sighting.endpoint.host
      & #port .~ fromIntegral sighting.endpoint.port
      & #candidates .~ [defMessage & #host .~ candidate.host & #port .~ fromIntegral candidate.port | candidate <- sighting.candidates]
      & #start .~ sighting.start

sightingsOf :: Allowed -> Wire.Directory -> [Sighting]
sightingsOf island directory =
  [ Sighting
      { publicKey = entry ^. #publicKey
      , endpoint = Endpoint{host = entry ^. #host, port = fromIntegral (entry ^. #port)}
      , candidates = accepted island [Endpoint{host = candidate ^. #host, port = fromIntegral (candidate ^. #port)} | candidate <- entry ^. #candidates, candidate ^. #port <= 65535]
      , start = entry ^. #start
      }
  | entry <- directory ^. #seen
  , entry ^. #port <= 65535
  ]

islandOf :: Agent -> Allowed
islandOf config = islandWith config.hubAddress (fromMaybe 24 config.prefix)

viewOf :: Hub -> Maybe Verified -> Bool -> [Service] -> IO View
viewOf hub held local services = do
  now <- systemClock.now
  members <- readTVarIO hub.members
  states <- hub.wg.peers hub.config.interface
  endpoint <- readTVarIO hub.publicEndpoint
  reported <- if local then Map.filter (\(_, _, at) -> now - at < 300) <$> readTVarIO hub.candidates else pure Map.empty
  addresses <- if local then fromRight [] <$> localAddresses hub.config.interface else pure []
  port <- if local then eitherToMaybe <$> hub.wg.listenPort hub.config.interface else pure Nothing
  drain <- if local then maybe (pure Nothing) drainedOf hub.config.drain else pure Nothing
  let declared = Set.fromList [machine.publicKey | machine <- hub.config.machines, machine.publicKey /= hub.config.edge.publicKey]
      approved = Set.fromList (fmap (.publicKey) members) <> Set.intersection declared (Map.keysSet reported)
      seen =
        [ sightingOf reported state.publicKey at
        | Right listed <- [states]
        , state <- listed
        , Set.member state.publicKey approved
        , now - state.latestHandshake < 180
        , Just at <- [state.endpoint]
        ]
      heard =
        [ (state.publicKey, state.latestHandshake)
        | local
        , Right listed <- [states]
        , state <- listed
        , Set.member state.publicKey (Set.fromList (fmap (.publicKey) members) <> declared)
        ]
      (version, digest) = maybe (0, mempty) (\verified -> (verified.roster.version, rosterDigest (verified.signed ^. #roster))) held
      near = foldMap (\at -> candidatesOf (islandOf hub.config) (fromIntegral at) addresses) port
  pure View{issued = now, seen, version, digest, hub = endpoint, heard, near, services, hubName = fromMaybe "" hub.config.name, drain}

drainedOf :: AgentDrain -> IO (Maybe Drained)
drainedOf configured = fmap (\(agreement, kem) -> Drained{url = configured.url, agreement, kem}) <$> drainPublic configured.keys

sightingOf :: Map.Map T.Text ([Endpoint], ByteString.ByteString, Integer) -> T.Text -> Endpoint -> Sighting
sightingOf reported publicKey endpoint = case Map.lookup publicKey reported of
  Just (candidates, start, _) -> Sighting{publicKey, endpoint, candidates, start}
  Nothing -> Sighting{publicKey, endpoint, candidates = [], start = mempty}

directoryWith :: Hub -> TVar (Maybe Verified) -> Rpc.Context -> Wire.HubDirectoryRequest -> IO Wire.HubDirectoryResponse
directoryWith hub current context request = do
  members <- readTVarIO hub.members
  let caller = addressOf context
      machines = [machine | machine <- hub.config.machines, machine.address /= hub.config.edge.address, machine.publicKey /= hub.config.edge.publicKey]
      key =
        (.publicKey) <$> find (\member -> Just member.address == caller) members
          <|> (.publicKey) <$> find (\machine -> Just machine.address == caller) machines
  reporter <- maybe (Rpc.throwRpc Rpc.PermissionDenied "this call is for island members") pure key
  now <- systemClock.now
  let offered = accepted (islandOf hub.config) [Endpoint{host = candidate ^. #host, port = fromIntegral (candidate ^. #port)} | candidate <- request ^. #candidates, candidate ^. #port <= 65535]
  atomically (modifyTVar' hub.candidates (Map.insert reporter (offered, request ^. #start, now) . Map.filter (\(_, _, at) -> now - at < 300)))
  view <- readTVarIO current >>= \held -> viewOf hub held True (reachable (fromMaybe [] hub.config.services) (fromMaybe Map.empty hub.config.limited) caller)
  let shown = view{seen = shownTo hub.own (fromMaybe Map.empty hub.config.limited) members reporter view.seen}
  signed <- signView hub.signing shown >>= maybe (Rpc.throwRpc Rpc.Internal "the directory could not be signed") pure
  pure (defMessage & #directory .~ signed)

reachable :: [Service] -> Map.Map T.Text T.Text -> Maybe T.Text -> [Service]
reachable services limited caller =
  [ service
  | service <- services
  , null limits || any (`elem` fromMaybe [] service.limited) limits
  ]
 where
  limits = [name | (name, address) <- Map.toList limited, Just address == caller]

shownTo :: T.Text -> Map.Map T.Text T.Text -> [Admitted] -> T.Text -> [Sighting] -> [Sighting]
shownTo hub limited members reporter = partners hub keys reporter (.publicKey)
 where
  keys = Set.fromList [member.publicKey | member <- members, member.address `elem` Map.elems limited]

verifyDirectory :: LockPublic -> Integer -> Wire.SignedDirectory -> IO (Maybe Wire.Directory)
verifyDirectory public now signed = do
  genuine <- verify public (directoryBytes (signed ^. #directory)) Signature{ed25519 = signed ^. #ed25519Signature, mlDsa = signed ^. #mlDsaSignature}
  pure case decodeMessage (signed ^. #directory) of
    Right (directory :: Wire.Directory) | genuine && abs (now - fromIntegral (directory ^. #issuedUnix)) < 300 -> Just directory
    _ -> Nothing
