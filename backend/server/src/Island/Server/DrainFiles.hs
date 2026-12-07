module Island.Server.DrainFiles
  ( drainPublic
  ) where

import Control.Exception (IOException, try)
import Data.ByteString qualified as ByteString
import Data.Either.Extra (eitherToMaybe)
import System.FilePath ((</>))

drainPublic :: FilePath -> IO (Maybe (ByteString.ByteString, ByteString.ByteString))
drainPublic directory = do
  agreement <- eitherToMaybe <$> try @IOException (ByteString.readFile (directory </> "x25519.pub"))
  kem <- eitherToMaybe <$> try @IOException (ByteString.readFile (directory </> "kem.pub"))
  pure ((,) <$> agreement <*> kem)
