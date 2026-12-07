module Main (main) where

import Data.Map.Strict qualified as Map
import Data.Time (UTCTime (..), addUTCTime, fromGregorian)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Hedgehog.Range qualified as Range
import Island.Core.Drain
import Island.Core.Keys (seal, unseal)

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
