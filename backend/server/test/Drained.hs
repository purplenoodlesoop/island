module Drained
  ( drainTests
  ) where

import Control.Exception (SomeException, try)
import Crypto.Error (maybeCryptoError)
import Crypto.PubKey.Curve25519 qualified as X25519
import Data.ByteArray (convert)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.Either (isLeft, isRight)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (defMessage, encodeMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time (UTCTime (..), fromGregorian)
import Hedgehog
import Island.Core.Drain (Labels (..), Push (..), Stream (..), drainLabel, drainSecret)
import Island.Core.Keys (seal)
import Island.Server.Drain (DrainKeys, Shipping (..), drainKeys, shipWith)
import Island.Server.DrainFiles (drainPublic)
import Island.Server.Env (Journal (..))
import Island.Server.Kem (Encapsulated (..), encapsulate)
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire
import System.IO.Temp (withSystemTempDirectory)

drainTests :: Group
drainTests =
  Group
    "drain"
    [ ("a member's sealed batch reaches the log store under its name", shipped)
    , ("a stranger, a changed batch or another member's key is refused", refused)
    ]

at :: UTCTime
at = UTCTime (fromGregorian 2026 12 8) 36000

line :: T.Text
line = "2026-12-08T09:59:00Z tunnel follow: the tunnel is up"

keyText :: X25519.SecretKey -> T.Text
keyText secret = TE.decodeUtf8 (Base64.encode (convert (X25519.toPublic secret) :: ByteString.ByteString))

batchOf :: [T.Text] -> ByteString.ByteString
batchOf lines' = encodeMessage ((defMessage :: Wire.LogBatch) & #lines .~ lines')

sealedBy :: X25519.SecretKey -> (ByteString.ByteString, ByteString.ByteString) -> ByteString.ByteString -> IO Wire.ShipRequest
sealedBy device (agreementPublic, kemPublic) plain = do
  Encapsulated{ciphertext, secret} <- either (const (fail "the encapsulation failed")) pure =<< encapsulate kemPublic
  drain <- maybe (fail "the drain's key does not parse") pure (maybeCryptoError (X25519.publicKey agreementPublic))
  let agreed = convert (X25519.dh drain device) :: ByteString.ByteString
  sealed <- seal (drainSecret secret agreed) (drainLabel (keyText device)) plain
  pure (defMessage & #publicKey .~ keyText device & #kemCiphertext .~ ciphertext & #sealed .~ sealed)

withDrain :: (DrainKeys -> (ByteString.ByteString, ByteString.ByteString) -> IO a) -> IO a
withDrain continue = withSystemTempDirectory "drain" \directory -> do
  keys <- either (fail . T.unpack) pure =<< drainKeys directory
  public <- maybe (fail "the drain's public keys are missing") pure =<< drainPublic directory
  continue keys public

shippingTo :: DrainKeys -> Map.Map T.Text T.Text -> (Push -> IO Bool) -> Shipping
shippingTo keys members deliver = Shipping{keys, members = pure members, deliver, now = pure at, journal = Journal (const (pure ()))}

shipped :: Property
shipped = withTests 1 $ property do
  pushed <- evalIO do
    device <- X25519.generateSecretKey
    withDrain \keys public -> do
      kept <- newIORef Nothing
      request <- sealedBy device public (batchOf [line])
      _ <- shipWith (shippingTo keys (Map.singleton (keyText device) "mac-yakov") (\push -> writeIORef kept (Just push) >> pure True)) request
      readIORef kept
  pushed === Just Push{streams = [Stream{stream = Labels{job = "island-devices", device = "mac-yakov"}, values = [("1796723940000000000", line)]}]}

refused :: Property
refused = withTests 1 $ property do
  outcomes <- evalIO do
    device <- X25519.generateSecretKey
    other <- X25519.generateSecretKey
    withDrain \keys public -> do
      let both = Map.fromList [(keyText device, "mac-yakov"), (keyText other, "pixel-yakov")]
          ship members request = try @SomeException (shipWith (shippingTo keys members (const (pure True))) request)
      good <- sealedBy device public (batchOf [line])
      let sealed = good ^. #sealed
          flipped = ByteString.take 20 sealed <> ByteString.map (+ 1) (ByteString.take 1 (ByteString.drop 20 sealed)) <> ByteString.drop 21 sealed
      accepted <- ship both good
      stranger <- ship Map.empty good
      changed <- ship both (good & #sealed .~ flipped)
      posing <- ship both (good & #publicKey .~ keyText other)
      pure (isRight accepted, all isLeft [stranger, changed, posing])
  outcomes === (True, True)
