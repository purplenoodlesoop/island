module Island.Core.Netlink
  ( Attribute (..)
  , Message (..)
  , Request (..)
  , NetlinkError (..)
  , Reply (..)
  , encodeMessage
  , decodeMessages
  , encodeAttributes
  , decodeAttributes
  , encodeGeneric
  , decodeGeneric
  , reply
  , lookupAttribute
  , requiredAttribute
  , nestedAttribute
  , bytesAttribute
  , stringAttribute
  , word8Attribute
  , word16Attribute
  , word32Attribute
  , asWord16
  , asWord32
  , asInt64
  , asString
  , littleEndian
  , padded
  , requestFlag
  , multiFlag
  , ackFlag
  , dumpFlags
  , createFlag
  , exclusiveFlags
  , replaceFlag
  , familyRequest
  , familyIdentifier
  , controlFamily
  , touched
  , Facts
  , noFacts
  , learnFacts
  ) where

import Control.Applicative ((<|>))
import Data.Bits (shift, (.&.), (.|.))
import Data.ByteString qualified as ByteString
import Data.ByteString.Builder qualified as Builder
import Data.ByteString.Lazy qualified as Lazy
import Data.Either.Extra (eitherToMaybe)
import Data.Foldable (find)
import Data.Int (Int32, Int64)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word16, Word32, Word8)

data Attribute = Attribute
  { kind :: Word16
  , nested :: Bool
  , payload :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

data Message = Message
  { kind :: Word16
  , flags :: Word16
  , sequence :: Word32
  , port :: Word32
  , payload :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

data Request = Request
  { command :: Word8
  , version :: Word8
  , attributes :: [Attribute]
  }
  deriving stock (Eq, Show)

data NetlinkError
  = Truncated
  | Refused Int32
  | MissingAttribute Word16
  | NoFamily T.Text
  | NoInterface T.Text
  | NotAKey
  | Unresolved T.Text
  | Unanswered
  | SocketFailed T.Text
  deriving stock (Eq, Show)

data Reply
  = Data Message
  | Acknowledged
  | Done
  | Failed Int32
  deriving stock (Eq, Show)

requestFlag, multiFlag, ackFlag, dumpFlags, createFlag, exclusiveFlags, replaceFlag :: Word16
requestFlag = 0x1
multiFlag = 0x2
ackFlag = 0x4
dumpFlags = 0x300
createFlag = 0x400
exclusiveFlags = 0x600
replaceFlag = 0x100

controlFamily :: Word16
controlFamily = 0x10

headerLength :: Int
headerLength = 16

aligned :: Int -> Int
aligned size = (size + 3) .&. negate 4

padded :: ByteString.ByteString -> ByteString.ByteString
padded bytes = bytes <> ByteString.replicate (aligned (ByteString.length bytes) - ByteString.length bytes) 0

littleEndian :: ByteString.ByteString -> Integer
littleEndian = ByteString.foldr (\byte total -> shift total 8 .|. fromIntegral byte) 0

exactly :: Int -> ByteString.ByteString -> Maybe ByteString.ByteString
exactly size bytes = if ByteString.length bytes >= size then Just (ByteString.take size bytes) else Nothing

build :: Builder.Builder -> ByteString.ByteString
build = Lazy.toStrict . Builder.toLazyByteString

encodeMessage :: Message -> ByteString.ByteString
encodeMessage message =
  build
    ( Builder.word32LE (fromIntegral (headerLength + ByteString.length message.payload))
        <> Builder.word16LE message.kind
        <> Builder.word16LE message.flags
        <> Builder.word32LE message.sequence
        <> Builder.word32LE message.port
        <> Builder.byteString (padded message.payload)
    )

decodeMessages :: ByteString.ByteString -> Either NetlinkError [Message]
decodeMessages bytes
  | ByteString.null bytes = Right []
  | otherwise = do
      header <- maybe (Left Truncated) Right (exactly headerLength bytes)
      let field from width = littleEndian (ByteString.take width (ByteString.drop from header))
          size = fromIntegral (field 0 4)
      if size < headerLength || size > ByteString.length bytes
        then Left Truncated
        else do
          let message =
                Message
                  { kind = fromIntegral (field 4 2)
                  , flags = fromIntegral (field 6 2)
                  , sequence = fromIntegral (field 8 4)
                  , port = fromIntegral (field 12 4)
                  , payload = ByteString.take (size - headerLength) (ByteString.drop headerLength bytes)
                  }
          (message :) <$> decodeMessages (ByteString.drop (aligned size) bytes)

encodeAttributes :: [Attribute] -> ByteString.ByteString
encodeAttributes =
  build . foldMap \attribute ->
    Builder.word16LE (fromIntegral (4 + ByteString.length attribute.payload))
      <> Builder.word16LE (attribute.kind .|. (if attribute.nested then 0x8000 else 0))
      <> Builder.byteString (padded attribute.payload)

decodeAttributes :: ByteString.ByteString -> Either NetlinkError [Attribute]
decodeAttributes bytes
  | ByteString.length bytes < 4 = if ByteString.all (== 0) bytes then Right [] else Left Truncated
  | otherwise = do
      let size = fromIntegral (littleEndian (ByteString.take 2 bytes))
          raw = fromIntegral (littleEndian (ByteString.take 2 (ByteString.drop 2 bytes))) :: Word16
      if size < 4 || size > ByteString.length bytes
        then Left Truncated
        else do
          let attribute = Attribute{kind = raw .&. 0x3fff, nested = raw .&. 0x8000 /= 0, payload = ByteString.take (size - 4) (ByteString.drop 4 bytes)}
          (attribute :) <$> decodeAttributes (ByteString.drop (aligned size) bytes)

encodeGeneric :: Request -> ByteString.ByteString
encodeGeneric message = ByteString.pack [message.command, message.version, 0, 0] <> encodeAttributes message.attributes

decodeGeneric :: ByteString.ByteString -> Either NetlinkError Request
decodeGeneric bytes = do
  header <- maybe (Left Truncated) Right (exactly 4 bytes)
  attributes <- decodeAttributes (ByteString.drop 4 bytes)
  pure Request{command = ByteString.index header 0, version = ByteString.index header 1, attributes}

reply :: Message -> Either NetlinkError Reply
reply message = case message.kind of
  2 -> do
    code <- maybe (Left Truncated) Right (exactly 4 message.payload)
    let errno = fromIntegral (littleEndian code) :: Int32
    pure (if errno == 0 then Acknowledged else Failed (negate errno))
  3 -> Right Done
  _ -> Right (Data message)

lookupAttribute :: Word16 -> [Attribute] -> Maybe Attribute
lookupAttribute wanted = find (\attribute -> attribute.kind == wanted)

requiredAttribute :: Word16 -> [Attribute] -> Either NetlinkError Attribute
requiredAttribute wanted = maybe (Left (MissingAttribute wanted)) Right . lookupAttribute wanted

nestedAttribute :: Word16 -> [Attribute] -> Attribute
nestedAttribute kind children = Attribute{kind, nested = True, payload = encodeAttributes children}

bytesAttribute :: Word16 -> ByteString.ByteString -> Attribute
bytesAttribute kind payload = Attribute{kind, nested = False, payload}

stringAttribute :: Word16 -> T.Text -> Attribute
stringAttribute kind text = bytesAttribute kind (TE.encodeUtf8 text <> ByteString.singleton 0)

word8Attribute :: Word16 -> Word8 -> Attribute
word8Attribute kind = bytesAttribute kind . ByteString.singleton

word16Attribute :: Word16 -> Word16 -> Attribute
word16Attribute kind = bytesAttribute kind . build . Builder.word16LE

word32Attribute :: Word16 -> Word32 -> Attribute
word32Attribute kind = bytesAttribute kind . build . Builder.word32LE

asWord16 :: Attribute -> Either NetlinkError Word16
asWord16 attribute = maybe (Left Truncated) (Right . fromIntegral . littleEndian) (exactly 2 attribute.payload)

asWord32 :: Attribute -> Either NetlinkError Word32
asWord32 attribute = maybe (Left Truncated) (Right . fromIntegral . littleEndian) (exactly 4 attribute.payload)

asInt64 :: ByteString.ByteString -> Either NetlinkError Int64
asInt64 bytes = maybe (Left Truncated) (Right . fromIntegral . littleEndian) (exactly 8 bytes)

asString :: Attribute -> T.Text
asString attribute = TE.decodeUtf8Lenient (ByteString.takeWhile (/= 0) attribute.payload)

familyRequest :: T.Text -> Request
familyRequest name = Request{command = 3, version = 1, attributes = [stringAttribute 2 name]}

familyIdentifier :: T.Text -> Request -> Either NetlinkError Word16
familyIdentifier name message = either (const (Left (NoFamily name))) asWord16 (requiredAttribute 1 message.attributes)

touched :: Message -> Maybe Word32
touched message
  | message.kind `elem` [16, 17, 20, 21] && ByteString.length message.payload >= 8 = Just (fromIntegral (littleEndian (ByteString.take 4 (ByteString.drop 4 message.payload))))
  | otherwise = Nothing

{- | What the network looks like, as far as a member reacts to it: each interface's up, running and carrier flags, and
each address with the flags that say whether it can be used yet. Netlink repeats much that changes none of this, as
the address it sends again whenever an IPv6 router advertisement refreshes a SLAAC address's lifetimes.
-}
data Facts = Facts
  { links :: Map.Map Word32 Word32
  , addresses :: Map.Map (Word32, ByteString.ByteString) Word8
  }
  deriving stock (Eq, Show)

noFacts :: Facts
noFacts = Facts{links = Map.empty, addresses = Map.empty}

{- | Learns one rtnetlink message and says whether it changed a fact: an interface came or went, went up or down, gained
or lost its carrier; an address was added or removed, or became usable or unusable (duplicate address detection,
deprecation). Anything else, a lifetime refresh included, changes nothing.
-}
learnFacts :: Facts -> Message -> (Facts, Bool)
learnFacts facts message = case message.kind of
  16 | Just (index, flags) <- link -> settle facts{links = Map.insert index (flags .&. linkFlags) facts.links}
  17 | Just (index, _) <- link -> settle facts{links = Map.delete index facts.links, addresses = Map.filterWithKey (\(at, _) _ -> at /= index) facts.addresses}
  20 | Just (key, flags) <- address -> settle facts{addresses = Map.insert key (flags .&. addressFlags) facts.addresses}
  21 | Just (key, _) <- address -> settle facts{addresses = Map.delete key facts.addresses}
  _ -> (facts, False)
 where
  settle after = (after, after /= facts)
  link = do
    header <- exactly 16 message.payload
    pure (fromIntegral (littleEndian (ByteString.take 4 (ByteString.drop 4 header))), fromIntegral (littleEndian (ByteString.take 4 (ByteString.drop 8 header))))
  address = do
    header <- exactly 8 message.payload
    attributes <- eitherToMaybe (decodeAttributes (ByteString.drop 8 message.payload))
    -- IFA_LOCAL is the address itself on point-to-point links, where IFA_ADDRESS is the peer's.
    named <- lookupAttribute 2 attributes <|> lookupAttribute 1 attributes
    let index = fromIntegral (littleEndian (ByteString.take 4 (ByteString.drop 4 header)))
        prefix = ByteString.take 2 header
    pure ((index, prefix <> named.payload), ByteString.index header 2)
  -- IFF_UP, IFF_RUNNING, IFF_LOWER_UP.
  linkFlags = 0x1 .|. 0x40 .|. 0x10000
  -- IFA_F_DADFAILED, IFA_F_DEPRECATED, IFA_F_TENTATIVE.
  addressFlags = 0x08 .|. 0x20 .|. 0x40
