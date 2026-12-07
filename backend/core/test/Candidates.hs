module Main (main) where

import Data.ByteString qualified as ByteString
import Data.Foldable (for_)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Hedgehog.Range qualified as Range
import Island.Core.Candidate (Ladder (..), Trial (..))
import Island.Core.Candidate qualified as Candidate
import Island.Core.Dump (Endpoint (..))
import Island.Core.Mesh (freshFor)
import Island.Core.WireGuard (Allowed (..), IpAddress (..), renderIp)

main :: IO ()
main = defaultMain [checkParallel $$discover]

island :: Allowed
island = Allowed{address = V4 (ByteString.pack [10, 20, 0, 0]), prefix = 24}

genIp :: Gen IpAddress
genIp = Gen.choice [V4 <$> Gen.bytes (Range.singleton 4), V6 <$> Gen.bytes (Range.singleton 16), V6 . ByteString.pack . (<> replicate 12 0) <$> Gen.list (Range.singleton 4) (Gen.word8 Range.constantBounded)]

genEndpoint :: Gen Endpoint
genEndpoint = Endpoint . renderIp <$> genIp <*> Gen.word16 (Range.linear 1 65535)

prop_candidate_addresses_round_trip :: Property
prop_candidate_addresses_round_trip = property do
  address <- forAll genIp
  Candidate.parseIp (renderIp address) === Just address

prop_candidate_addresses_refuse_others :: Property
prop_candidate_addresses_refuse_others = withTests 1 $ property do
  for_ ["", "::1::", "1:2:3:4:5:6:7:8:9", "12345::", "fe80::1%eth0", "10.0.0", "1::2::3", "::ffff:10.0.0.1", "host.local"] \text ->
    Candidate.parseIp text === Nothing
  Candidate.parseIp "::" === Just (V6 (ByteString.replicate 16 0))

prop_only_local_candidates_are_accepted :: Property
prop_only_local_candidates_are_accepted = withTests 1 $ property do
  let offered host = Endpoint{host, port = 51820}
      kept = fmap (.host) (Candidate.accepted island (fmap offered ["192.168.1.23", "10.1.2.3", "172.16.0.9", "172.32.0.9", "169.254.7.7", "fd12:3456::1", "2001:db8::7", "fe80::1", "203.0.113.4", "127.0.0.1", "10.20.0.21", "100.64.0.1", "224.0.0.1", "ff02::1", "::1", "2001:DB8::8", "2001:db8:0:0::9"]))
  kept === ["192.168.1.23", "10.1.2.3", "172.16.0.9", "169.254.7.7", "fd12:3456::1", "2001:db8::7"]
  Candidate.accepted island [Endpoint{host = "192.168.1.23", port = 0}] === []

prop_candidates_are_bounded_and_unique :: Property
prop_candidates_are_bounded_and_unique = property do
  offered <- forAll (Gen.list (Range.linear 0 40) genEndpoint)
  let kept = Candidate.accepted island offered
  assert (length kept <= Candidate.most)
  Set.size (Set.fromList kept) === length kept
  for_ kept \endpoint -> do
    address <- evalMaybe (Candidate.parseIp endpoint.host)
    assert (Candidate.local address)
    assert (not (Candidate.within island address))
    assert (endpoint `elem` offered)

prop_a_machine_offers_its_lan_and_never_the_island :: Property
prop_a_machine_offers_its_lan_and_never_the_island = withTests 1 $ property do
  let ip = fromMaybe (V4 mempty) . Candidate.parseIp
  Candidate.candidatesOf island 40123 (fmap ip ["127.0.0.1", "10.20.0.2", "192.168.1.20", "fe80::2", "fd00::20", "203.0.113.9"])
    === [Endpoint{host = "192.168.1.20", port = 40123}, Endpoint{host = "fd00::20", port = 40123}]

prop_the_ladder_tries_the_shared_lan_first :: Property
prop_the_ladder_tries_the_shared_lan_first = withTests 1 $ property do
  let ip = fromMaybe (V4 mempty) . Candidate.parseIp
      at host = Endpoint{host, port = 51820}
      public = at "192.168.1.1"
      offered = [at "10.9.9.9", at "192.168.1.23", at "fd00::23", at "192.168.1.1"]
  Candidate.ladderOf [ip "192.168.1.40", ip "fd00::40"] (Just public) offered
    === Just Ladder{tries = [at "192.168.1.23", at "fd00::23", at "192.168.1.1", at "10.9.9.9"], rest = public}
  Candidate.ladderOf [ip "172.20.0.5"] (Just public) offered
    === Just Ladder{tries = [at "192.168.1.1", at "10.9.9.9", at "192.168.1.23", at "fd00::23"], rest = public}
  Candidate.ladderOf [ip "10.0.2.15", ip "192.168.1.40"] (Just public) (at "10.0.2.15" : offered)
    === Just Ladder{tries = [at "192.168.1.23", at "192.168.1.1", at "10.9.9.9", at "fd00::23"], rest = public}
  Candidate.ladderOf [] Nothing [] === Nothing
  Candidate.ladderOf [] Nothing [at "10.9.9.9"] === Just Ladder{tries = [at "10.9.9.9"], rest = at "10.9.9.9"}

prop_a_trial_tries_each_rung_then_rests :: Property
prop_a_trial_tries_each_rung_then_rests = property do
  first <- forAll genEndpoint
  more <- forAll (Gen.list (Range.linear 0 4) genEndpoint)
  rest <- forAll genEndpoint
  start <- forAll (Gen.integral (Range.linear @Integer 1000 100000))
  let tries = first : more
      ladder = Ladder{tries, rest}
      walk = scanl (\trial now -> Candidate.step now 0 (Just ladder) trial) (Candidate.step start 0 (Just ladder) Nothing) [start + 1 .. start + 400]
      shown = [Candidate.chosen trial | Just trial <- walk]
      expected = concatMap (replicate (fromInteger Candidate.tryFor)) tries <> replicate (fromInteger Candidate.restFor) rest <> replicate (fromInteger Candidate.tryFor) first
  take (length expected) shown === expected

prop_a_fresh_handshake_holds_the_endpoint :: Property
prop_a_fresh_handshake_holds_the_endpoint = property do
  first <- forAll genEndpoint
  more <- forAll (Gen.list (Range.linear 1 4) genEndpoint)
  now <- forAll (Gen.integral (Range.linear @Integer 1000 100000))
  later <- forAll (Gen.integral (Range.linear @Integer 0 (freshFor - 1)))
  let ladder = Ladder{tries = first : more, rest = first}
      trial = Trial{ladder, index = 1, since = now}
      other = Ladder{tries = more <> [first], rest = first}
      answered = now + 500 - later
  Candidate.step (now + 500) answered (Just ladder) (Just trial) === Just trial
  Candidate.step (now + 500) answered (Just other) (Just trial) === Just trial
  Candidate.step (now + 500) answered (Just ladder) Nothing === Nothing
  Candidate.step (now + 500) 0 (Just other) (Just trial) === Just (if other == ladder then trial{index = 2, since = now + 500} else Trial{ladder = other, index = 0, since = now + 500})
  Candidate.step now 0 Nothing (Just trial) === Nothing

prop_an_endpoint_the_hub_only_saw_on_its_own_network_is_no_rung :: Property
prop_an_endpoint_the_hub_only_saw_on_its_own_network_is_no_rung = withTests 1 $ property do
  let ip = fromMaybe (V4 mempty) . Candidate.parseIp
      at host = Endpoint{host, port = 51842}
      router = at "192.168.1.1"
      own = [at "192.168.1.47"]
  Candidate.observed own router === Nothing
  Candidate.observed own (at "192.168.1.47") === Just (at "192.168.1.47")
  Candidate.observed own Endpoint{host = "192.168.1.47", port = 40000} === Nothing
  Candidate.observed [] (at "fd00::7") === Nothing
  Candidate.observed [] (at "203.0.113.9") === Just (at "203.0.113.9")
  Candidate.observed [] (at "2001:db8::9") === Just (at "2001:db8::9")
  Candidate.ladderOf [ip "192.168.1.40"] (Just router) own === Just Ladder{tries = own, rest = at "192.168.1.47"}
  Candidate.ladderOf [ip "192.168.1.40"] (Just router) [] === Nothing

prop_an_observed_endpoint_is_kept_only_when_public_or_reported :: Property
prop_an_observed_endpoint_is_kept_only_when_public_or_reported = property do
  endpoint <- forAll genEndpoint
  reported <- forAll (Gen.list (Range.linear 0 4) genEndpoint)
  let address = fromMaybe (V4 mempty) (Candidate.parseIp endpoint.host)
  Candidate.observed reported endpoint === if Candidate.private address && endpoint `notElem` reported then Nothing else Just endpoint

prop_a_peer_whose_candidates_change_is_named :: Property
prop_a_peer_whose_candidates_change_is_named = withTests 1 $ property do
  let at host = Endpoint{host, port = 51841}
      before = Map.fromList [("laptop", [at "192.168.1.23"]), ("phone", [at "192.168.1.21", at "fd00::21"]), ("server", [at "192.168.1.20"])]
      after = Map.fromList [("laptop", [at "10.120.7.9"]), ("phone", [at "fd00::21", at "192.168.1.21"]), ("tablet", [at "192.168.1.24"])]
  Candidate.shifted before after === ["laptop"]
  Candidate.shifted Map.empty after === []

prop_a_first_or_lapsed_report_is_no_move :: Property
prop_a_first_or_lapsed_report_is_no_move = withTests 1 $ property do
  let at host = Endpoint{host, port = 51841}
      reported = Map.fromList [("laptop", [at "192.168.1.23"])]
      unreported = Map.fromList [("laptop", [])]
      moved = Map.fromList [("laptop", [at "10.120.7.9"])]
  Candidate.shifted unreported reported === []
  Candidate.shifted reported unreported === []
  Candidate.remembered (not . null) reported unreported === reported
  Candidate.shifted (Candidate.remembered (not . null) reported unreported) moved === ["laptop"]
  Candidate.remembered (not . null) reported Map.empty === Map.empty

prop_a_peer_that_starts_again_is_named :: Property
prop_a_peer_that_starts_again_is_named = withTests 1 $ property do
  let before = Map.fromList [("laptop", "one"), ("phone", "two"), ("server", ""), ("mac", "three"), ("pad", "four")]
      after = Map.fromList [("laptop", "one"), ("phone", "five"), ("server", "six"), ("mac", ""), ("tablet", "seven")]
  Candidate.restarted before after === ["phone"]
  Candidate.introduced before after === ["server"]
  Candidate.restarted Map.empty after === []
  Candidate.introduced Map.empty after === []
  Candidate.restarted (Candidate.remembered (not . ByteString.null) before (Map.fromList [("phone", "")])) (Map.fromList [("phone", "five")]) === ["phone"]

prop_a_failed_pairing_waits_longer_each_time :: Property
prop_a_failed_pairing_waits_longer_each_time = withTests 1 $ property do
  fmap Candidate.retryAfter [1 .. 7] === [5, 10, 20, 40, 60, 60, 60]

prop_a_peer_the_hub_sees_at_another_address_is_named :: Property
prop_a_peer_the_hub_sees_at_another_address_is_named = withTests 1 $ property do
  let before = Map.fromList [("laptop", Endpoint "198.51.100.9" 51843), ("phone", Endpoint "203.0.113.4" 40000), ("server", Endpoint "192.168.1.20" 51820), ("mac", Endpoint "192.168.1.1" 51842), ("pad", Endpoint "203.0.113.5" 51844)]
      after = Map.fromList [("laptop", Endpoint "198.51.100.9" 40001), ("phone", Endpoint "198.51.100.77" 40000), ("tablet", Endpoint "203.0.113.8" 51824), ("server", Endpoint "192.168.1.21" 51820), ("mac", Endpoint "192.168.1.47" 51842), ("pad", Endpoint "192.168.1.48" 51844)]
  Candidate.roamed before after === ["phone"]
  Candidate.roamed Map.empty after === []
