module Island.Server.Fetch
  ( Fetcher
  , FetchError (..)
  , newFetcher
  , fetchSmall
  , answerLimit
  ) where

import Control.Exception (IOException, try)
import Data.ByteString qualified as ByteString
import Data.ByteString.Lazy qualified as Lazy
import Data.Text qualified as T
import Network.HTTP.Client (HttpException, Manager, ManagerSettings (..), Request (..), Response (..), brReadSome, parseRequest, responseTimeoutMicro, withResponse)
import Network.HTTP.Client.TLS (newTlsManagerWith, tlsManagerSettings)
import Network.HTTP.Types (statusCode)
import System.IO (IOMode (..), withFile)
import System.Timeout (timeout)

newtype Fetcher = Fetcher Manager

data FetchError
  = NotHttps
  | TooSlow
  | TooLarge
  | Unsuccessful Int
  | Unreachable T.Text
  deriving stock (Eq, Show)

answerLimit :: Int
answerLimit = 1024

newFetcher :: IO Fetcher
newFetcher = Fetcher <$> newTlsManagerWith tlsManagerSettings{managerResponseTimeout = responseTimeoutMicro 10_000_000}

limited :: ByteString.ByteString -> Either FetchError ByteString.ByteString
limited bytes = if ByteString.length bytes > answerLimit then Left TooLarge else Right bytes

fetchSmall :: Fetcher -> T.Text -> IO (Either FetchError ByteString.ByteString)
fetchSmall (Fetcher manager) source
  | Just path <- T.stripPrefix "file://" source =
      either (Left . Unreachable . T.pack . show) limited <$> try @IOException (withFile (T.unpack path) ReadMode (`ByteString.hGetSome` (answerLimit + 1)))
  | "https://" `T.isPrefixOf` source =
      -- A call's deadline (docs/reactive.md, clock 6): a source that does not answer in time is reported too slow.
      timeout 10_000_000 (try @HttpException asked) >>= \case
        Nothing -> pure (Left TooSlow)
        Just (Left failure) -> pure (Left (Unreachable (T.pack (show failure))))
        Just (Right answer) -> pure answer
  | otherwise = pure (Left NotHttps)
 where
  asked = do
    request <- parseRequest (T.unpack source)
    withResponse request{redirectCount = 0} manager \response -> do
      let code = statusCode (responseStatus response)
      if code < 200 || code >= 300
        then pure (Left (Unsuccessful code))
        else limited . Lazy.toStrict <$> brReadSome (responseBody response) (answerLimit + 1)
