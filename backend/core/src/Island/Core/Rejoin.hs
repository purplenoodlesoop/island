module Island.Core.Rejoin
  ( Rejoin (..)
  , RejoinError (..)
  , rejoinProof
  , checkRejoin
  , rejoinWindow
  , rejoinIssued
  ) where

import Crypto.Hash.Algorithms (SHA256)
import Crypto.MAC.HMAC (HMAC, hmac)
import Data.ByteArray (constEq, convert)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE

data Rejoin = Rejoin
  { publicKey :: T.Text
  , issued :: Integer
  , proof :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

data RejoinError
  = NotAKey
  | BadProof
  | Stale
  | Replayed
  deriving stock (Eq, Show, Enum, Bounded)

rejoinWindow :: Integer
rejoinWindow = 60

rejoinProof :: T.Text -> T.Text -> Integer -> Either RejoinError ByteString.ByteString
rejoinProof base publicKey issued = case Base64.decode (TE.encodeUtf8 base) of
  Right key | ByteString.length key == 32 -> Right (convert (hmac key bytes :: HMAC SHA256))
  _ -> Left NotAKey
 where
  bytes = TE.encodeUtf8 "island/v1 rejoin" <> ByteString.singleton 0 <> TE.encodeUtf8 publicKey <> ByteString.singleton 0 <> TE.encodeUtf8 (T.pack (show issued))

checkRejoin :: T.Text -> Integer -> Integer -> Rejoin -> Either RejoinError ()
checkRejoin base lastTaken now rejoin = do
  expected <- rejoinProof base rejoin.publicKey rejoin.issued
  if
    | not (constEq expected rejoin.proof) -> Left BadProof
    | abs (now - rejoin.issued) > rejoinWindow -> Left Stale
    | rejoin.issued <= lastTaken -> Left Replayed
    | otherwise -> Right ()

{- | The second a member issues a rejoin at: now, or one past the last one when that was this same second or later.
The edge takes each second once per member, so two events in one second, as a network change right after a start,
would otherwise have the second rejoin refused as replayed.
-}
rejoinIssued :: Integer -> Integer -> Integer
rejoinIssued now lastIssued = max now (lastIssued + 1)
