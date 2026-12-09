module Main (main) where

import Data.Bits (shift)
import Data.ByteString qualified as ByteString
import Data.Word (Word16, Word32, Word8)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Hedgehog.Range qualified as Range
import Island.Core.Netlink
import Island.Core.Route (replaceRoute)
import Island.Core.WireGuard

main :: IO ()
main = defaultMain [checkParallel $$discover]

bytes :: Int -> Gen ByteString.ByteString
bytes size = Gen.bytes (Range.singleton size)

attribute :: Gen Attribute
attribute = Attribute <$> Gen.word16 (Range.linear 0 0x3fff) <*> Gen.bool <*> Gen.bytes (Range.linear 0 40)

ip :: Gen IpAddress
ip = Gen.choice [V4 <$> bytes 4, V6 <$> bytes 16]

destination :: Gen Destination
destination = Destination <$> ip <*> Gen.word16 Range.linearBounded

allowed :: Gen Allowed
allowed = Allowed <$> ip <*> Gen.word8 (Range.linear 0 128)

peerReport :: Gen PeerReport
peerReport =
  PeerReport
    <$> bytes 32
    <*> bytes 32
    <*> Gen.maybe destination
    <*> Gen.integral (Range.linear 0 4_000_000_000)
    <*> Gen.integral (Range.linear 0 999_999_999)
    <*> Gen.list (Range.linear 0 4) allowed
    <*> Gen.word16 Range.linearBounded

deviceReport :: Gen DeviceReport
deviceReport = DeviceReport <$> Gen.maybe (bytes 32) <*> Gen.maybe (bytes 32) <*> Gen.maybe (Gen.word16 Range.linearBounded) <*> Gen.list (Range.linear 0 5) peerReport

prop_attributes_roundtrip :: Property
prop_attributes_roundtrip = property do
  attributes <- forAll (Gen.list (Range.linear 0 8) attribute)
  decodeAttributes (encodeAttributes attributes) === Right attributes

prop_messages_roundtrip :: Property
prop_messages_roundtrip = property do
  messages <- forAll (Gen.list (Range.linear 0 5) (Message <$> Gen.word16 Range.linearBounded <*> Gen.word16 Range.linearBounded <*> Gen.word32 Range.linearBounded <*> Gen.word32 Range.linearBounded <*> Gen.bytes (Range.linear 0 64)))
  decodeMessages (foldMap encodeMessage messages) === Right messages

prop_truncated_messages_are_refused :: Property
prop_truncated_messages_are_refused = property do
  message <- forAll (Message 16 1 1 0 <$> Gen.bytes (Range.linear 1 64))
  cut <- forAll (Gen.int (Range.linear 1 (15 + ByteString.length message.payload)))
  decodeMessages (ByteString.take cut (encodeMessage message)) === Left Truncated

prop_destination_roundtrip :: Property
prop_destination_roundtrip = property do
  at <- forAll destination
  decodeDestination (encodeDestination at) === Just at

prop_device_report_roundtrip :: Property
prop_device_report_roundtrip = property do
  report <- forAll deviceReport
  decodeDevice Request{command = 0, version = 1, attributes = reportAttributes report} === Right report

prop_split_dumps_merge :: Property
prop_split_dumps_merge = property do
  report <- forAll deviceReport
  peer <- forAll peerReport
  more <- forAll (Gen.list (Range.linear 1 4) allowed)
  let withAllowed entries = PeerReport{publicKey = peer.publicKey, presharedKey = peer.presharedKey, endpoint = peer.endpoint, handshake = peer.handshake, handshakeNanos = peer.handshakeNanos, allowed = entries, keepalive = peer.keepalive}
      withPeers peers = DeviceReport{publicKey = report.publicKey, privateKey = report.privateKey, listenPort = report.listenPort, peers = report.peers <> peers}
      whole = withPeers [withAllowed (peer.allowed <> more)]
      first = withPeers [peer]
      second = DeviceReport{publicKey = Nothing, privateKey = Nothing, listenPort = Nothing, peers = [withAllowed more]}
  parts <- traverse (\part -> evalEither (decodeDevice Request{command = 0, version = 1, attributes = reportAttributes part})) [first, second]
  mergeReports parts === whole

prop_generic_roundtrip :: Property
prop_generic_roundtrip = property do
  request <- forAll (Request <$> Gen.word8 Range.linearBounded <*> Gen.word8 Range.linearBounded <*> Gen.list (Range.linear 0 6) attribute)
  decodeGeneric (encodeGeneric request) === Right request

prop_removing_a_peer_encodes_as_the_kernel_expects :: Property
prop_removing_a_peer_encodes_as_the_kernel_expects = withTests 1 $ property do
  let key = ByteString.replicate 32 1
      update = deviceUpdate "wg0" [(peerUpdate key){remove = True}]
  encodeGeneric (setDevice update)
    === ByteString.pack ([1, 1, 0, 0, 8, 0, 2, 0, 0x77, 0x67, 0x30, 0, 0x34, 0, 8, 0x80, 0x30, 0, 0, 0x80, 0x24, 0, 1, 0] <> replicate 32 1 <> [8, 0, 3, 0, 1, 0, 0, 0])

prop_route_encodes_as_the_kernel_expects :: Property
prop_route_encodes_as_the_kernel_expects = withTests 1 $ property do
  replaceRoute 5 Allowed{address = V4 (ByteString.pack [10, 20, 0, 1]), prefix = 24}
    === ByteString.pack [2, 24, 0, 0, 254, 3, 253, 1, 0, 0, 0, 0, 8, 0, 1, 0, 10, 20, 0, 0, 8, 0, 4, 0, 5, 0, 0, 0]

prop_kernel_replies_decode :: Property
prop_kernel_replies_decode = withTests 1 $ property do
  let errorWith code = Message{kind = 2, flags = 0, sequence = 1, port = 0, payload = ByteString.pack code <> ByteString.replicate 16 0}
  reply (errorWith [0, 0, 0, 0]) === Right Acknowledged
  reply (errorWith [0xef, 0xff, 0xff, 0xff]) === Right (Failed 17)
  reply Message{kind = 3, flags = 2, sequence = 1, port = 0, payload = ByteString.replicate 4 0} === Right Done

prop_addresses_render :: Property
prop_addresses_render = withTests 1 $ property do
  let v6 = renderIp . V6 . ByteString.pack
  renderIp (V4 (ByteString.pack [203, 0, 113, 2])) === "203.0.113.2"
  v6 ([0x20, 0x01, 0x0d, 0xb8] <> replicate 11 0 <> [1]) === "2001:db8::1"
  v6 (replicate 16 0) === "::"
  v6 (replicate 15 0 <> [1]) === "::1"
  v6 ([0x20, 0x01, 0x0d, 0xb8, 0, 0, 0, 1] <> concat (replicate 4 [0, 1])) === "2001:db8:0:1:1:1:1:1"
  v6 ([0xfe, 0x80] <> replicate 6 0 <> [0, 1, 0, 0, 0, 0, 0, 1]) === "fe80::1:0:0:1"

prop_subnets_mask :: Property
prop_subnets_mask = withTests 1 $ property do
  let v4 = V4 . ByteString.pack
  (subnetOf Allowed{address = v4 [10, 20, 0, 3], prefix = 24}).address === v4 [10, 20, 0, 0]
  (subnetOf Allowed{address = v4 [10, 20, 31, 3], prefix = 20}).address === v4 [10, 20, 16, 0]
  (subnetOf Allowed{address = v4 [10, 20, 31, 3], prefix = 32}).address === v4 [10, 20, 31, 3]

prop_a_restarted_peer_is_removed_and_added_again_as_it_was_with_the_new_key :: Property
prop_a_restarted_peer_is_removed_and_added_again_as_it_was_with_the_new_key = property do
  peer <- forAll peerReport
  key <- forAll (bytes 32)
  case restartedPeer peer key of
    [gone, back] -> do
      gone.remove === True
      gone.publicKey === peer.publicKey
      back.remove === False
      back.publicKey === peer.publicKey
      back.presharedKey === Just key
      back.endpoint === peer.endpoint
      back.allowed === Just peer.allowed
      back.keepalive === (if peer.keepalive == 0 then Nothing else Just peer.keepalive)
    other -> do
      annotateShow other
      failure

word32 :: Word32 -> ByteString.ByteString
word32 value = ByteString.pack [fromIntegral (shift value (negate (8 * byte))) | byte <- [0 .. 3]]

linkMessage :: Word16 -> Word32 -> Word32 -> Message
linkMessage kind index flags = Message{kind, flags = 0, sequence = 0, port = 0, payload = ByteString.pack [0, 0, 1, 0] <> word32 index <> word32 flags <> word32 0}

addressMessage :: Word16 -> Word32 -> Word8 -> ByteString.ByteString -> ByteString.ByteString -> Message
addressMessage kind index flags address lifetimes =
  Message
    { kind
    , flags = 0
    , sequence = 0
    , port = 0
    , payload = ByteString.pack [2, 24, flags, 0] <> word32 index <> encodeAttributes [Attribute{kind = 1, nested = False, payload = address}, Attribute{kind = 6, nested = False, payload = lifetimes}]
    }

-- | Each message learned in turn, with whether it changed a fact.
changes :: [Message] -> [Bool]
changes = snd . foldl' (\(facts, said) message -> let (after, changed) = learnFacts facts message in (after, said <> [changed])) (noFacts, [])

prop_a_refreshed_address_is_no_change_but_a_new_or_removed_one_is :: Property
prop_a_refreshed_address_is_no_change_but_a_new_or_removed_one_is = property do
  index <- forAll (Gen.word32 (Range.linear 1 64))
  address <- forAll (bytes 4)
  refreshes <- forAll (Gen.list (Range.linear 1 5) (bytes 16))
  other <- forAll (Gen.filter (/= address) (bytes 4))
  let added = addressMessage 20 index 0 address
  changes (fmap added (mempty : refreshes)) === True : fmap (const False) refreshes
  changes [added mempty, addressMessage 20 index 0 other mempty] === [True, True]
  changes [added mempty, addressMessage 21 index 0 address mempty, addressMessage 21 index 0 address mempty] === [True, True, False]
  -- Duplicate address detection finishing makes the address usable: a change.
  changes [addressMessage 20 index 0x40 address mempty, added mempty] === [True, True]

prop_a_link_changes_only_when_it_comes_goes_or_goes_up_or_down :: Property
prop_a_link_changes_only_when_it_comes_goes_or_goes_up_or_down = property do
  index <- forAll (Gen.word32 (Range.linear 1 64))
  let up = 0x1 + 0x40 + 0x10000
  changes [linkMessage 16 index up, linkMessage 16 index up, linkMessage 16 index (up + 0x100)] === [True, False, False]
  changes [linkMessage 16 index up, linkMessage 16 index 0x1, linkMessage 16 index up] === [True, True, True]
  changes [linkMessage 16 index up, linkMessage 17 index up, linkMessage 17 index up] === [True, True, False]
  changes [linkMessage 16 index up, addressMessage 20 index 0 (ByteString.pack [10, 0, 0, 1]) mempty, linkMessage 17 index 0] === [True, True, True]
