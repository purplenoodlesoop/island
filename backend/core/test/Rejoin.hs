module Main (main) where

import Data.ByteString.Base64 qualified as Base64
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Hedgehog.Range qualified as Range
import Island.Core.Rejoin

genKey :: Gen T.Text
genKey = TE.decodeUtf8 . Base64.encode <$> Gen.bytes (Range.singleton 32)

signed :: T.Text -> T.Text -> Integer -> PropertyT IO Rejoin
signed base publicKey issued = do
  proof <- evalEither (rejoinProof base publicKey issued)
  pure Rejoin{publicKey, issued, proof}

genNow :: Gen Integer
genNow = Gen.integral (Range.linear 1_700_000_000 2_000_000_000)

prop_a_rejoin_proof_checks_under_the_members_base_key_and_no_other :: Property
prop_a_rejoin_proof_checks_under_the_members_base_key_and_no_other = property do
  base <- forAll genKey
  other <- forAll (Gen.filter (/= base) genKey)
  member <- forAll genKey
  now <- forAll genNow
  rejoin <- signed base member now
  checkRejoin base 0 now rejoin === Right ()
  checkRejoin other 0 now rejoin === Left BadProof
  checkRejoin base 0 now rejoin{publicKey = other} === Left BadProof

prop_a_rejoin_issued_more_than_60_s_off_the_edges_clock_is_refused :: Property
prop_a_rejoin_issued_more_than_60_s_off_the_edges_clock_is_refused = property do
  base <- forAll genKey
  member <- forAll genKey
  now <- forAll genNow
  offset <- forAll (Gen.integral (Range.linearFrom 0 (-600) 600))
  rejoin <- signed base member (now + offset)
  checkRejoin base 0 now rejoin === if abs offset > 60 then Left Stale else Right ()

prop_a_rejoin_not_later_than_the_last_one_taken_is_refused :: Property
prop_a_rejoin_not_later_than_the_last_one_taken_is_refused = property do
  base <- forAll genKey
  member <- forAll genKey
  now <- forAll genNow
  lastTaken <- forAll (Gen.integral (Range.linearFrom now (now - 60) (now + 60)))
  rejoin <- signed base member now
  checkRejoin base lastTaken now rejoin === if now > lastTaken then Right () else Left Replayed

prop_rejoins_in_one_second_are_issued_on_seconds_the_edge_takes_each :: Property
prop_rejoins_in_one_second_are_issued_on_seconds_the_edge_takes_each = property do
  base <- forAll genKey
  member <- forAll genKey
  now <- forAll genNow
  count <- forAll (Gen.int (Range.linear 2 5))
  let issued = take count (iterate (rejoinIssued now) (rejoinIssued now 0))
  rejoins <- traverse (signed base member) issued
  let taken = scanl (\lastTaken rejoin -> either (const lastTaken) (const rejoin.issued) (checkRejoin base lastTaken now rejoin)) 0 rejoins
  [checkRejoin base lastTaken now rejoin | (lastTaken, rejoin) <- zip taken rejoins] === replicate count (Right ())

main :: IO ()
main = defaultMain [checkParallel $$discover]
