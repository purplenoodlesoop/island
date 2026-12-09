module Island.Core.Keys
  ( Enrolled (..)
  , KeyError (..)
  , enrolled
  , rotated
  , paired
  , seal
  , unseal
  , callTag
  , callHeader
  , callValue
  , offerProof
  , identityProof
  , answerBytes
  , answerProof
  , callMatches
  , offerDigest
  ) where

import Crypto.Cipher.ChaChaPoly1305 qualified as ChaCha
import Crypto.Error (maybeCryptoError, throwCryptoError)
import Crypto.Hash (Digest, hash)
import Crypto.Hash.Algorithms (SHA256)
import Crypto.KDF.HKDF qualified as Hkdf
import Crypto.MAC.HMAC (HMAC, hmac)
import Crypto.PubKey.Curve25519 qualified as X25519
import Data.ByteArray (constEq, convert)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.ByteString.Base64 qualified as Base64
import Data.ByteString.Char8 qualified as Char8
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE

newtype Enrolled = Enrolled
  { edge :: T.Text
  }
  deriving stock (Eq, Show)

data KeyError
  = NotASecret
  | NotAKey
  deriving stock (Eq, Show)

enrolled :: ByteString.ByteString -> Either KeyError Enrolled
enrolled secret = do
  shared <- secretOf secret
  pure Enrolled{edge = derive ByteString.empty shared "island/v1 enrol edge"}

rotated :: T.Text -> ByteString.ByteString -> Either KeyError T.Text
rotated current secret = do
  shared <- secretOf secret
  salt <- either (const (Left NotAKey)) Right (Base64.decode (TE.encodeUtf8 current))
  if ByteString.length salt == 32 then Right (derive salt shared "island/v1 rotate edge") else Left NotAKey

paired :: T.Text -> T.Text -> ByteString.ByteString -> Either KeyError T.Text
paired one other secret = do
  shared <- secretOf secret
  pure (derive ByteString.empty shared (TE.encodeUtf8 ("island/v1 pair " <> min one other <> " " <> max one other)))

secretOf :: ByteString.ByteString -> Either KeyError ByteString.ByteString
secretOf secret = if ByteString.length secret == 32 then Right secret else Left NotASecret

derive :: ByteString.ByteString -> ByteString.ByteString -> ByteString.ByteString -> T.Text
derive salt secret info = TE.decodeUtf8 (Base64.encode (Hkdf.expand (Hkdf.extract @SHA256 salt secret) info 32 :: ByteString.ByteString))

-- ChaCha20-Poly1305 under a key of its own per label.
sealing :: ByteString.ByteString -> T.Text -> ByteString.ByteString -> ChaCha.State
sealing shared label nonce = ChaCha.finalizeAAD (throwCryptoError (ChaCha.initialize key =<< ChaCha.nonce12 nonce))
 where
  key = Hkdf.expand (Hkdf.extract @SHA256 ByteString.empty shared) (TE.encodeUtf8 label) 32 :: ByteString.ByteString

-- Nonce, ciphertext, tag. The caller draws a fresh nonce of exactly 12 bytes
-- for every seal.
seal :: ByteString.ByteString -> T.Text -> ByteString.ByteString -> ByteString.ByteString -> ByteString.ByteString
seal shared label nonce plain = nonce <> cipher <> convert (ChaCha.finalize state)
 where
  (cipher, state) = ChaCha.encrypt plain (sealing shared label nonce)

unseal :: ByteString.ByteString -> T.Text -> ByteString.ByteString -> Maybe ByteString.ByteString
unseal shared label sealed
  | ByteString.length sealed < 28 = Nothing
  | constEq (convert (ChaCha.finalize state) :: ByteString.ByteString) tag = Just plain
  | otherwise = Nothing
 where
  (nonce, rest) = ByteString.splitAt 12 sealed
  (cipher, tag) = ByteString.splitAt (ByteString.length rest - 16) rest
  (plain, state) = ChaCha.decrypt cipher (sealing shared label nonce)

callTag :: T.Text -> ByteString.ByteString -> Integer -> Either KeyError ByteString.ByteString
callTag base path unix = do
  key <- either (const (Left NotAKey)) Right (Base64.decode (TE.encodeUtf8 base))
  if ByteString.length key /= 32
    then Left NotAKey
    else do
      let callKey = Hkdf.expand (Hkdf.extract @SHA256 ByteString.empty key) (TE.encodeUtf8 "island/v1 calls") 32 :: ByteString.ByteString
      Right (convert (hmac callKey (TE.encodeUtf8 "island/v1 call" <> ByteString.singleton 0 <> path <> ByteString.singleton 0 <> TE.encodeUtf8 (T.pack (show unix))) :: HMAC SHA256))

callHeader :: ByteString.ByteString
callHeader = "island-call"

callValue :: T.Text -> ByteString.ByteString -> Integer -> Either KeyError ByteString.ByteString
callValue base path unix = (\tag -> Char8.pack (show unix) <> "." <> Base16.encode tag) <$> callTag base path unix

offerProof :: T.Text -> T.Text -> T.Text -> ByteString.ByteString -> Integer -> Maybe ByteString.ByteString
offerProof current from to kemPublic issued = pairMac current (pairBytes "island/v1 pair offer" [TE.encodeUtf8 from, TE.encodeUtf8 to, kemPublic, TE.encodeUtf8 (T.pack (show issued))])

identityProof :: T.Text -> T.Text -> Either KeyError T.Text
identityProof private peer = do
  own <- wireGuard X25519.secretKey private
  theirs <- wireGuard X25519.publicKey peer
  let shared = convert (X25519.dh theirs own) :: ByteString.ByteString
      ours = convert (X25519.toPublic own) :: ByteString.ByteString
      other = convert theirs :: ByteString.ByteString
  if shared == ByteString.replicate 32 0
    then Left NotAKey
    else Right (derive "island/v1 pair proof" shared (min ours other <> max ours other))
 where
  wireGuard parse text = case Base64.decode (TE.encodeUtf8 text) of
    Right raw | ByteString.length raw == 32 -> maybe (Left NotAKey) Right (maybeCryptoError (parse raw))
    _ -> Left NotAKey

answerBytes :: T.Text -> T.Text -> ByteString.ByteString -> ByteString.ByteString -> ByteString.ByteString
answerBytes from to kemPublic ciphertext = pairBytes "island/v1 pair answer" [TE.encodeUtf8 from, TE.encodeUtf8 to, kemPublic, ciphertext]

answerProof :: T.Text -> ByteString.ByteString -> Maybe ByteString.ByteString
answerProof = pairMac

pairBytes :: T.Text -> [ByteString.ByteString] -> ByteString.ByteString
pairBytes label parts = TE.encodeUtf8 label <> foldMap (ByteString.singleton 0 <>) parts

pairMac :: T.Text -> ByteString.ByteString -> Maybe ByteString.ByteString
pairMac current bytes = case Base64.decode (TE.encodeUtf8 current) of
  Right key | ByteString.length key == 32 -> Just (convert (hmac key bytes :: HMAC SHA256))
  _ -> Nothing

callMatches :: T.Text -> ByteString.ByteString -> Integer -> ByteString.ByteString -> Bool
callMatches base path unix tag = any (\expected -> constEq (Base16.encode expected) tag) (callTag base path unix)

offerDigest :: ByteString.ByteString -> ByteString.ByteString
offerDigest kem = convert (hash kem :: Digest SHA256)
