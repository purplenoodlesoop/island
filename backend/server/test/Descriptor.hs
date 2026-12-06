{-# LANGUAGE TemplateHaskell #-}

module Descriptor
  ( networkTests
  ) where

import Control.Monad (foldM)
import Data.Bits (complement, shiftR)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.ByteString.Base64 qualified as Base64
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word64, Word8)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Island.Core.Address (Address (..), Pool (..))
import Island.Core.Roster (LockKey (..), Policy (..), Roster (Roster), RosterError (..))
import Island.Core.Roster qualified as Roster
import Island.Server.Lock (LockPrivate, LockPublic (..), lockKeyPair)
import Island.Server.Network
import Island.Server.Roster (RosterProblem (..), Trust (..), Verified (..), carrying, countersign, signRoster, verifySigned)
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire

networkTests :: Group
networkTests = $$discover

sequenceOf :: Int -> (Int -> Int) -> ByteString.ByteString
sequenceOf size step = ByteString.pack [fromIntegral (step at `mod` 256) :: Word8 | at <- [0 .. size - 1]]

-- Gen.bytes draws every byte through the generator, which is slow for keys
-- as long as ML-DSA's and ML-KEM's; a seeded stream is enough for
-- properties about the encoding.
genBlob :: Int -> Gen ByteString.ByteString
genBlob size = fst . ByteString.unfoldrN size (\state -> Just (fromIntegral (state `shiftR` 56), state * 6364136223846793005 + 1442695040888963407)) <$> Gen.word64 Range.constantBounded

genText :: Gen T.Text
genText = Gen.text (Range.linear 0 24) Gen.unicode

genKey :: Gen T.Text
genKey = TE.decodeUtf8 . Base64.encode <$> Gen.bytes (Range.singleton 32)

genAddress :: Gen T.Text
genAddress = T.intercalate "." . fmap (T.pack . show) <$> Gen.list (Range.singleton 4) (Gen.int (Range.linear 0 255))

genLockKey :: Gen LockKey
genLockKey = LockKey <$> Gen.bytes (Range.singleton 32) <*> genBlob 1952 <*> genText <*> Gen.bool

genMachine :: Gen NetworkMachine
genMachine = NetworkMachine <$> genText <*> genAddress <*> genKey

genNetwork :: Gen Network
genNetwork = do
  host <- genText
  port <- Gen.word32 Range.linearBounded
  certificate <- Gen.bytes (Range.linear 0 300)
  hubKey <- genKey
  hubAddress <- genAddress
  edgeKey <- genKey
  edgeAddress <- genAddress
  edgeName <- genText
  edgePort <- Gen.word32 Range.linearBounded
  prefix <- Gen.word32 (Range.linear 0 32)
  coordinatorPort <- Gen.word32 Range.linearBounded
  edgeKem <- genBlob 1184
  hubSigning <- LockPublic <$> Gen.bytes (Range.singleton 32) <*> genBlob 1952
  poolFirst <- genAddress
  poolLast <- genAddress
  machines <- Gen.list (Range.linear 0 3) genMachine
  lockKeys <- Gen.list (Range.linear 0 3) genLockKey
  minRosterVersion <- Gen.word64 Range.linearBounded
  deliverPort <- Gen.word32 Range.linearBounded
  rosterDigest <- Gen.choice [pure "", Gen.bytes (Range.singleton 32)]
  previous <- Gen.choice [pure "", Gen.bytes (Range.singleton 32)]
  pure Network{..}

flipped :: ByteString.ByteString -> ByteString.ByteString
flipped bytes = if ByteString.null bytes then "\1" else ByteString.map complement bytes

changes :: [(String, Network -> Network)]
changes =
  [ ("host", \Network{..} -> Network{host = host <> "x", ..})
  , ("port", \Network{..} -> Network{port = port + 1, ..})
  , ("certificate", \Network{..} -> Network{certificate = certificate <> "\0", ..})
  , ("hubKey", \Network{..} -> Network{hubKey = hubKey <> "x", ..})
  , ("hubAddress", \Network{..} -> Network{hubAddress = hubAddress <> "x", ..})
  , ("edgeKey", \Network{..} -> Network{edgeKey = edgeKey <> "x", ..})
  , ("edgeAddress", \Network{..} -> Network{edgeAddress = edgeAddress <> "x", ..})
  , ("edgeName", \Network{..} -> Network{edgeName = edgeName <> "x", ..})
  , ("edgePort", \Network{..} -> Network{edgePort = edgePort + 1, ..})
  , ("prefix", \Network{..} -> Network{prefix = prefix + 1, ..})
  , ("coordinatorPort", \Network{..} -> Network{coordinatorPort = coordinatorPort + 1, ..})
  , ("edgeKem", \Network{..} -> Network{edgeKem = flipped edgeKem, ..})
  , ("hubSigning.ed25519", \Network{..} -> Network{hubSigning = LockPublic{ed25519 = flipped hubSigning.ed25519, mlDsa = hubSigning.mlDsa}, ..})
  , ("hubSigning.mlDsa", \Network{..} -> Network{hubSigning = LockPublic{ed25519 = hubSigning.ed25519, mlDsa = flipped hubSigning.mlDsa}, ..})
  , ("poolFirst", \Network{..} -> Network{poolFirst = poolFirst <> "x", ..})
  , ("poolLast", \Network{..} -> Network{poolLast = poolLast <> "x", ..})
  , ("machines", \Network{..} -> Network{machines = machines <> [NetworkMachine "" "" ""], ..})
  , ("lockKeys", \Network{..} -> Network{lockKeys = lockKeys <> [LockKey "" "" "" False], ..})
  , ("minRosterVersion", \Network{..} -> Network{minRosterVersion = minRosterVersion + 1, ..})
  , ("deliverPort", \Network{..} -> Network{deliverPort = deliverPort + 1, ..})
  , ("rosterDigest", \Network{..} -> Network{rosterDigest = flipped rosterDigest, ..})
  , ("previous", \Network{..} -> Network{previous = flipped previous, ..})
  ]

prop_networks_round_trip_canonically :: Property
prop_networks_round_trip_canonically = withTests 200 $ property do
  network <- forAll genNetwork
  let bytes = encodeNetwork network
  decodeNetwork bytes === Right network
  fmap encodeNetwork (decodeNetwork bytes) === Right bytes

prop_any_one_change_moves_the_digest :: Property
prop_any_one_change_moves_the_digest = withTests 400 $ property do
  network <- forAll genNetwork
  (_, change) <- forAllWith fst (Gen.element changes)
  networkDigest (encodeNetwork (change network)) /== networkDigest (encodeNetwork network)

prop_every_field_has_a_change :: Property
prop_every_field_has_a_change = withTests 1 $ property do
  length changes === 22

prop_foreign_bytes_are_refused :: Property
prop_foreign_bytes_are_refused = withTests 50 $ property do
  network <- forAll genNetwork
  let bytes = encodeNetwork network
  decodeNetwork (bytes <> ByteString.pack [0xb8, 0x01, 0x01]) === Left NotCanonical
  decodeNetwork (ByteString.pack [0x08, 0x02] <> ByteString.drop 2 bytes) === Left (UnknownVersion 2)
  decodeNetwork (encodeNetwork network{edgeKem = ByteString.take 32 network.edgeKem}) === Left (WrongLength "edgeKem")
  decodeNetwork (encodeNetwork network{previous = "short"}) === Left (WrongLength "previous")

genInvite :: Gen Invite
genInvite = do
  code <- TE.decodeUtf8 . Base16.encode <$> Gen.bytes (Range.singleton 24)
  host <- Gen.choice [genAddress, pure "2001:db8::1", Gen.text (Range.linear 1 20) Gen.alphaNum, Gen.filter (T.all (`notElem` ("[]" :: String))) (Gen.text (Range.linear 1 12) Gen.unicode)]
  port <- Gen.word32 (Range.linear 1 65535)
  digest <- Gen.bytes (Range.singleton 32)
  pure Invite{..}

prop_invites_round_trip :: Property
prop_invites_round_trip = withTests 300 $ property do
  invite <- forAll genInvite
  parseInvite (renderInvite invite) === Right invite
  parseInvite ("  " <> renderInvite invite <> "\n") === Right invite

prop_other_text_is_no_invite :: Property
prop_other_text_is_no_invite = withTests 1 $ property do
  mapM_ (\text -> parseInvite text === Left NotAnInvite) ["", "1234", "island:enrol?code=abc", "https://example.com/?code=abc", "island:enrol?code=abc&edge=203.0.113.10%3A7443&network=short"]

vectorJson :: ByteString.ByteString
vectorJson =
  TE.encodeUtf8 $
    T.concat
      [ "{\"host\":\"203.0.113.10\",\"port\":7443,"
      , "\"certificate\":\"-----BEGIN CERTIFICATE-----\\n" <> T.intercalate "\\n" (T.chunksOf 64 (base64 (sequenceOf 100 (* 7)))) <> "\\n-----END CERTIFICATE-----\\n\","
      , "\"hubKey\":\"wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g=\",\"hubAddress\":\"10.66.0.1\","
      , "\"edgeKey\":\"mOiXeeJ2nnJGIUHiEs7BlKeFotl7WT7r/iOyvurMzW8=\",\"edgeAddress\":\"10.66.0.3\",\"edgeName\":\"edge\","
      , "\"edgePort\":51820,\"prefix\":24,\"coordinatorPort\":7400,"
      , "\"edgeKem\":\"" <> base64 (sequenceOf 1184 id) <> "\","
      , "\"hubSigning\":{\"ed25519\":\"" <> base64 (sequenceOf 32 (+ 1)) <> "\",\"mlDsa\":\"" <> base64 (sequenceOf 1952 (* 3)) <> "\"},"
      , "\"poolFirst\":\"10.66.0.10\",\"poolLast\":\"10.66.0.200\","
      , "\"machines\":[{\"name\":\"server\",\"address\":\"10.66.0.2\",\"publicKey\":\"bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=\"}],"
      , "\"lockKeys\":[{\"name\":\"phone\",\"ed25519\":\"" <> base64 (sequenceOf 32 (* 5)) <> "\",\"mlDsa\":\"" <> base64 (sequenceOf 1952 (* 11)) <> "\"},"
      , "{\"name\":\"recovery\",\"ed25519\":\"" <> base64 (sequenceOf 32 (* 13)) <> "\",\"mlDsa\":\"" <> base64 (sequenceOf 1952 (* 17)) <> "\",\"recovery\":true}],"
      , "\"minRosterVersion\":3,"
      , "\"rosterDigest\":\"" <> TE.decodeUtf8 (Base16.encode (sequenceOf 32 id)) <> "\"}"
      ]
 where
  base64 = TE.decodeUtf8 . Base64.encode

prop_the_shared_vector_has_its_digest :: Property
prop_the_shared_vector_has_its_digest = withTests 1 $ property do
  network <- evalEither (fromDeployment vectorJson)
  let bytes = encodeNetwork network
  ByteString.length bytes === 7568
  Base16.encode (networkDigest bytes) === "871bad66312c814b274304d98dc5a5b5caee137cc8683403a8583ac01cf0d6a5"
  Base16.encode (requestToken "00112233445566778899aabbccddeeff0011223344556677") === "41cce86e7ddfda8770fcdc7553927b3172036b7b8a85fba9142873a8ae98e1b4"
  renderInvite Invite{code = "00112233445566778899aabbccddeeff0011223344556677", host = network.host, port = network.port, digest = networkDigest bytes}
    === "island:enrol?code=00112233445566778899aabbccddeeff0011223344556677&edge=203.0.113.10%3A7443&network=hxutZjEsgUsnQwTZjcWltcruE3zIaDQDqFg6wBzw1qU"
  fmap (.deliverPort) (decodeNetwork bytes) === Right 740

prop_a_later_version_names_the_one_it_replaces :: Property
prop_a_later_version_names_the_one_it_replaces = withTests 50 $ property do
  before <- forAll genNetwork
  later <- forAll genNetwork
  let bytes = following (encodeNetwork before) later
  next <- evalEither (decodeNetwork bytes)
  next.previous === networkDigest (encodeNetwork before)
  content next === content later

prop_changes_read_in_plain_words :: Property
prop_changes_read_in_plain_words = withTests 1 $ property do
  network <- evalEither (fromDeployment vectorJson)
  let nas = NetworkMachine{name = "nas", address = "10.66.0.5", publicKey = "CwiFBZYYBrpEkbg+y57uF2+NAnEz9j2qPQRpnNs4+7k="}
  changesBetween network network === []
  changesBetween network network{machines = network.machines <> [nas]} === ["Adds machine nas · 10.66.0.5"]
  changesBetween network network{certificate = "other"} === ["Replaces the edge's certificate"]
  changesBetween network network{hubSigning = LockPublic{ed25519 = flipped network.hubSigning.ed25519, mlDsa = network.hubSigning.mlDsa}} === ["Replaces home's directory key"]

type Signer = (LockPublic, LockPrivate)

lockOf :: T.Text -> Bool -> Signer -> LockKey
lockOf name recovery (public, _) = LockKey{ed25519 = public.ed25519, mlDsa = public.mlDsa, name, recovery}

trustFor :: [LockKey] -> Trust
trustFor genesis =
  Trust
    { policy = Policy{pool = Pool{first = Address 10, last = Address 20}, reservedKeys = Set.empty, reservedAddresses = Set.empty, minVersion = 0, pinnedDigest = Nothing}
    , genesis
    }

moved :: Roster -> Word64 -> ByteString.ByteString -> ByteString.ByteString -> Roster
moved roster version previous network = Roster{version, members = roster.members, lockKeys = roster.lockKeys, previous, network}

after :: Verified -> Word64 -> Roster
after verified version = moved verified.roster version (Roster.rosterDigest (verified.signed ^. #roster)) verified.roster.network

refused :: RosterProblem -> IO (Either RosterProblem Verified) -> PropertyT IO ()
refused problem checking = evalIO checking >>= either (=== problem) (const failure)

made :: PropertyT IO Signer
made = evalMaybe =<< evalIO lockKeyPair

signedBy :: [Signer] -> Roster -> PropertyT IO Wire.SignedRoster
signedBy signers roster = case signers of
  [] -> failure
  (public, private) : rest -> do
    first <- evalMaybe =<< evalIO (signRoster public private roster)
    foldM (\signed (otherPublic, otherPrivate) -> evalMaybe =<< evalIO (countersign otherPublic otherPrivate signed)) first rest

data Island = Island
  { trust :: Trust
  , alpha :: Signer
  , beta :: Signer
  , first :: Verified
  , genesis :: ByteString.ByteString
  , next :: ByteString.ByteString
  }

island :: PropertyT IO Island
island = do
  alpha <- made
  beta <- made
  started <- forAll genNetwork
  changed <- forAll genNetwork
  let keys = [lockOf "alpha" False alpha, lockOf "beta" False beta]
      trust = trustFor keys
      genesis = encodeNetwork (content started)
      roster = Roster{version = 1, members = [], lockKeys = keys, previous = mempty, network = mempty}
  signed <- signedBy [alpha] roster
  first <- evalEither =<< evalIO (verifySigned trust Nothing signed)
  pure Island{trust, alpha, beta, first, genesis, next = following genesis changed}

changeTo :: Island -> ByteString.ByteString -> Roster
changeTo held bytes = moved (after held.first 2) 2 (Roster.rosterDigest (held.first.signed ^. #roster)) (networkDigest bytes)

prop_a_new_version_needs_two_trusted_devices :: Property
prop_a_new_version_needs_two_trusted_devices = withTests 5 $ property do
  held <- island
  let candidate = changeTo held held.next
  once <- carrying held.next <$> signedBy [held.alpha] candidate
  refused Incomplete (verifySigned held.trust (Just held.first) once)
  twice <- carrying held.next <$> signedBy [held.alpha, held.alpha] candidate
  refused Incomplete (verifySigned held.trust (Just held.first) twice)
  both <- carrying held.next <$> signedBy [held.alpha, held.beta] candidate
  approved <- evalEither =<< evalIO (verifySigned held.trust (Just held.first) both)
  approved.descriptor === Just held.next
  approved.roster.network === networkDigest held.next
  member <- carrying "padding the edge added" <$> signedBy [held.alpha] (after approved 3)
  later <- evalEither =<< evalIO (verifySigned held.trust (Just approved) member)
  later.descriptor === Just held.next
  later.signed ^. #network === ""

prop_the_recovery_key_alone_approves_a_version :: Property
prop_the_recovery_key_alone_approves_a_version = withTests 3 $ property do
  held <- island
  recovery <- made
  let keys = held.first.roster.lockKeys <> [lockOf "recovery" True recovery]
  base <- signedBy [held.alpha, held.beta] Roster{version = 2, members = [], lockKeys = keys, previous = Roster.rosterDigest (held.first.signed ^. #roster), network = mempty}
  trusted <- evalEither =<< evalIO (verifySigned held.trust (Just held.first) base)
  let candidate = moved (after trusted 3) 3 (Roster.rosterDigest (trusted.signed ^. #roster)) (networkDigest held.next)
  alone <- carrying held.next <$> signedBy [recovery] candidate
  approved <- evalEither =<< evalIO (verifySigned held.trust (Just trusted) alone)
  approved.descriptor === Just held.next

prop_unsigned_and_hub_signed_versions_are_refused :: Property
prop_unsigned_and_hub_signed_versions_are_refused = withTests 3 $ property do
  held <- island
  hub <- made
  let candidate = changeTo held held.next
  signed <- carrying held.next <$> signedBy [held.alpha, held.beta] candidate
  let unsigned = signed & #signer .~ "" & #ed25519Signature .~ "" & #mlDsaSignature .~ "" & #countersignatures .~ []
  refused UnknownSigner (verifySigned held.trust (Just held.first) unsigned)
  byHub <- carrying held.next <$> signedBy [hub] candidate
  refused UnknownSigner (verifySigned held.trust (Just held.first) byHub)
  hubTwice <- carrying held.next <$> signedBy [held.alpha, hub] candidate
  refused Incomplete (verifySigned held.trust (Just held.first) hubTwice)

prop_versions_the_edge_forges_are_refused :: Property
prop_versions_the_edge_forges_are_refused = withTests 5 $ property do
  held <- island
  other <- forAll genNetwork
  let candidate = changeTo held held.next
      forged = following held.genesis other
  signed <- signedBy [held.alpha, held.beta] candidate
  refused (Rejected NetworkMissing) (verifySigned held.trust (Just held.first) signed)
  refused (Rejected NetworkMissing) (verifySigned held.trust (Just held.first) (carrying forged signed))
  refused (Rejected NetworkMissing) (verifySigned held.trust (Just held.first) (carrying "not a network" signed))
  let renamed = signed & #roster .~ (signed ^. #roster <> ByteString.pack [0x2a, 0x00])
  refused BadSignature (verifySigned held.trust (Just held.first) (carrying held.next renamed))
  unchanged <- signedBy [held.alpha] (after held.first 2)
  plain <- evalEither =<< evalIO (verifySigned held.trust (Just held.first) (carrying forged unchanged))
  plain.descriptor === Nothing
  plain.signed ^. #network === ""

prop_versions_chain_from_the_one_in_force :: Property
prop_versions_chain_from_the_one_in_force = withTests 5 $ property do
  held <- island
  later <- forAll genNetwork
  approved <- evalEither =<< evalIO . verifySigned held.trust (Just held.first) . carrying held.next =<< signedBy [held.alpha, held.beta] (changeTo held held.next)
  let base = after approved 3
      towards bytes = moved base 3 base.previous bytes
      linked = following held.next later
      stale = following held.genesis later
  onward <- carrying linked <$> signedBy [held.alpha, held.beta] (towards (networkDigest linked))
  taken <- evalEither =<< evalIO (verifySigned held.trust (Just approved) onward)
  taken.descriptor === Just linked
  skipped <- carrying stale <$> signedBy [held.alpha, held.beta] (towards (networkDigest stale))
  refused (Rejected NetworkUnlinked) (verifySigned held.trust (Just approved) skipped)
  back <- signedBy [held.alpha, held.beta] (towards mempty)
  refused (Rejected NetworkUnlinked) (verifySigned held.trust (Just approved) back)
