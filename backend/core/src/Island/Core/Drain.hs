module Island.Core.Drain
  ( Push (..)
  , Stream (..)
  , Labels (..)
  , drainLabel
  , drainSecret
  , stampOf
  , pushOf
  , membersFrom
  , membersText
  , keptFor
  ) where

import Control.Applicative ((<|>))
import Data.Aeson (ToJSON)
import Data.ByteString qualified as ByteString
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text qualified as T
import Data.Time (NominalDiffTime, UTCTime, addUTCTime, nominalDay, zonedTimeToUTC)
import Data.Time.Clock.POSIX (utcTimeToPOSIXSeconds)
import Data.Time.Format.ISO8601 (iso8601ParseM)
import Data.Traversable (mapAccumL)
import GHC.Generics (Generic, Generically (..))

data Labels = Labels
  { job :: T.Text
  , device :: T.Text
  }
  deriving stock (Eq, Show, Generic)
  deriving (ToJSON) via Generically Labels

data Stream = Stream
  { stream :: Labels
  , values :: [(T.Text, T.Text)]
  }
  deriving stock (Eq, Show, Generic)
  deriving (ToJSON) via Generically Stream

newtype Push = Push
  { streams :: [Stream]
  }
  deriving stock (Eq, Show, Generic)
  deriving (ToJSON) via Generically Push

drainLabel :: T.Text -> T.Text
drainLabel publicKey = "island/v1 log " <> publicKey

drainSecret :: ByteString.ByteString -> ByteString.ByteString -> ByteString.ByteString
drainSecret kem agreement = kem <> agreement

keptFor :: NominalDiffTime
keptFor = 6 * nominalDay

stampOf :: T.Text -> Maybe UTCTime
stampOf line = (zonedTimeToUTC <$> iso8601ParseM stamp) <|> iso8601ParseM stamp
 where
  stamp = T.unpack (T.takeWhile (/= ' ') line)

pushOf :: T.Text -> UTCTime -> [T.Text] -> Push
pushOf device now said =
  Push
    { streams =
        [ Stream{stream = Labels{job = "island-devices", device}, values}
        | let values = [(nanos at, line) | (at, line) <- stamped, addUTCTime keptFor at >= now]
        , not (null values)
        ]
    }
 where
  stamped = snd (mapAccumL carry Nothing (filter (not . T.null . T.strip) said))
  carry previous line =
    let at = maybe (fromMaybe now previous) (min now) (stampOf line)
     in (Just at, (at, line))
  nanos at = T.pack (show (floor (utcTimeToPOSIXSeconds at * 1_000_000_000) :: Integer))

membersFrom :: T.Text -> Map.Map T.Text T.Text
membersFrom text = Map.fromList [(key, name) | line <- T.lines text, (key : name : _) <- [T.words line]]

membersText :: [(T.Text, T.Text)] -> T.Text
membersText members = T.unlines [key <> " " <> name | (key, name) <- members]
