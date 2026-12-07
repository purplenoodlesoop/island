module Main (main) where

import Crypto.PubKey.Curve25519 qualified as X25519
import Data.Bits (xor)
import Data.ByteArray (ByteArrayAccess, convert)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.ByteString.Base64 qualified as Base64
import Data.Char (isAsciiLower, isDigit)
import Data.Either (isLeft, isRight)
import Data.Foldable (fold, for_)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time (UTCTime (..), addUTCTime, fromGregorian)
import Hedgehog hiding (label)
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Hedgehog.Range qualified as Range
import Island.Core.Address
import Island.Core.Authority
import Island.Core.Drain
import Island.Core.Dump
import Island.Core.Enum (enumerate)
import Island.Core.Hub
import Island.Core.Invite
import Island.Core.Keys
import Island.Core.Mesh
import Island.Core.Peers
import Island.Core.Phrase
import Island.Core.Roster

prop_drain_opens_only_under_its_label :: Property
prop_drain_opens_only_under_its_label = property do
  kem <- forAll (Gen.bytes (Range.singleton 32))
  agreement <- forAll (Gen.bytes (Range.singleton 32))
  plain <- forAll (Gen.bytes (Range.linear 0 512))
  sealed <- evalIO (seal (drainSecret kem agreement) (drainLabel "ours") plain)
  unseal (drainSecret kem agreement) (drainLabel "ours") sealed === Just plain
  unseal (drainSecret kem agreement) (drainLabel "theirs") sealed === Nothing
  unseal (drainSecret agreement kem) (drainLabel "ours") sealed === Nothing

drainNow :: UTCTime
drainNow = UTCTime (fromGregorian 2026 12 8) 36000

prop_drain_reads_each_platform_stamp :: Property
prop_drain_reads_each_platform_stamp = withTests 1 $ property do
  stampOf "2026-12-08T11:59:00.250+02:00 tunnel follow: up" === Just (addUTCTime (-59.75) drainNow)
  stampOf "2026-12-08T09:59:00Z helper tunnel: up" === Just (addUTCTime (-60) drainNow)
  stampOf "no time here" === Nothing

prop_drain_push_carries_stamps_and_drops_the_stale :: Property
prop_drain_push_carries_stamps_and_drops_the_stale = withTests 1 $ property do
  let lines' =
        [ "2026-11-20T10:00:00Z tunnel follow: long ago"
        , "2026-12-08T09:00:00Z tunnel follow: an hour ago"
        , "  and its second line"
        , ""
        , "2027-01-01T00:00:00Z tunnel follow: a clock ahead"
        ]
  pushOf "mac" drainNow lines'
    === Push
      { streams =
          [ Stream
              { stream = Labels{job = "island-devices", device = "mac"}
              , values =
                  [ ("1796720400000000000", "2026-12-08T09:00:00Z tunnel follow: an hour ago")
                  , ("1796720400000000000", "  and its second line")
                  , ("1796724000000000000", "2027-01-01T00:00:00Z tunnel follow: a clock ahead")
                  ]
              }
          ]
      }
  pushOf "mac" drainNow ["2026-11-20T10:00:00Z tunnel follow: long ago"] === Push{streams = []}

prop_drain_members_round_trip :: Property
prop_drain_members_round_trip = withTests 1 $ property do
  let members = [("AAAA=", "mac-yakov"), ("BBBB=", "pixel-yakov")]
  membersFrom (membersText members) === Map.fromList members

main :: IO ()
main = defaultMain [checkParallel $$discover]

prop_address_roundtrip :: Property
prop_address_roundtrip = property do
  octets <- forAll (Gen.list (Range.singleton 4) (Gen.int (Range.linear 0 255)))
  let text = T.intercalate "." (fmap (T.pack . show) octets)
  fmap renderAddress (parseAddress text) === Just text

prop_address_rejects :: Property
prop_address_rejects = withTests 1 $ property do
  parseAddress "10.20.0.256" === Nothing
  parseAddress "10.20.0" === Nothing
  parseAddress "10.20.0.4294967296" === Nothing
  parseAddress "10.20..1" === Nothing

prop_allocate_skips_taken :: Property
prop_allocate_skips_taken = withTests 1 $ property do
  let address = fromMaybe (Address 0) . parseAddress
      pool = Pool{first = address "10.20.0.10", last = address "10.20.0.12"}
      taken = Set.fromList [address "10.20.0.10", address "10.20.0.11"]
  allocate pool taken === Right (address "10.20.0.12")
  allocate pool (Set.insert (address "10.20.0.12") taken) === Left PoolExhausted

prop_ordinary_allocation_skips_limited :: Property
prop_ordinary_allocation_skips_limited = property do
  firstOctet <- forAll (Gen.integral (Range.linear 1 200))
  size <- forAll (Gen.integral (Range.linear 1 40))
  let pool = Pool{first = Address firstOctet, last = Address (firstOctet + size)}
      inPool = Gen.integral (Range.linear firstOctet (firstOctet + size))
  limited <- Set.map Address <$> forAll (Gen.set (Range.linear 0 10) inPool)
  taken <- Set.map Address <$> forAll (Gen.set (Range.linear 0 10) inPool)
  case allocateOrdinary pool limited taken of
    Right address -> do
      assert (Set.notMember address limited)
      assert (Set.notMember address taken)
      assert (address >= pool.first && address <= pool.last)
    Left PoolExhausted -> Set.size (Set.union limited taken) === fromIntegral size + 1

prop_fixed_address_rules :: Property
prop_fixed_address_rules = withTests 1 $ property do
  let address = fromMaybe (Address 0) . parseAddress
      pool = Pool{first = address "10.20.0.20", last = address "10.20.0.30"}
      taken = Set.fromList [address "10.20.0.21"]
  fixedAt pool taken (address "10.20.0.25") === Right (address "10.20.0.25")
  fixedAt pool taken (address "10.20.0.21") === Left AddressTaken
  fixedAt pool taken (address "10.20.0.19") === Left OutsidePool
  fixedAt pool taken (address "10.20.0.31") === Left OutsidePool
  fixedAt pool taken (address "10.20.0.20") === Right (address "10.20.0.20")
  fixedAt pool taken (address "10.20.0.30") === Right (address "10.20.0.30")

prop_limited_pairs_only_with_the_hub :: Property
prop_limited_pairs_only_with_the_hub = property do
  let key = Gen.text (Range.singleton 8) Gen.alphaNum
  hub <- forAll key
  a <- forAll (Gen.filter (/= hub) key)
  b <- forAll (Gen.filter (`notElem` [hub, a]) key)
  limitedA <- forAll Gen.bool
  limitedB <- forAll Gen.bool
  let limited = Set.fromList ([a | limitedA] <> [b | limitedB])
  assert (pairAllowed hub limited a hub)
  assert (pairAllowed hub limited hub a)
  pairAllowed hub limited a b === not (limitedA || limitedB)
  pairAllowed hub limited b a === not (limitedA || limitedB)

prop_a_limited_member_is_told_of_no_partner_but_the_hub :: Property
prop_a_limited_member_is_told_of_no_partner_but_the_hub = property do
  let key = Gen.text (Range.singleton 8) Gen.alphaNum
  hub <- forAll key
  others <- forAll (Gen.set (Range.linear 1 8) (Gen.filter (/= hub) key))
  limited <- forAll (Gen.subset others)
  me <- forAll (Gen.element (Set.toList others))
  let everyone = hub : Set.toList others
      told = Set.fromList (partners hub limited me id everyone)
  assert (Set.member hub told)
  assert (Set.member me told)
  if Set.member me limited
    then told === Set.fromList [hub, me]
    else told === Set.insert hub (others `Set.difference` Set.delete me limited)

prop_invitation_keeps_its_address :: Property
prop_invitation_keeps_its_address = withTests 1 $ property do
  let fixed = snd (open 0 "fixed" Nothing (Just "10.20.0.40") Map.empty)
  fmap (.address) (fst (redeem 1 (ByCode "fixed") fixed)) === Right (Just "10.20.0.40")
  fmap (.address) (fst (redeem 1 (ByCode "code") opened)) === Right Nothing

dump :: T.Text
dump =
  T.unlines
    [ "private\tpublic\t51820\toff"
    , "hubkey=\tpsk\t203.0.113.2:51820\t10.20.0.0/24\t1795663537\t1\t2\toff"
    , "laptopkey=\tpsk\t[2a0d::1]:40000\t10.20.0.10/32\t1795663000\t1\t2\toff"
    , "idlekey=\t(none)\t(none)\t10.20.0.11/32\t0\t0\t0\toff"
    ]

prop_dump :: Property
prop_dump = withTests 1 $ property do
  peers <- evalEither (parseDump dump)
  length peers === 3
  hubEndpoint "hubkey=" peers === Just Endpoint{host = "203.0.113.2", port = 51820}
  hubEndpoint "laptopkey=" peers === Just Endpoint{host = "2a0d::1", port = 40000}
  hubEndpoint "idlekey=" peers === Nothing
  parseDump "" === Left NoInterfaceLine
  assert (isLeft (parseDump "x\ny"))

prop_endpoint_roundtrip :: Property
prop_endpoint_roundtrip = withTests 1 $ property do
  let endpoints = [Endpoint{host = "1.2.3.4", port = 1}, Endpoint{host = "2a0d::1", port = 65535}]
  fmap (parseEndpoint . renderEndpoint) endpoints === fmap Just endpoints

prop_observe :: Property
prop_observe = withTests 1 $ property do
  let first = Endpoint{host = "1.1.1.1", port = 1}
      second = Endpoint{host = "2.2.2.2", port = 1}
      seen = observe 10 (Just first) Nothing
  seen === Just Sighting{endpoint = first, since = 10}
  observe 20 (Just first) seen === seen
  observe 30 Nothing seen === seen
  observe 40 (Just second) seen === Just Sighting{endpoint = second, since = 40}

opened :: Invitations
opened = snd (open 0 "code" (Just "1234") Nothing Map.empty)

prop_code_is_single_use :: Property
prop_code_is_single_use = withTests 1 $ property do
  let (first, rest) = redeem 1 (ByCode "code") opened
  fmap (.code) first === Right "code"
  fst (redeem 2 (ByCode "code") rest) === Left UnknownInvitation

prop_invitation_expires :: Property
prop_invitation_expires = withTests 1 $ property do
  fst (redeem (lifetime + 1) (ByCode "code") opened) === Left UnknownInvitation
  fst (redeem (lifetime + 1) (ByPin "1234") opened) === Left UnknownInvitation

prop_wrong_pins_close :: Property
prop_wrong_pins_close = property do
  wrong <- forAll (Gen.filter (/= "1234") (T.pack <$> Gen.list (Range.singleton 4) Gen.digit))
  let after = foldl' (\invitations _ -> snd (redeem 1 (ByPin wrong) invitations)) opened [1 .. pinAttempts]
  fst (redeem 1 (ByPin wrong) opened) === Left WrongPin
  fst (redeem 1 (ByPin "1234") after) === Left UnknownInvitation
  let almost = foldl' (\invitations _ -> snd (redeem 1 (ByPin wrong) invitations)) opened [2 .. pinAttempts]
  fmap (.code) (fst (redeem 1 (ByPin "1234") almost)) === Right "code"

prop_pin_must_be_free :: Property
prop_pin_must_be_free = withTests 1 $ property do
  assert (not (pinIsFree "1234" opened))
  assert (pinIsFree "4321" opened)
  assert (validPin "0007")
  assert (not (validPin "123"))
  assert (not (validPin "12a4"))

prop_plan_keeps_fixed :: Property
prop_plan_keeps_fixed = withTests 1 $ property do
  peers <- evalEither (parseDump dump)
  let wanted = [Wanted{publicKey = "laptopkey=", address = "10.20.0.10", presharedKey = "p"}]
      result = plan (Set.fromList ["hubkey="]) wanted peers
  result.remove === ["idlekey="]
  result.set === wanted

prop_authority :: Property
prop_authority = withTests 1 $ property do
  authorize ApprovedOnly Approved === Right ()
  authorize ApprovedOnly Waiting === Left Denied
  authorize AnyEnrolled Waiting === Right ()
  authorize AnyEnrolled Hub === Left Denied
  authorize ApprovedOnly Fixed === Left Denied
  authorize HubOnly Hub === Right ()
  authorize HubOnly Approved === Left Denied
  authorize HubOnly Local === Left Denied
  authorize LocalOnly Local === Right ()
  authorize LocalOnly Approved === Left Denied
  assert (all (\need -> authorize need Stranger == Left Denied) enumerate)

prop_labels :: Property
prop_labels = withTests 1 $ property do
  label "Sam's Work Laptop" === Just "sam-s-work-laptop"
  label "Phone 9a" === Just "phone-9a"
  label "  --  " === Nothing
  label "שלום" === Nothing
  fmap T.length (label (T.replicate 100 "a")) === Just 63

prop_labels_are_dns_safe :: Property
prop_labels_are_dns_safe = property do
  name <- forAll (Gen.text (Range.linear 0 80) Gen.unicode)
  for_ (label name) \result -> do
    assert (T.length result <= 63)
    assert (T.all (\c -> c == '-' || isAsciiLower c || isDigit c) result)
    assert (not ("-" `T.isPrefixOf` result) && not ("-" `T.isSuffixOf` result))

prop_direct_only_while_fresh :: Property
prop_direct_only_while_fresh = withTests 1 $ property do
  direct 1000 [("a", 990), ("b", 1000 - freshFor), ("c", 0)] === Set.fromList ["a"]
  pairOf "b" "a" === pairOf "a" "b"

prop_keys_match_the_reference :: Property
prop_keys_match_the_reference = withTests 1 $ property do
  let secret = ByteString.pack [0 .. 31]
      current = "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8="
  enrolled secret === Right Enrolled{edge = "yzunvloL+S0NHVbrLVwPiLpIekMkx3bIT1RdYXNmjf0="}
  rotated current secret === Right "HocbKfFFo9GCN2x6wxJdmwRXD5uqbLq06xfZ4NdTAbo="
  paired keyB keyA secret === Right "d26Wrp9IHnvyO96YbdjpMhCxPArBoxpprUhDkcVkZ3g="
  paired keyA keyB secret === paired keyB keyA secret

prop_identity_proof_matches_the_reference :: Property
prop_identity_proof_matches_the_reference = withTests 1 $ property do
  let alice = "dwdtCnMYpX08FsFyUbJmRd9ML4frwJkqsXf7pR25LCo="
      alicePublic = "hSDwCYkwp1R0i33ctD73Wg2/Og0mOBr066SpjqqbTmo="
      bob = "XasIfmJKikt54X+Lg4AO5m87sSkmGLb9HC+LJ/+I4Os="
      bobPublic = "3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08="
  identityProof alice bobPublic === Right "a7p2cLseeF2yG2B2aXXOC1RbPtHpmQJhS5xUYq1nyO4="
  identityProof bob alicePublic === identityProof alice bobPublic
  identityProof alice (encoded (ByteString.replicate 32 0)) === Left NotAKey
  identityProof "c2hvcnQ=" bobPublic === Left NotAKey
  identityProof alice "c2hvcnQ=" === Left NotAKey

prop_identity_proof_binds_both_peers :: Property
prop_identity_proof_binds_both_peers = property do
  one <- evalIO X25519.generateSecretKey
  other <- evalIO X25519.generateSecretKey
  third <- evalIO X25519.generateSecretKey
  let proof private peer = identityProof (encoded private) (encoded (X25519.toPublic peer))
  proof one other === proof other one
  fmap (fmap ByteString.length . Base64.decode . TE.encodeUtf8) (proof one other) === Right (Right 32)
  proof third other /== proof one other
  proof one third /== proof one other
  proof third one /== proof other one

encoded :: (ByteArrayAccess bytes) => bytes -> T.Text
encoded bytes = TE.decodeUtf8 (Base64.encode (convert bytes))

prop_keys_refuse_wrong_lengths :: Property
prop_keys_refuse_wrong_lengths = withTests 1 $ property do
  enrolled (ByteString.pack [0 .. 30]) === Left NotASecret
  rotated "c2hvcnQ=" (ByteString.pack [0 .. 31]) === Left NotAKey

prop_rotated_keys_are_keys :: Property
prop_rotated_keys_are_keys = property do
  secret <- forAll (Gen.bytes (Range.singleton 32))
  current <- forAll (Gen.bytes (Range.singleton 32))
  let next = rotated (TE.decodeUtf8 (Base64.encode current)) secret
  fmap (fmap ByteString.length . Base64.decode . TE.encodeUtf8) next === Right (Right 32)
  next /== Right (TE.decodeUtf8 (Base64.encode current))

rosterPolicy :: Policy
rosterPolicy =
  Policy
    { pool = Pool{first = Address 0x0A140014, last = Address 0x0A1400FA}
    , reservedKeys = Set.fromList [hubKey]
    , reservedAddresses = Set.fromList ["10.20.0.1"]
    , minVersion = 0
    , pinnedDigest = Nothing
    }
 where
  hubKey = "wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g="

aLock :: LockKey
aLock = LockKey{ed25519 = ByteString.replicate 32 1, mlDsa = ByteString.replicate 1952 2, name = "laptop", recovery = False}

admitted :: T.Text -> T.Text -> T.Text -> Admitted
admitted name key address = Admitted{name, publicKey = key, address, approvedBy = fingerprint aLock}

keyA, keyB :: T.Text
keyA = "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw="
keyB = "zqxvFa0Jy4DpAT9e2EM/dziPB6i/4XoMWB3x+6r3Rqc="

prop_roster_rules :: Property
prop_roster_rules = withTests 1 $ property do
  let good = Roster{version = 2, members = [admitted "laptop" keyA "10.20.0.20", admitted "phone" keyB "10.20.0.21"], lockKeys = [aLock], previous = mempty, network = mempty}
  accept rosterPolicy 1 good === Right good
  accept rosterPolicy 2 good === Left NotNewer
  accept rosterPolicy 1 good{lockKeys = []} === Left NoLockKeys
  accept rosterPolicy 1 good{lockKeys = [aLock{mlDsa = "short"}]} === Left MalformedLockKey
  accept rosterPolicy 1 good{members = [admitted "hub" "wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g=" "10.20.0.22"]} === Left (ReservedMember "hub")
  accept rosterPolicy 1 good{members = [admitted "edge" keyA "10.20.0.3"]} === Left (MalformedMember "edge")
  accept rosterPolicy 1 good{members = [admitted "x" (keyA <> "\nAllowedIPs = 0.0.0.0/0") "10.20.0.20"]} === Left (MalformedMember "x")
  accept rosterPolicy 1 good{members = [admitted "x" keyA "0.0.0.0/0,10.20.0.20"]} === Left (MalformedMember "x")
  accept rosterPolicy 1 good{members = [admitted "a" keyA "10.20.0.20", admitted "b" keyA "10.20.0.21"]} === Left (DuplicateMember keyA)
  accept rosterPolicy 1 good{members = [admitted "a" keyA "10.20.0.20", admitted "A" keyB "10.20.0.21"]} === Left (DuplicateMember "a")
  signerOf [aLock] (fingerprint aLock) === Just aLock
  signerOf [aLock] (ByteString.replicate 32 0) === Nothing

otherLock, recoveryLock :: LockKey
otherLock = aLock{ed25519 = ByteString.replicate 32 3, name = "phone"}
recoveryLock = aLock{ed25519 = ByteString.replicate 32 5, name = "recovery", recovery = True}

prop_lock_key_changes_need_two :: Property
prop_lock_key_changes_need_two = withTests 1 $ property do
  let same = Roster{version = 3, members = [], lockKeys = [aLock, otherLock], previous = mempty, network = mempty}
      grown = same{lockKeys = [aLock, otherLock, recoveryLock]}
      shrunk = same{lockKeys = [aLock]}
  countersigned [aLock, otherLock] [aLock] False same === Right ()
  countersigned [aLock, otherLock] [aLock] False grown === Left NeedsSecondSignature
  countersigned [aLock, otherLock] [aLock, aLock] False shrunk === Left NeedsSecondSignature
  countersigned [aLock, otherLock] [aLock, otherLock] False grown === Right ()
  countersigned [aLock, otherLock, recoveryLock] [recoveryLock] False shrunk === Right ()
  countersigned [aLock, otherLock] [recoveryLock] False same === Left NoSigner
  accept rosterPolicy 1 Roster{version = 2, members = [], lockKeys = [recoveryLock], previous = mempty, network = mempty} === Left NoLockKeys

prop_renaming_changes_one_name :: Property
prop_renaming_changes_one_name = property do
  wanted <- forAll (Gen.filter (\name -> label name `notElem` [Just "phone", Nothing]) (Gen.text (Range.linear 1 64) Gen.alphaNum))
  let held = Roster{version = 4, members = [admitted "laptop" keyA "10.20.0.20", admitted "phone" keyB "10.20.0.21"], lockKeys = [aLock, otherLock, recoveryLock{recovery = True, name = "laptop"}], previous = rosterDigest "the previous roster", network = mempty}
  next <- evalEither (renamed keyA (" " <> wanted <> " ") held)
  fmap (.name) next.members === [wanted, "phone"]
  fmap (.publicKey) next.members === fmap (.publicKey) held.members
  fmap (.address) next.members === fmap (.address) held.members
  fmap (.approvedBy) next.members === fmap (.approvedBy) held.members
  fmap (.name) next.lockKeys === [wanted, "phone", "laptop"]
  fmap fingerprint next.lockKeys === fmap fingerprint held.lockKeys
  (next.version, next.previous, next.network) === (held.version, held.previous, held.network)
  let candidate = Roster{version = 5, members = next.members, lockKeys = next.lockKeys, previous = next.previous, network = next.network}
  accept rosterPolicy 4 candidate === Right candidate
  countersigned held.lockKeys [aLock] False candidate === Right ()

prop_renaming_keeps_names_valid_and_unique :: Property
prop_renaming_keeps_names_valid_and_unique = withTests 1 $ property do
  let held = Roster{version = 4, members = [admitted "laptop" keyA "10.20.0.20", admitted "phone" keyB "10.20.0.21"], lockKeys = [aLock], previous = mempty, network = mempty}
  renamed keyA "Phone" held === Left (DuplicateMember "phone")
  renamed keyA "\x1f3dd" held === Left (MalformedMember "\x1f3dd")
  renamed keyA "   " held === Left (MalformedMember "")
  renamed keyA (T.replicate 65 "a") held === Left (MalformedMember (T.replicate 65 "a"))
  renamed "zqxvFa0Jy4DpAT9e2EM/dziPB6i/4XoMWB3x+6r3Rqd=" "spare" held === Left (NotAMember "zqxvFa0Jy4DpAT9e2EM/dziPB6i/4XoMWB3x+6r3Rqd=")
  fmap (fmap (.name) . (.members)) (renamed keyA "Laptop" held) === Right ["Laptop", "phone"]

genDigest :: Gen ByteString.ByteString
genDigest = Gen.bytes (Range.singleton 32)

prop_network_changes_need_two :: Property
prop_network_changes_need_two = property do
  digest <- forAll genDigest
  let held = Roster{version = 3, members = [], lockKeys = [aLock, otherLock], previous = mempty, network = mempty}
      moved = held{version = 4, network = digest}
      changes = networkChanges (Just held) moved
  assert changes
  assert (not (networkChanges (Just moved) moved{version = 5}))
  countersigned held.lockKeys [aLock] changes moved === Left NeedsSecondSignature
  countersigned held.lockKeys [aLock, aLock] changes moved === Left NeedsSecondSignature
  countersigned held.lockKeys [aLock, recoveryLock] changes moved === Left NeedsSecondSignature
  countersigned held.lockKeys [aLock, otherLock] changes moved === Right ()
  countersigned (recoveryLock : held.lockKeys) [recoveryLock] changes moved === Right ()
  countersigned held.lockKeys [] changes moved === Left NoSigner
  countersigned held.lockKeys [aLock] False held{version = 4} === Right ()

prop_network_versions_chain :: Property
prop_network_versions_chain = property do
  digests <- forAll (Gen.list (Range.linear 1 6) genDigest)
  genesis <- forAll genDigest
  let step (current, outcome) (before, digest) =
        let candidate = maybe Roster{version = 1, members = [], lockKeys = [aLock], previous = mempty, network = mempty} (\held -> held{version = held.version + 1}) current
            next = candidate{network = digest}
         in (Just next, outcome >> linked current [aLock] (Just Carried{digest, previous = before}) next)
      walked = foldl' step (Nothing, Right ()) (zip (genesis : digests) digests)
  snd walked === Right ()
  roster <- evalMaybe (fst walked)
  let held = Just roster
      before = roster.network
  stranger <- forAll (Gen.filter (/= before) genDigest)
  next <- forAll (Gen.filter (/= before) genDigest)
  let candidate = roster{version = roster.version + 1, network = next}
  linked held [aLock] (Just Carried{digest = next, previous = before}) candidate === Right ()
  linked held [aLock] (Just Carried{digest = next, previous = stranger}) candidate === Left NetworkUnlinked
  linked held [recoveryLock] (Just Carried{digest = next, previous = stranger}) candidate === Right ()
  linked held [aLock] (Just Carried{digest = next, previous = mempty}) candidate === Left NetworkUnlinked
  linked held [aLock] (Just Carried{digest = stranger, previous = before}) candidate === Left NetworkMissing
  linked held [aLock] Nothing candidate === Left NetworkMissing
  linked held [recoveryLock] Nothing candidate{network = mempty} === Left NetworkUnlinked
  linked held [aLock] Nothing candidate{network = before} === Right ()

prop_sealing_matches_the_reference :: Property
prop_sealing_matches_the_reference = withTests 1 $ property do
  let shared = ByteString.pack [0 .. 31]
      plain = TE.encodeUtf8 "island sealed enrolment test, longer than one block of thirty-two bytes"
  reference <- evalEither (Base64.decode "oKGio6SlpqeoqaqrhhOJpex7T+6sGTJST0njpGQEOSl5SBjLQLah+EuYyHFtGO1fqK4GelKttpyWRUduYotUEfNm+75sk4XKRQJjsiKVlq9rCYNE6dncw54RhWjqH8m16uUh")
  empty <- evalEither (Base64.decode "oKGio6SlpqeoqaqrSuEhEOy615u5CZ3KPA0vKQ==")
  unseal shared "island/v1 enrol request" reference === Just plain
  unseal shared "island/v1 enrol request" empty === Just mempty
  unseal shared "island/v1 enrol reply" reference === Nothing
  unseal shared "island/v1 enrol request" (ByteString.map (+ 1) reference) === Nothing
  unseal shared "island/v1 enrol request" (ByteString.take 27 reference) === Nothing

prop_sealing_roundtrips :: Property
prop_sealing_roundtrips = property do
  shared <- forAll (Gen.bytes (Range.singleton 32))
  plain <- forAll (Gen.bytes (Range.linear 0 300))
  sealed <- evalIO (seal shared "label" plain)
  again <- evalIO (seal shared "label" plain)
  unseal shared "label" sealed === Just plain
  sealed /== again

prop_call_tag_matches_the_reference :: Property
prop_call_tag_matches_the_reference = withTests 1 $ property do
  fmap (TE.decodeUtf8 . Base16.encode) (callTag "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8=" "/island.v1.Island/Members" 1795700000)
    === Right "ff2549aae834b1959966cb3c6ac513bd9f1fc0eb563c4c549d24e6c733280805"

prop_wrong_pins_spare_code_only_invitations :: Property
prop_wrong_pins_spare_code_only_invitations = withTests 1 $ property do
  let quiet = snd (open 0 "qr" Nothing Nothing Map.empty)
      both = snd (open 0 "pinned" (Just "1234") Nothing quiet)
      wrong = "0000"
      after = foldl' (\invitations _ -> snd (redeem 1 (ByPin wrong) invitations)) both [1 .. pinAttempts]
  fst (redeem 1 (ByPin wrong) quiet) === Left UnknownInvitation
  fmap (.code) (fst (redeem 1 (ByCode "qr") after)) === Right "qr"
  fst (redeem 1 (ByPin "1234") after) === Left UnknownInvitation

prop_rosters_chain :: Property
prop_rosters_chain = withTests 1 $ property do
  let before = rosterDigest "the previous roster"
      next = Roster{version = 3, members = [], lockKeys = [aLock], previous = before, network = mempty}
  chained Nothing [aLock] next === Right ()
  chained (Just before) [aLock] next === Right ()
  chained (Just (rosterDigest "another")) [aLock] next === Left Unchained
  chained (Just (rosterDigest "another")) [recoveryLock] next === Right ()

prop_rosters_keep_their_floor :: Property
prop_rosters_keep_their_floor = withTests 1 $ property do
  let floored = rosterPolicy{minVersion = 5}
  accept floored 0 Roster{version = 4, members = [], lockKeys = [aLock], previous = mempty, network = mempty} === Left NotNewer
  fmap (.version) (accept rosterPolicy 0 Roster{version = 6, members = [], lockKeys = [aLock, recoveryLock{ed25519 = ByteString.replicate 32 9}], previous = mempty, network = mempty}) === Right 6

prop_a_new_recovery_key_replaces_the_old :: Property
prop_a_new_recovery_key_replaces_the_old = withTests 1 $ property do
  let fresh = recoveryLock{ed25519 = ByteString.replicate 32 9}
  withTrusted fresh [aLock, recoveryLock] === [aLock, fresh]
  withTrusted otherLock [aLock, recoveryLock] === [aLock, recoveryLock, otherLock]

prop_members_are_canonical :: Property
prop_members_are_canonical = withTests 1 $ property do
  let member address publicKey = Admitted{name = "laptop", publicKey, address, approvedBy = mempty}
      key = "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw="
  assert (isRight (admissible rosterPolicy (member "10.20.0.21" key)))
  admissible rosterPolicy (member "10.20.0.021" key) === Left (MalformedMember "laptop")
  assert (not (wireGuardKey "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlx="))

prop_offer_proof_matches_the_reference :: Property
prop_offer_proof_matches_the_reference = withTests 1 $ property do
  fmap (TE.decodeUtf8 . Base16.encode) (offerProof "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8=" "from" "to" "kem" 1795700000)
    === Just "e2b693216970bb378344ba9c8fe9ad43574a4a2685a78e2b07d74f9637a43b64"
  fmap (TE.decodeUtf8 . Base16.encode) (answerProof "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8=" (answerBytes "from" "to" "kem" "ct"))
    === Just "57e3f5a17aa33ad966650e0a1fe07350dd7e83e90f9da5b699cd43f435be0132"

prop_rosters_step_by_one :: Property
prop_rosters_step_by_one = withTests 1 $ property do
  let at version = Roster{version, members = [], lockKeys = [aLock], previous = mempty, network = mempty}
  fmap (.version) (accept rosterPolicy 4 (at 5)) === Right 5
  accept rosterPolicy 4 (at 6) === Left NotNewer
  accept rosterPolicy 4 (at maxBound) === Left NotNewer
  fmap (.version) (accept rosterPolicy 0 (at 3)) === Right 3

prop_names_are_short_printable_ascii :: Property
prop_names_are_short_printable_ascii = withTests 1 $ property do
  let named name = Admitted{name, publicKey = "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw=", address = "10.20.0.21", approvedBy = mempty}
  assert (isRight (admissible rosterPolicy (named "Phone 9a")))
  admissible rosterPolicy (named "\x1f3dd") === Left (MalformedMember "\x1f3dd")
  admissible rosterPolicy (named (T.replicate 65 "a")) === Left (MalformedMember (T.replicate 65 "a"))

prop_phrases_round_trip :: Property
prop_phrases_round_trip = property do
  entropy <- forAll (Gen.bytes (Range.singleton 32))
  phrase <- evalEither (phraseOf entropy)
  length phrase === 24
  entropyOf (T.unwords phrase) === Right entropy
  entropyOf (T.toUpper (T.intercalate "  " phrase)) === Right entropy

prop_phrases_refuse_a_wrong_checksum :: Property
prop_phrases_refuse_a_wrong_checksum = property do
  entropy <- forAll (Gen.bytes (Range.singleton 32))
  flipped <- forAll (Gen.int (Range.linear 1 255))
  phrase <- evalEither (phraseOf entropy)
  let indices = Map.fromList (zip wordlist [0 :: Int .. 2047])
      swapped = [Map.findWithDefault "" (Map.findWithDefault 0 word indices `xor` flipped) (Map.fromList (zip [0 .. 2047] wordlist)) | word <- drop 23 phrase]
  entropyOf (T.unwords (take 23 phrase <> swapped)) === Left BadChecksum

prop_phrases_refuse_strangers :: Property
prop_phrases_refuse_strangers = withTests 1 $ property do
  entropyOf (T.unwords (replicate 23 "abandon")) === Left (WrongLength 23)
  entropyOf (T.unwords (replicate 23 "abandon" <> ["wireguard"])) === Left (UnknownWord "wireguard")
  phraseOf (ByteString.replicate 16 0) === Left (WrongLength 16)

prop_phrases_match_the_reference :: Property
prop_phrases_match_the_reference = withTests 1 $ property do
  hex wordlistDigest === "2f5eed53a4727b4bf8880d8f3f199efc90e58503646d9ff8eff3a2ed3b24dbda"
  for_ phraseVectors \(entropy, phrase, seeds) -> do
    fmap T.unwords (phraseOf (unhex entropy)) === Right phrase
    fmap hex (entropyOf phrase) === Right entropy
    fmap (hex . recoverySeeds) (entropyOf phrase) === Right seeds
 where
  hex = TE.decodeUtf8 . Base16.encode
  unhex = fold . Base16.decode . TE.encodeUtf8

phraseVectors :: [(T.Text, T.Text, T.Text)]
phraseVectors =
  [
    ( "0000000000000000000000000000000000000000000000000000000000000000"
    , "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon art"
    , "86c5cf7da1cd5f41fd1230af03d865dfa02e1848d6bd78b54fa48e9b7bc446c58349275750420a12219f24abd9562374e408d4fac85c69bda1ab2a9da62ba356"
    )
  ,
    ( "7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f"
    , "legal winner thank year wave sausage worth useful legal winner thank year wave sausage worth useful legal winner thank year wave sausage worth title"
    , "f3a3def58464d6ea30b6f9a7de99ac0eba0d8e9cdf62dd8af6ddc2a8ec327280b80d1cbb0d3acdff3dd5768a30f067853a63531f99d5cb2daf4e99719d5dbad1"
    )
  ,
    ( "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
    , "zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo vote"
    , "32dd2d68a96f29cff3933e6495ff9b816237705721e6e7ab804a88d0a6ed348c4a183f8647ea34e28c09cd7ea2547c2c026017cb1bb870ba38e4ba353da4246b"
    )
  ,
    ( "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"
    , "abandon amount liar amount expire adjust cage candy arch gather drum bullet absurd math era live bid rhythm alien crouch range attend journey unaware"
    , "4d6ac43d2a84ba669ef977b1dacf47bd630a89b4529f8352f40c6ac76af0533a8234ae32b03d34802eadde7e81445836efade98ffd58302db0ce50bfdc72297e"
    )
  ]
