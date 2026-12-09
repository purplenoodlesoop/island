module Island.Server.Kernel
  ( netlinkWg
  , deviceOf
  , updateDevice
  , decodeKey
  , encodeKey
  , resolveDestination
  , parseIp
  , localAddresses
  ) where

import Control.Exception (IOException, try)
import Control.Monad (void, (>=>))
import Data.Bifunctor (first)
import Data.Bits (shift)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.Foldable (find)
import Data.Functor ((<&>))
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word16)
import Island.Core.Address (Address (..), parseAddress)
import Island.Core.Dump (Endpoint (..), PeerState (..))
import Island.Core.Netlink (Message (..), NetlinkError (..), ackFlag, decodeGeneric, dumpFlags, encodeGeneric)
import Island.Core.Peers (Wanted (..))
import Island.Core.Route (decodeAddress, dumpAddressKind, dumpRequest)
import Island.Core.WireGuard
import Island.Server.Netlink (Channel, exchange, genericFamily, resolveFamily, routeFamily, withChannel)
import Island.Server.Wg (Wg (..), WgError (..))
import Network.Socket (AddrInfo (..), AddrInfoFlag (..), SockAddr (..), SocketType (..), defaultHints, getAddrInfo, hostAddress6ToTuple, hostAddressToTuple, ifNameToIndex)
import System.Entropy (getEntropy)

wireguard :: (Channel -> Word16 -> IO (Either NetlinkError a)) -> IO (Either NetlinkError a)
wireguard use = withChannel genericFamily \channel -> resolveFamily channel familyName >>= either (pure . Left) (use channel)

deviceOf :: T.Text -> IO (Either NetlinkError DeviceReport)
deviceOf interface = wireguard \channel family -> do
  answered <- exchange channel family dumpFlags (encodeGeneric (getDevice interface))
  pure (answered >>= traverse (decodeGeneric . (.payload) >=> decodeDevice) <&> mergeReports)

updateDevice :: DeviceUpdate -> IO (Either NetlinkError ())
updateDevice update = wireguard \channel family -> void <$> exchange channel family ackFlag (encodeGeneric (setDevice update))

decodeKey :: T.Text -> Either NetlinkError ByteString.ByteString
decodeKey text = case Base64.decode (TE.encodeUtf8 (T.strip text)) of
  Right key | ByteString.length key == 32 -> Right key
  _ -> Left NotAKey

localAddresses :: T.Text -> IO (Either NetlinkError [IpAddress])
localAddresses interface = do
  index <- fmap fromIntegral <$> ifNameToIndex (T.unpack interface)
  withChannel routeFamily \channel -> fmap (\messages -> [entry.address | message <- messages, Just (at, entry) <- [decodeAddress message.payload], Just at /= index]) <$> exchange channel dumpAddressKind dumpFlags dumpRequest

encodeKey :: ByteString.ByteString -> T.Text
encodeKey = TE.decodeUtf8 . Base64.encode

parseIp :: T.Text -> IO (Maybe IpAddress)
parseIp text =
  try @IOException (getAddrInfo (Just defaultHints{addrFlags = [AI_NUMERICHOST], addrSocketType = Datagram}) (Just (T.unpack text)) Nothing) <&> \case
    Right (found : _) -> fst <$> fromSocket found.addrAddress
    _ -> Nothing

resolveDestination :: Endpoint -> IO (Either NetlinkError Destination)
resolveDestination endpoint =
  try @IOException (getAddrInfo (Just defaultHints{addrSocketType = Datagram}) (Just (T.unpack endpoint.host)) (Just (show endpoint.port))) <&> \case
    Right (found : _) | Just (address, port) <- fromSocket found.addrAddress -> Right Destination{address, port}
    _ -> Left (Unresolved endpoint.host)

fromSocket :: SockAddr -> Maybe (IpAddress, Word16)
fromSocket = \case
  SockAddrInet port host -> let (a, b, c, d) = hostAddressToTuple host in Just (V4 (ByteString.pack [a, b, c, d]), fromIntegral port)
  SockAddrInet6 port _ host _ ->
    let (a, b, c, d, e, f, g, h) = hostAddress6ToTuple host
     in Just (V6 (ByteString.pack (foldMap (\word -> [fromIntegral (shift word (-8)), fromIntegral word]) [a, b, c, d, e, f, g, h])), fromIntegral port)
  _ -> Nothing

islandAddress :: T.Text -> Either NetlinkError Allowed
islandAddress text = case parseAddress text of
  Just (Address word) -> Right Allowed{address = V4 (ByteString.pack [fromIntegral (shift word (negate offset)) | offset <- [24, 16, 8, 0]]), prefix = 32}
  Nothing -> Left (Unresolved text)

change :: ByteString.ByteString -> Maybe ByteString.ByteString -> Maybe Destination -> Maybe Word16 -> Maybe [Allowed] -> PeerUpdate
change publicKey presharedKey endpoint keepalive allowed = PeerUpdate{publicKey, remove = False, presharedKey, endpoint, keepalive, allowed}

netlinkWg :: Wg
netlinkWg =
  Wg
    { peers = \interface -> kernel (fmap (fmap state . (.peers)) <$> deviceOf interface)
    , setPeer = \interface wanted -> kernel $ updating interface do
        key <- decodeKey wanted.publicKey
        psk <- decodeKey wanted.presharedKey
        address <- islandAddress wanted.address
        pure (change key (Just psk) Nothing Nothing (Just [address]))
    , removePeer = \interface key -> kernel (updating interface (decodeKey key <&> \decoded -> (peerUpdate decoded){remove = True}))
    , setKey = \interface key psk -> kernel (updating interface (change <$> decodeKey key <*> fmap Just (decodeKey psk) <*> pure Nothing <*> pure Nothing <*> pure Nothing))
    , restartPeer = \interface key psk -> kernel do
        device <- deviceOf interface
        case (,) <$> decodeKey key <*> decodeKey psk of
          Left failure -> pure (Left failure)
          Right (decoded, secret) -> case device of
            Left failure -> pure (Left failure)
            Right report -> case filter (\peer -> peer.publicKey == decoded) report.peers of
              peer : _ -> updateDevice (deviceUpdate interface (restartedPeer peer secret))
              [] -> updateDevice (deviceUpdate interface [change decoded (Just secret) Nothing Nothing Nothing])
    , setRoute = \interface key address -> kernel (updating interface (change <$> decodeKey key <*> pure Nothing <*> pure Nothing <*> pure Nothing <*> fmap (Just . pure) (islandAddress address)))
    , clearRoute = \interface key -> kernel (updating interface (change <$> decodeKey key <*> pure Nothing <*> pure Nothing <*> pure Nothing <*> pure (Just [])))
    , setEndpoint = \interface key endpoint keepalive -> kernel do
        resolved <- resolveDestination endpoint
        updating interface (change <$> decodeKey key <*> pure Nothing <*> fmap Just resolved <*> pure (fromIntegral <$> keepalive) <*> pure Nothing)
    , ownKey = \interface -> kernel ((>>= maybe (Left (MissingAttribute 4)) (Right . encodeKey) . (.publicKey)) <$> deviceOf interface)
    , privateKey = \interface -> kernel ((>>= maybe (Left (MissingAttribute 3)) (Right . encodeKey) . (.privateKey)) <$> deviceOf interface)
    , presharedKeys = \interface -> kernel (fmap (Map.fromList . fmap (\peer -> (encodeKey peer.publicKey, encodeKey peer.presharedKey)) . filter (ByteString.any (/= 0) . (.presharedKey)) . (.peers)) <$> deviceOf interface)
    , secret = Right . encodeKey <$> getEntropy 32
    , listenPort = \interface -> kernel ((>>= maybe (Left (MissingAttribute 6)) (Right . fromIntegral) . (.listenPort)) <$> deviceOf interface)
    , handshakeAt = \interface key -> kernel do
        device <- deviceOf interface
        pure do
          decoded <- decodeKey key
          report <- device
          pure (maybe 0 (\peer -> peer.handshake * 1_000_000_000 + peer.handshakeNanos) (find (\peer -> peer.publicKey == decoded) report.peers))
    }
 where
  kernel = fmap (first KernelFailed)
  updating interface = either (pure . Left) (updateDevice . deviceUpdate interface . pure)
  state peer =
    PeerState
      { publicKey = encodeKey peer.publicKey
      , endpoint = (\at -> Endpoint{host = renderIp at.address, port = at.port}) <$> peer.endpoint
      , latestHandshake = peer.handshake
      }
