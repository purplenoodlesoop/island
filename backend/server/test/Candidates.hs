module Candidates
  ( candidateTests
  ) where

import Data.ByteString qualified as ByteString
import Data.ProtoLens (decodeMessage, defMessage, encodeMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Island.Core.Candidate (islandWith)
import Island.Core.Dump (Endpoint (..))
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Island.Core.Roster (Admitted (..))
import Island.Server.Config (Service (..))
import Island.Server.Lock (lockKeyPair)
import Island.Server.Neighbours (neighboursOf)
import Island.Server.Sightings (Drained (..), Sighting (..), View (..), reachable, shownTo, sightingsOf, signView, verifyDirectory)
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire

candidateTests :: Group
candidateTests = $$discover

genLocal :: Gen Endpoint
genLocal = do
  host <-
    Gen.choice
      [ (\c d -> T.intercalate "." (fmap (T.pack . show) [192, 168, c, d :: Int])) <$> Gen.int (Range.linear 0 255) <*> Gen.int (Range.linear 1 254)
      , (\b -> "fd00:" <> T.pack (show b) <> "::1") <$> Gen.int (Range.linear 1 9999)
      ]
  Endpoint host <$> Gen.word16 (Range.linear 1 65535)

genSighting :: Gen Sighting
genSighting =
  Sighting
    <$> (TE.decodeUtf8 <$> Gen.utf8 (Range.singleton 8) Gen.alphaNum)
    <*> (Endpoint "198.51.100.7" <$> Gen.word16 (Range.linear 1 65535))
    <*> (Gen.list (Range.linear 0 8) genLocal >>= \offered -> pure (dedupe offered))
    <*> Gen.bytes (Range.linear 0 16)
 where
  dedupe = foldr (\endpoint kept -> endpoint : filter (/= endpoint) kept) []

genView :: Integer -> Gen View
genView now = View now <$> Gen.list (Range.linear 0 6) genSighting <*> Gen.word64 (Range.linear 0 99) <*> Gen.bytes (Range.singleton 32) <*> pure (Just ("203.0.113.4", 51820)) <*> Gen.list (Range.linear 0 6) ((,) <$> (TE.decodeUtf8 <$> Gen.utf8 (Range.singleton 8) Gen.alphaNum) <*> Gen.integral (Range.linear 0 now)) <*> Gen.list (Range.linear 0 4) genLocal <*> Gen.list (Range.linear 0 4) genService <*> Gen.element ["", "home"] <*> Gen.maybe genDrained

genDrained :: Gen Drained
genDrained = Drained "https://logs.island.example" <$> Gen.bytes (Range.singleton 32) <*> Gen.bytes (Range.singleton 1184)

genService :: Gen Service
genService = Service "10.20.0.2" <$> word <*> (("https://" <>) . (<> ".island.example") <$> word) <*> pure Nothing
 where
  word = TE.decodeUtf8 <$> Gen.utf8 (Range.linear 1 12) Gen.alphaNum

prop_signed_candidates_reach_members_unchanged :: Property
prop_signed_candidates_reach_members_unchanged = withTests 20 $ property do
  (public, private) <- evalMaybe =<< evalIO lockKeyPair
  view <- forAll (genView 1_800_000_000)
  signed <- evalMaybe =<< evalIO (signView private view)
  directory <- evalMaybe =<< evalIO (verifyDirectory public 1_800_000_000 signed)
  sightingsOf (islandWith "10.20.0.1" 24) directory === view.seen
  [(entry ^. #publicKey, fromIntegral (entry ^. #handshakeUnix)) | entry <- directory ^. #heard] === view.heard
  [Endpoint (entry ^. #host) (fromIntegral (entry ^. #port)) | entry <- directory ^. #hubCandidates] === view.near
  [(entry ^. #address, entry ^. #name, entry ^. #url) | entry <- directory ^. #services] === [(service.address, service.name, service.url) | service <- view.services]
  directory ^. #hubName === view.hubName
  fmap (\drain -> Drained (drain ^. #url) (drain ^. #x25519PublicKey) (drain ^. #kemPublicKey)) (directory ^. #maybe'logDrain) === view.drain

prop_altered_candidates_are_refused :: Property
prop_altered_candidates_are_refused = withTests 20 $ property do
  (public, private) <- evalMaybe =<< evalIO lockKeyPair
  view <- forAll (genView 1_800_000_000)
  extra <- forAll genLocal
  signed <- evalMaybe =<< evalIO (signView private view)
  decoded <- evalEither (decodeMessage (signed ^. #directory) :: Either String Wire.Directory)
  let moved = [candidateOf extra]
      altered = decoded & #seen .~ (case decoded ^. #seen of first : rest -> (first & #candidates .~ moved) : rest; [] -> [(defMessage :: Wire.Seen) & #publicKey .~ "stranger" & #candidates .~ moved])
      forged = signed & #directory .~ encodeMessage altered
  if encodeMessage altered == signed ^. #directory
    then success
    else (=== Nothing) =<< evalIO (verifyDirectory public 1_800_000_000 forged)
 where
  candidateOf endpoint = (defMessage :: Wire.Candidate) & #host .~ endpoint.host & #port .~ fromIntegral endpoint.port

prop_a_member_reads_only_local_candidates :: Property
prop_a_member_reads_only_local_candidates = withTests 1 $ property do
  (public, private) <- evalMaybe =<< evalIO lockKeyPair
  let offered = [Endpoint "192.168.1.23" 51820, Endpoint "203.0.113.9" 51820, Endpoint "10.20.0.40" 51820, Endpoint "fe80::1" 51820]
      view = View 1_800_000_000 [Sighting "member" (Endpoint "198.51.100.7" 40000) offered "started"] 3 (ByteString.replicate 32 1) Nothing [("member", 1_799_999_990)] [Endpoint "192.168.1.2" 51820] [] ""
  signed <- evalMaybe =<< evalIO (signView private view)
  directory <- evalMaybe =<< evalIO (verifyDirectory public 1_800_000_000 signed)
  fmap (.candidates) (sightingsOf (islandWith "10.20.0.1" 24) directory) === [[Endpoint "192.168.1.23" 51820]]
  fmap (.start) (sightingsOf (islandWith "10.20.0.1" 24) directory) === ["started"]
  (=== Nothing) =<< evalIO (verifyDirectory public (1_800_000_000 + 400) signed)

prop_a_limited_member_is_told_only_of_the_services_it_may_reach :: Property
prop_a_limited_member_is_told_only_of_the_services_it_may_reach = withTests 1 $ property do
  let services =
        [ Service "10.20.0.1" "notes" "https://notes.island.example" Nothing
        , Service "10.20.0.2" "wiki" "https://wiki.island.example" (Just ["guest"])
        ]
      limited = Map.fromList [("guest", "10.20.0.18"), ("other", "10.20.0.19")]
      named caller = fmap (.name) (reachable services limited (Just caller))
  named "10.20.0.11" === ["notes", "wiki"]
  named "10.20.0.18" === ["wiki"]
  named "10.20.0.19" === []

prop_the_hub_shows_a_limited_member_only_itself_and_no_one_a_limited_member :: Property
prop_the_hub_shows_a_limited_member_only_itself_and_no_one_a_limited_member = withTests 1 $ property do
  let member name key address = Admitted{name, publicKey = key, address, approvedBy = mempty}
      members = [member "laptop" "laptop-key" "10.20.0.11", member "phone" "phone-key" "10.20.0.12", member "guest" "guest-key" "10.20.0.18"]
      sighting key = Sighting{publicKey = key, endpoint = Endpoint "198.51.100.7" 51820, candidates = [], start = mempty}
      seen = fmap sighting ["laptop-key", "phone-key", "guest-key", "machine-key"]
      limited = Map.fromList [("guest", "10.20.0.18")]
      shown reporter = fmap (.publicKey) (shownTo "hub-key" limited members reporter seen)
  shown "laptop-key" === ["laptop-key", "phone-key", "machine-key"]
  shown "machine-key" === ["laptop-key", "phone-key", "machine-key"]
  shown "guest-key" === ["guest-key"]
  shown "hub-key" === ["laptop-key", "phone-key", "guest-key", "machine-key"]

prop_a_machine_never_takes_a_limited_member_as_a_neighbour :: Property
prop_a_machine_never_takes_a_limited_member_as_a_neighbour = property do
  let key = Gen.text (Range.singleton 8) Gen.alphaNum
  keys <- forAll (Gen.set (Range.linear 1 10) key)
  limitedKeys <- forAll (Gen.subset keys)
  let members = [Admitted{name = key', publicKey = key', address = "10.20.0." <> T.pack (show index), approvedBy = mempty} | (index, key') <- zip [10 :: Int ..] (Set.toList keys)]
      limited = Set.fromList [member.address | member <- members, Set.member member.publicKey limitedKeys]
      wanted = neighboursOf [] limited members Map.empty
  Map.keysSet wanted === keys `Set.difference` limitedKeys
  Map.keysSet (neighboursOf [] Set.empty members Map.empty) === keys
