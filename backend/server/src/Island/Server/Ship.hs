module Island.Server.Ship
  ( DrainKeys (..)
  , Shipping (..)
  , drainKeys
  , shipWith
  ) where

import Control.Exception (IOException, try)
import Control.Monad (guard, unless, (<=<))
import Crypto.Error (maybeCryptoError)
import Crypto.PubKey.Curve25519 qualified as X25519
import Data.ByteArray (convert)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.Either.Extra (eitherToMaybe)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe, mapMaybe)
import Data.ProtoLens (decodeMessage, defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time (UTCTime)
import Island.Core.Drain (Push, drainLabel, drainSecret, pushOf)
import Island.Core.Keys (unseal)
import Island.Server.Admin (makeKem)
import Island.Server.Env (Journal (..))
import Island.Server.Kem (Decapsulation, decapsulate, decapsulationFrom)
import Lens.Family2 ((^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire
import System.Directory (doesFileExist)
import System.FilePath ((</>))
import System.Posix.Files (ownerReadMode, ownerWriteMode, setFileMode, unionFileModes)

data DrainKeys = DrainKeys
  { agreement :: X25519.SecretKey
  , kem :: Decapsulation
  }

data Shipping = Shipping
  { keys :: DrainKeys
  , members :: IO (Map.Map T.Text T.Text)
  , deliver :: Push -> IO Bool
  , now :: IO UTCTime
  , journal :: Journal
  }

drainKeys :: FilePath -> IO (Either T.Text DrainKeys)
drainKeys directory = do
  makeKem directory
  made <- doesFileExist (directory </> "x25519.key")
  unless made do
    secret <- X25519.generateSecretKey
    ByteString.writeFile (directory </> "x25519.key") (convert secret)
    setFileMode (directory </> "x25519.key") (ownerReadMode `unionFileModes` ownerWriteMode)
    ByteString.writeFile (directory </> "x25519.pub") (convert (X25519.toPublic secret))
  agreement <- (maybeCryptoError . X25519.secretKey <=< eitherToMaybe) <$> try @IOException (ByteString.readFile (directory </> "x25519.key"))
  kem <- (decapsulationFrom <=< eitherToMaybe) <$> try @IOException (ByteString.readFile (directory </> "kem.key"))
  pure (maybe (Left ("the drain's keys in " <> T.pack directory <> " could not be read")) Right (DrainKeys <$> agreement <*> kem))

shipWith :: Shipping -> Wire.ShipRequest -> IO Wire.ShipResponse
shipWith shipping request = do
  known <- shipping.members
  secret <- decapsulate shipping.keys.kem (request ^. #kemCiphertext) >>= either (const (refuse "the batch does not open")) pure
  (name, plain) <- maybe (refuse "the batch does not open") pure (listToMaybe (mapMaybe (opened secret) (Map.toList known)))
  batch <- either (const (refuse "the batch does not open")) pure (decodeMessage @Wire.LogBatch plain)
  at <- shipping.now
  delivered <- shipping.deliver (pushOf name at (batch ^. #lines))
  if delivered
    then pure defMessage
    else do
      shipping.journal.write ("the log store did not take " <> name <> "'s batch")
      Rpc.throwRpc Rpc.Unavailable "the log store did not take the batch"
 where
  refuse = Rpc.throwRpc Rpc.PermissionDenied
  opened secret (key, name) = do
    theirs <- wireGuardKey key
    let agreed = convert (X25519.dh theirs shipping.keys.agreement) :: ByteString.ByteString
    guard (agreed /= ByteString.replicate 32 0)
    (name,) <$> unseal (drainSecret secret agreed) (drainLabel key) (request ^. #sealed)

wireGuardKey :: T.Text -> Maybe X25519.PublicKey
wireGuardKey text = case Base64.decode (TE.encodeUtf8 text) of
  Right raw | ByteString.length raw == 32 -> maybeCryptoError (X25519.publicKey raw)
  _ -> Nothing
