module Island.Server.Drain
  ( Drain (..)
  , runDrain
  ) where

import Control.Exception (IOException, try)
import Data.Aeson (FromJSON, ToJSON, encode)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Time (getCurrentTime)
import GHC.Generics (Generic, Generically (..))
import Island.Core.Drain (Push (..), membersFrom)
import Island.Server.Env (Journal (..), stderrJournal)
import Island.Server.LogsService (LogsServer (..))
import Island.Server.Serve (limited, running, stopSignal)
import Island.Server.Ship (Shipping (..), drainKeys, shipWith)
import Network.HTTP.Client (Manager, RequestBody (..), Response (..), httpNoBody, newManager, parseRequest)
import Network.HTTP.Client qualified as Http
import Network.HTTP.Client.TLS (tlsManagerSettings)
import Network.HTTP.Types (statusCode)
import Peculiar.Rpc qualified as Rpc
import System.Exit (exitFailure)

data Drain = Drain
  { host :: T.Text
  , port :: Int
  , keys :: FilePath
  , members :: FilePath
  , loki :: T.Text
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Drain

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
