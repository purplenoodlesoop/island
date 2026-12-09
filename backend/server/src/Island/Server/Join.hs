module Island.Server.Join
  ( Joining (..)
  , Reach (..)
  , Joined (..)
  , Peer (..)
  , join
  ) where

import Control.Exception (SomeException, throwIO, try)
import Control.Monad (unless)
import Data.Aeson (ToJSON)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.Either.Extra (eitherToMaybe)
import Data.Foldable (for_)
import Data.ProtoLens (decodeMessage, defMessage, encodeMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import GHC.Generics (Generic, Generically (..))
import Island.Core.Dump (Endpoint (..), renderEndpoint)
import Island.Core.Keys (Enrolled (..), enrolled, seal, unseal)
import Island.Server.IslandService (EnrolmentClient (..))
import Island.Server.Kem (Encapsulated (..), decapsulate, encapsulate, keyPair)
import Island.Server.Network (Invite (..), Network (..), decodeNetwork, describeNetworkError, networkDigest, parseInvite, requestToken)
import Island.Server.Pinned (Edgeward (..), edgewardOf, withEdge)
import Island.Server.Random (Random (..), systemRandom)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire
import System.Entropy (getEntropy)

data Peer = Peer
  { publicKey :: T.Text
  , presharedKey :: T.Text
  , endpoint :: T.Text
  , allowedIps :: [T.Text]
  }
  deriving stock (Eq, Show, Generic)
  deriving (ToJSON) via Generically Peer

data Joined = Joined
  { address :: T.Text
  , prefix :: Int
  , dns :: T.Text
  , hub :: Peer
  , edge :: Peer
  , coordinator :: T.Text
  }
  deriving stock (Eq, Show, Generic)
  deriving (ToJSON) via Generically Joined

data Reach
  = Pinned T.Text Int T.Text (Either T.Text T.Text)
  | Invited T.Text
  | Known (Either T.Text T.Text)

data Joining = Joining
  { reach :: Reach
  , name :: T.Text
  , publicKey :: T.Text
  , network :: Maybe FilePath
  }

data Target = Target
  { host :: T.Text
  , port :: Int
  , edgeKem :: ByteString.ByteString
  , invitation :: Either T.Text T.Text
  , fetched :: Maybe ByteString.ByteString
  , edgeward :: Edgeward
  }

join :: Joining -> IO Joined
join joining = do
  target <- targetOf joining
  membership <- enrol joining target
  for_ ((,) <$> joining.network <*> target.fetched) (uncurry ByteString.writeFile)
  pure membership

failing :: T.Text -> IO a
failing = throwIO . userError . T.unpack

targetOf :: Joining -> IO Target
targetOf joining = case joining.reach of
  Pinned host port kem invitation -> do
    edgeKem <- either (failing . T.pack) pure (Base64.decode (TE.encodeUtf8 kem))
    pure Target{host, port, edgeKem, invitation, fetched = Nothing, edgeward = Clear}
  Known invitation -> do
    path <- maybe (failing "--network names the file a join from an invitation wrote") pure joining.network
    network <- either (failing . describeNetworkError) pure . decodeNetwork =<< ByteString.readFile path
    pure Target{host = network.host, port = fromIntegral network.port, edgeKem = network.edgeKem, invitation, fetched = Nothing, edgeward = edgewardOf network.certificate}
  Invited text -> do
    invite <- either (failing . describeNetworkError) pure (parseInvite text)
    let fetch edgeward = withEdge edgeward invite.host (fromIntegral invite.port) \transport -> do
          let remote = Rpc.client Rpc.defaultOptions{Rpc.deadline = Just (Rpc.seconds 15)} transport :: EnrolmentClient
          (^. #network) <$> remote.network (defMessage & #token .~ requestToken invite.code & #digest .~ invite.digest)
    bytes <- try @SomeException (fetch Unpinned) >>= either (const (fetch Clear)) pure
    unless (networkDigest bytes == invite.digest) (failing "the network the edge serves is not the one the invitation names")
    network <- either (failing . describeNetworkError) pure (decodeNetwork bytes)
    pure Target{host = network.host, port = fromIntegral network.port, edgeKem = network.edgeKem, invitation = Left invite.code, fetched = Just bytes, edgeward = edgewardOf network.certificate}

enrol :: Joining -> Target -> IO Joined
enrol Joining{name, publicKey} Target{..} =
  withEdge edgeward host port \transport -> do
    let remote = Rpc.client Rpc.defaultOptions{Rpc.deadline = Just (Rpc.seconds 15)} transport :: EnrolmentClient
    (kemPublic, kemPrivate) <- keyPair >>= either (throwIO . userError . show) pure
    sealing <- encapsulate edgeKem >>= either (throwIO . userError . show) pure
    let secrets =
          defMessage
            & #name .~ name
            & #publicKey .~ publicKey
            & #kemPublicKey .~ kemPublic
            & either (#code .~) (#pin .~) invitation
            :: Wire.EnrolSecrets
    nonce <- getEntropy 12
    reply <- remote.enrol (defMessage & #edgeKemCiphertext .~ sealing.ciphertext & #sealed .~ seal sealing.secret "island/v1 enrol request" nonce (encodeMessage secrets))
    membership <- maybe (throwIO (userError "the edge's reply did not open")) pure (unseal sealing.secret "island/v1 enrol reply" (reply ^. #sealed) >>= eitherToMaybe . decodeMessage)
    secret <- decapsulate kemPrivate (membership ^. #kemCiphertext) >>= either (throwIO . userError . show) pure
    keys <- either (throwIO . userError . show) pure (enrolled secret)
    throwaway <- systemRandom.throwaway
    pure (joined keys throwaway membership)

joined :: Enrolled -> T.Text -> Wire.Membership -> Joined
joined keys throwaway membership =
  Joined
    { address = membership ^. #address
    , prefix = fromIntegral (membership ^. #prefix)
    , dns = membership ^. #dns
    , hub = peer throwaway (membership ^. #hub)
    , edge = peer keys.edge (membership ^. #edge)
    , coordinator = membership ^. #coordinator
    }
 where
  peer presharedKey endpoint =
    Peer
      { publicKey = endpoint ^. #publicKey
      , presharedKey
      , endpoint = renderEndpoint Endpoint{host = endpoint ^. #host, port = fromIntegral (endpoint ^. #port)}
      , allowedIps = endpoint ^. #allowedIps
      }
