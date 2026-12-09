module Island.Core.WireGuard
  ( IpAddress (..)
  , Destination (..)
  , Allowed (..)
  , PeerUpdate (..)
  , DeviceUpdate (..)
  , PeerReport (..)
  , DeviceReport (..)
  , familyName
  , peerUpdate
  , restartedPeer
  , deviceUpdate
  , setDevice
  , getDevice
  , decodeDevice
  , mergeReports
  , reportAttributes
  , encodeDestination
  , decodeDestination
  , renderIp
  , ipBytes
  , ipFromBytes
  , subnetOf
  ) where

import Control.Applicative ((<|>))
import Control.Monad ((>=>))
import Data.Bits (complement, shift, (.&.), (.|.))
import Data.ByteString qualified as ByteString
import Data.ByteString.Builder qualified as Builder
import Data.ByteString.Lazy qualified as Lazy
import Data.List (foldl', group)
import Data.Maybe (catMaybes)
import Data.Text qualified as T
import Data.Word (Word16, Word32, Word8)
import Island.Core.Netlink
import Numeric (showHex)

data IpAddress
  = V4 ByteString.ByteString
  | V6 ByteString.ByteString
  deriving stock (Eq, Ord, Show)

data Destination = Destination
  { address :: IpAddress
  , port :: Word16
  }
  deriving stock (Eq, Show)

data Allowed = Allowed
  { address :: IpAddress
  , prefix :: Word8
  }
  deriving stock (Eq, Show)

data PeerUpdate = PeerUpdate
  { publicKey :: ByteString.ByteString
  , remove :: Bool
  , presharedKey :: Maybe ByteString.ByteString
  , endpoint :: Maybe Destination
  , keepalive :: Maybe Word16
  , allowed :: Maybe [Allowed]
  }
  deriving stock (Eq, Show)

data DeviceUpdate = DeviceUpdate
  { interface :: T.Text
  , privateKey :: Maybe ByteString.ByteString
  , listenPort :: Maybe Word16
  , peers :: [PeerUpdate]
  }
  deriving stock (Eq, Show)

data PeerReport = PeerReport
  { publicKey :: ByteString.ByteString
  , presharedKey :: ByteString.ByteString
  , endpoint :: Maybe Destination
  , handshake :: Integer
  , handshakeNanos :: Integer
  {- ^ The nanoseconds within the handshake's second: a handshake after a given moment is told apart from one earlier in the
  same second.
  -}
  , allowed :: [Allowed]
  , keepalive :: Word16
  }
  deriving stock (Eq, Show)

data DeviceReport = DeviceReport
  { publicKey :: Maybe ByteString.ByteString
  , privateKey :: Maybe ByteString.ByteString
  , listenPort :: Maybe Word16
  , peers :: [PeerReport]
  }
  deriving stock (Eq, Show)

familyName :: T.Text
familyName = "wireguard"

peerUpdate :: ByteString.ByteString -> PeerUpdate
peerUpdate publicKey = PeerUpdate{publicKey, remove = False, presharedKey = Nothing, endpoint = Nothing, keepalive = Nothing, allowed = Nothing}

{- | The peer removed and added again as it was, with a new pre-shared key. A key changed in place leaves a handshake
already sent on the old key to WireGuard's five-second retry; a peer added afresh handshakes on its next packet.
-}
restartedPeer :: PeerReport -> ByteString.ByteString -> [PeerUpdate]
restartedPeer peer presharedKey =
  [ (peerUpdate peer.publicKey){remove = True}
  , PeerUpdate
      { publicKey = peer.publicKey
      , remove = False
      , presharedKey = Just presharedKey
      , endpoint = peer.endpoint
      , keepalive = if peer.keepalive == 0 then Nothing else Just peer.keepalive
      , allowed = Just peer.allowed
      }
  ]

deviceUpdate :: T.Text -> [PeerUpdate] -> DeviceUpdate
deviceUpdate interface peers = DeviceUpdate{interface, privateKey = Nothing, listenPort = Nothing, peers}

build :: Builder.Builder -> ByteString.ByteString
build = Lazy.toStrict . Builder.toLazyByteString

ipBytes :: IpAddress -> ByteString.ByteString
ipBytes = \case
  V4 bytes -> bytes
  V6 bytes -> bytes

ipFromBytes :: ByteString.ByteString -> Maybe IpAddress
ipFromBytes bytes = case ByteString.length bytes of
  4 -> Just (V4 bytes)
  16 -> Just (V6 bytes)
  _ -> Nothing

familyOf :: IpAddress -> Word16
familyOf = \case
  V4 _ -> 2
  V6 _ -> 10

encodeDestination :: Destination -> ByteString.ByteString
encodeDestination destination = case destination.address of
  V4 bytes -> build (Builder.word16LE 2 <> Builder.word16BE destination.port <> Builder.byteString bytes <> Builder.byteString (ByteString.replicate 8 0))
  V6 bytes -> build (Builder.word16LE 10 <> Builder.word16BE destination.port <> Builder.word32LE 0 <> Builder.byteString bytes <> Builder.word32LE 0)

decodeDestination :: ByteString.ByteString -> Maybe Destination
decodeDestination bytes = do
  let family = littleEndian (ByteString.take 2 bytes)
      port = fromIntegral (ByteString.foldl' (\total byte -> shift total 8 .|. fromIntegral byte) (0 :: Integer) (ByteString.take 2 (ByteString.drop 2 bytes)))
      slice from size = if ByteString.length bytes >= from + size then Just (ByteString.take size (ByteString.drop from bytes)) else Nothing
  address <- case family of
    2 -> V4 <$> slice 4 4
    10 -> V6 <$> slice 8 16
    _ -> Nothing
  pure Destination{address, port}

allowedAttribute :: Allowed -> Attribute
allowedAttribute entry =
  nestedAttribute 0 [word16Attribute 1 (familyOf entry.address), bytesAttribute 2 (ipBytes entry.address), word8Attribute 3 entry.prefix]

peerAttribute :: PeerUpdate -> Attribute
peerAttribute peer =
  nestedAttribute 0 $
    [bytesAttribute 1 peer.publicKey]
      <> [word32Attribute 3 flags | flags /= 0]
      <> foldMap (pure . bytesAttribute 2) peer.presharedKey
      <> foldMap (pure . bytesAttribute 4 . encodeDestination) peer.endpoint
      <> foldMap (pure . word16Attribute 5) peer.keepalive
      <> foldMap (\entries -> [nestedAttribute 9 (fmap allowedAttribute entries)]) peer.allowed
 where
  flags = (if peer.remove then 1 else 0) .|. maybe 0 (const 2) peer.allowed :: Word32

setDevice :: DeviceUpdate -> Request
setDevice update =
  Request
    { command = 1
    , version = 1
    , attributes =
        [stringAttribute 2 update.interface]
          <> foldMap (pure . bytesAttribute 3) update.privateKey
          <> foldMap (pure . word16Attribute 6) update.listenPort
          <> [nestedAttribute 8 (fmap peerAttribute update.peers) | not (null update.peers)]
    }

getDevice :: T.Text -> Request
getDevice interface = Request{command = 0, version = 1, attributes = [stringAttribute 2 interface]}

decodeDevice :: Request -> Either NetlinkError DeviceReport
decodeDevice message = do
  peers <- maybe (Right []) (decodeAttributes . (.payload) >=> traverse peer) (lookupAttribute 8 message.attributes)
  listenPort <- traverse asWord16 (lookupAttribute 6 message.attributes)
  pure DeviceReport{publicKey = (.payload) <$> lookupAttribute 4 message.attributes, privateKey = (.payload) <$> lookupAttribute 3 message.attributes, listenPort, peers}
 where
  peer attribute = do
    fields <- decodeAttributes attribute.payload
    publicKey <- (.payload) <$> requiredAttribute 1 fields
    handshake <- maybe (Right 0) (fmap fromIntegral . asInt64 . ByteString.take 8 . (.payload)) (lookupAttribute 6 fields)
    handshakeNanos <- maybe (Right 0) (fmap fromIntegral . asInt64 . ByteString.drop 8 . (.payload)) (lookupAttribute 6 fields)
    allowed <- maybe (Right []) (\entries -> decodeAttributes entries.payload >>= traverse entry) (lookupAttribute 9 fields)
    keepalive <- maybe (Right 0) asWord16 (lookupAttribute 5 fields)
    pure
      PeerReport
        { publicKey
        , presharedKey = maybe (ByteString.replicate 32 0) (.payload) (lookupAttribute 2 fields)
        , endpoint = lookupAttribute 4 fields >>= decodeDestination . (.payload)
        , handshake
        , handshakeNanos
        , allowed = catMaybes allowed
        , keepalive
        }
  entry attribute = do
    fields <- decodeAttributes attribute.payload
    prefix <- maybe (Right 0) (\value -> maybe (Left Truncated) (Right . fst) (ByteString.uncons value.payload)) (lookupAttribute 3 fields)
    pure (lookupAttribute 2 fields >>= ipFromBytes . (.payload) >>= \address -> Just Allowed{address, prefix})

reportAttributes :: DeviceReport -> [Attribute]
reportAttributes report =
  foldMap (pure . bytesAttribute 4) report.publicKey
    <> foldMap (pure . bytesAttribute 3) report.privateKey
    <> foldMap (pure . word16Attribute 6) report.listenPort
    <> [nestedAttribute 8 (fmap peer report.peers)]
 where
  peer reported =
    nestedAttribute
      0
      ( [bytesAttribute 1 reported.publicKey, bytesAttribute 2 reported.presharedKey]
          <> foldMap (pure . bytesAttribute 4 . encodeDestination) reported.endpoint
          <> [bytesAttribute 6 (build (Builder.int64LE (fromIntegral reported.handshake) <> Builder.int64LE (fromIntegral reported.handshakeNanos)))]
          <> [word16Attribute 5 reported.keepalive]
          <> [nestedAttribute 9 (fmap allowedAttribute reported.allowed)]
      )

mergeReports :: [DeviceReport] -> DeviceReport
mergeReports reports =
  DeviceReport
    { publicKey = foldr (\report rest -> report.publicKey <|> rest) Nothing reports
    , privateKey = foldr (\report rest -> report.privateKey <|> rest) Nothing reports
    , listenPort = foldr (\report rest -> report.listenPort <|> rest) Nothing reports
    , peers = foldr joined [] (foldMap (.peers) reports)
    }
 where
  joined peer = \case
    next : rest | next.publicKey == peer.publicKey -> PeerReport{publicKey = peer.publicKey, presharedKey = peer.presharedKey, endpoint = peer.endpoint, handshake = peer.handshake, handshakeNanos = peer.handshakeNanos, allowed = peer.allowed <> next.allowed, keepalive = peer.keepalive} : rest
    rest -> peer : rest

renderIp :: IpAddress -> T.Text
renderIp = \case
  V4 bytes -> T.intercalate "." (fmap (T.pack . show) (ByteString.unpack bytes))
  V6 bytes -> compressed (words16 (ByteString.unpack bytes))
 where
  words16 = \case
    high : low : rest -> (shift (fromIntegral high) 8 .|. fromIntegral low :: Word16) : words16 rest
    _ -> []
  compressed groups =
    let runs = [(start, length run) | (start, run) <- zip (scanl (+) 0 (fmap length grouped)) grouped, all (== 0) run, length run > 1]
        grouped = group groups
        hex = T.intercalate ":" . fmap (\value -> T.pack (showHex value ""))
     in case runs of
          [] -> hex groups
          first : rest ->
            let (start, size) = foldl' (\kept run -> if snd run > snd kept then run else kept) first rest
             in hex (take start groups) <> "::" <> hex (drop (start + size) groups)

subnetOf :: Allowed -> Allowed
subnetOf entry = Allowed{address = masked entry.address, prefix = entry.prefix}
 where
  masked = \case
    V4 bytes -> V4 (keep bytes)
    V6 bytes -> V6 (keep bytes)
  keep bytes = ByteString.packZipWith (.&.) bytes (ByteString.pack (fmap mask [0 .. ByteString.length bytes - 1]))
  mask index =
    let bits = fromIntegral entry.prefix - 8 * index :: Int
     in if
          | bits >= 8 -> 0xff
          | bits <= 0 -> 0
          | otherwise -> complement (shift 0xff (negate bits))
