module Island.Server.Drain
  ( Drain (..)
  , DrainKeys (..)
  , Shipping (..)
  , runDrain
  , drainKeys
  , shipWith
  ) where

import Control.Exception (IOException, try)
import Control.Monad (unless)
import Crypto.Error (maybeCryptoError)
import Crypto.PubKey.Curve25519 qualified as X25519
import Data.Aeson (FromJSON, ToJSON, encode)
import Data.ByteArray (convert)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.Either.Extra (eitherToMaybe)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (decodeMessage, defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Data.Time (UTCTime, getCurrentTime)
import GHC.Generics (Generic, Generically (..))
import Island.Core.Drain (Push (..), drainLabel, drainSecret, membersFrom, pushOf)
import Island.Core.Keys (unseal)
import Island.Server.Admin (makeKem)
import Island.Server.Env (Journal (..), stderrJournal)
import Island.Server.Kem (Decapsulation, decapsulate, decapsulationFrom)
import Island.Server.LogsService (LogsServer (..))
import Island.Server.Serve (limited, running, stopSignal)
import Lens.Family2 ((^.))
import Network.HTTP.Client (Manager, RequestBody (..), Response (..), httpNoBody, newManager, parseRequest)
import Network.HTTP.Client qualified as Http
import Network.HTTP.Client.TLS (tlsManagerSettings)
import Network.HTTP.Types (statusCode)
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire
import System.Directory (doesFileExist)
import System.Exit (exitFailure)
import System.FilePath ((</>))
import System.Posix.Files (ownerReadMode, ownerWriteMode, setFileMode, unionFileModes)

data Drain = Drain
  { host :: T.Text
  , port :: Int
  , keys :: FilePath
  , members :: FilePath
  , loki :: T.Text
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Drain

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
  agreement <- (>>= maybeCryptoError . X25519.secretKey) . eitherToMaybe <$> try @IOException (ByteString.readFile (directory </> "x25519.key"))
  kem <- (>>= decapsulationFrom) . eitherToMaybe <$> try @IOException (ByteString.readFile (directory </> "kem.key"))
  pure (maybe (Left ("the drain's keys in " <> T.pack directory <> " could not be read")) Right (DrainKeys <$> agreement <*> kem))

shipWith :: Shipping -> Wire.ShipRequest -> IO Wire.ShipResponse
shipWith shipping request = do
  let sender = request ^. #publicKey
  known <- shipping.members
  name <- maybe (refuse "this key is no island member") pure (Map.lookup sender known)
  theirs <- maybe (refuse "this key is no island member") pure (wireGuardKey sender)
  let agreed = convert (X25519.dh theirs shipping.keys.agreement) :: ByteString.ByteString
  unless (agreed /= ByteString.replicate 32 0) (refuse "this key is no island member")
  secret <- decapsulate shipping.keys.kem (request ^. #kemCiphertext) >>= either (const (refuse "the batch does not open")) pure
  plain <- maybe (refuse "the batch does not open") pure (unseal (drainSecret secret agreed) (drainLabel sender) (request ^. #sealed))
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

wireGuardKey :: T.Text -> Maybe X25519.PublicKey
wireGuardKey text = case Base64.decode (TE.encodeUtf8 text) of
  Right raw | ByteString.length raw == 32 -> maybeCryptoError (X25519.publicKey raw)
  _ -> Nothing

toLoki :: Manager -> Journal -> T.Text -> Push -> IO Bool
toLoki manager journal url push
  | null push.streams = pure True
  | otherwise = do
      request <- parseRequest (T.unpack url)
      answered <-
        try @Http.HttpException
          ( httpNoBody
              request{Http.method = "POST", Http.requestHeaders = [("Content-Type", "application/json")], Http.requestBody = RequestBodyLBS (encode push)}
              manager
          )
      case answered of
        Right response | statusCode (responseStatus response) < 300 -> pure True
        Right response -> journal.write ("the log store answered " <> T.pack (show (statusCode (responseStatus response)))) >> pure False
        Left failure -> journal.write ("the log store is unreachable: " <> T.pack (show failure)) >> pure False

runDrain :: Drain -> IO ()
runDrain config = do
  keys <- drainKeys config.keys >>= either (\problem -> stderrJournal.write problem >> exitFailure) pure
  manager <- newManager tlsManagerSettings
  stop <- stopSignal
  let shipping =
        Shipping
          { keys
          , members = either (const Map.empty) membersFrom <$> try @IOException (TIO.readFile config.members)
          , deliver = toLoki manager stderrJournal config.loki
          , now = getCurrentTime
          , journal = stderrJournal
          }
  stderrJournal.write ("the log drain listens on " <> config.host <> ":" <> T.pack (show config.port))
  running
    stop
    [Rpc.serveEndpoints (limited stop Rpc.defaultSettings{Rpc.host = config.host, Rpc.port = config.port}) [Rpc.endpoint LogsServer{ship = \_ request -> shipWith shipping request}]]
    []
