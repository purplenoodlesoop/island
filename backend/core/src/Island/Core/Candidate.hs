module Island.Core.Candidate
  ( Ladder (..)
  , Trial (..)
  , parseIp
  , islandWith
  , local
  , private
  , within
  , near
  , accepted
  , candidatesOf
  , ladderOf
  , observed
  , shifted
  , remembered
  , roamed
  , restarted
  , introduced
  , retryBackstop
  , step
  , chosen
  , tryFor
  , restFor
  , most
  ) where

import Control.Applicative ((<|>))
import Control.Monad (guard)
import Data.Bits (shift, (.&.))
import Data.ByteString qualified as ByteString
import Data.Containers.ListUtils (nubOrd)
import Data.List (partition)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Read qualified as Read
import Data.Word (Word16, Word8)
import Island.Core.Address (Address (..), parseAddress)
import Island.Core.Dump (Endpoint (..))
import Island.Core.Mesh (fresh)
import Island.Core.WireGuard (Allowed (..), IpAddress (..), renderIp, subnetOf)

data Ladder = Ladder
  { tries :: [Endpoint]
  , rest :: Endpoint
  }
  deriving stock (Eq, Show)

data Trial = Trial
  { ladder :: Ladder
  , index :: Int
  , since :: Integer
  }
  deriving stock (Eq, Show)

tryFor :: Integer
tryFor = 10

restFor :: Integer
restFor = 120

most :: Int
most = 8

parseIp :: T.Text -> Maybe IpAddress
parseIp text = fromV4 <$> parseAddress text <|> parseV6 text
 where
  fromV4 (Address word) = V4 (ByteString.pack [fromIntegral (shift word (negate offset)) | offset <- [24, 16, 8, 0 :: Int]])

parseV6 :: T.Text -> Maybe IpAddress
parseV6 text = do
  groups <- case T.splitOn "::" text of
    [whole] -> do
      found <- parts whole
      guard (length found == 8)
      pure found
    [left, right] -> do
      before <- if T.null left then Just [] else parts left
      after <- if T.null right then Just [] else parts right
      let missing = 8 - length before - length after
      guard (missing >= 1)
      pure (before <> replicate missing 0 <> after)
    _ -> Nothing
  pure (V6 (ByteString.pack (foldMap (\word -> [fromIntegral (shift word (-8)), fromIntegral word]) groups)))
 where
  parts = traverse group . T.splitOn ":"
  group :: T.Text -> Maybe Word16
  group part = case Read.hexadecimal part of
    Right (value, "") | T.length part <= 4 -> Just (fromInteger value)
    _ -> Nothing

islandWith :: T.Text -> Int -> Allowed
islandWith address prefix = Allowed{address = fromMaybe (V4 (ByteString.replicate 4 0)) (parseIp address), prefix = fromIntegral prefix}

local :: IpAddress -> Bool
local = \case
  V4 bytes -> case ByteString.unpack bytes of
    [10, _, _, _] -> True
    [172, b, _, _] -> b .&. 0xf0 == 16
    [192, 168, _, _] -> True
    [169, 254, _, _] -> True
    _ -> False
  V6 bytes -> case ByteString.unpack bytes of
    first : _ -> first .&. 0xfe == 0xfc || first .&. 0xe0 == 0x20
    [] -> False

private :: IpAddress -> Bool
private = \case
  V6 bytes -> case ByteString.unpack bytes of
    first : _ -> first .&. 0xfe == 0xfc
    [] -> False
  address -> local address

within :: Allowed -> IpAddress -> Bool
within network address = sameFamily && (subnetOf Allowed{address, prefix = network.prefix}).address == (subnetOf network).address
 where
  sameFamily = case (network.address, address) of
    (V4 _, V4 _) -> True
    (V6 _, V6 _) -> True
    _ -> False

near :: IpAddress -> IpAddress -> Bool
near mine = within Allowed{address = mine, prefix = sharedPrefix mine}
 where
  sharedPrefix :: IpAddress -> Word8
  sharedPrefix = \case
    V4 _ -> 24
    V6 _ -> 64

accepted :: Allowed -> [Endpoint] -> [Endpoint]
accepted island = take most . nubOrd . filter admissible
 where
  admissible endpoint = case parseIp endpoint.host of
    Just address -> renderIp address == endpoint.host && local address && not (within island address) && endpoint.port > 0
    Nothing -> False

candidatesOf :: Allowed -> Word16 -> [IpAddress] -> [Endpoint]
candidatesOf island port addresses = accepted island [Endpoint{host = renderIp address, port} | address <- addresses]

ladderOf :: [IpAddress] -> Maybe Endpoint -> [Endpoint] -> Maybe Ladder
ladderOf own seen candidates = case nubOrd (close <> foldMap pure public <> far) of
  [] -> Nothing
  tries@(first : _) -> Just Ladder{tries, rest = fromMaybe first public}
 where
  public = seen >>= observed candidates
  theirs = filter (all (`notElem` own) . parsed) candidates
  (close, far) = partition (\candidate -> any (\address -> any (near address) (parsed candidate)) own) theirs
  parsed :: Endpoint -> Maybe IpAddress
  parsed = parseIp . (.host)

observed :: [Endpoint] -> Endpoint -> Maybe Endpoint
observed candidates endpoint = case parseIp endpoint.host of
  Just address | private address && not (any (same address) candidates) -> Nothing
  _ -> Just endpoint
 where
  same address candidate = parseIp candidate.host == Just address && candidate.port == endpoint.port

shifted :: Map.Map T.Text [Endpoint] -> Map.Map T.Text [Endpoint] -> [T.Text]
shifted before after = Map.keys (Map.filter id (Map.intersectionWith (\old new -> not (null old || null new) && Set.fromList old /= Set.fromList new) before after))

remembered :: (a -> Bool) -> Map.Map T.Text a -> Map.Map T.Text a -> Map.Map T.Text a
remembered reported before listed = Map.union (Map.filter reported listed) (Map.restrictKeys before (Map.keysSet listed))

roamed :: Map.Map T.Text Endpoint -> Map.Map T.Text Endpoint -> [T.Text]
roamed before after = Map.keys (Map.filter id (Map.intersectionWith away before after))
 where
  away old new = case (parseIp old.host, parseIp new.host) of
    (Just was, Just now) -> not (private was || private now) && was /= now
    _ -> False

restarted :: Map.Map T.Text ByteString.ByteString -> Map.Map T.Text ByteString.ByteString -> [T.Text]
restarted before after = Map.keys (Map.filter id (Map.intersectionWith (\old new -> not (ByteString.null old || ByteString.null new) && old /= new) before after))

introduced :: Map.Map T.Text ByteString.ByteString -> Map.Map T.Text ByteString.ByteString -> [T.Text]
introduced before after = Map.keys (Map.filter id (Map.intersectionWith (\old new -> ByteString.null old && not (ByteString.null new)) before after))

{- | A failed pairing with a neighbour is tried again on the next event that could make it succeed: news in home's
directory, a link coming alive, a network change. This is the one backstop, logged, if none comes.
-}
retryBackstop :: Integer
retryBackstop = 60

step :: Integer -> Integer -> Maybe Ladder -> Maybe Trial -> Maybe Trial
step now handshake wanted previous = case wanted of
  Nothing -> Nothing
  Just ladder
    | fresh now handshake -> previous
    | otherwise -> Just case previous of
        Just trial | trial.ladder == ladder -> onward trial
        _ -> Trial{ladder, index = 0, since = now}
 where
  onward trial
    | trial.index >= length trial.ladder.tries = if now - trial.since >= restFor then trial{index = 0, since = now} else trial
    | now - trial.since >= tryFor = trial{index = trial.index + 1, since = now}
    | otherwise = trial

chosen :: Trial -> Endpoint
chosen trial = fromMaybe trial.ladder.rest (listToMaybe (drop trial.index trial.ladder.tries))
