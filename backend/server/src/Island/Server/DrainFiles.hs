{-# LANGUAGE CPP #-}

module Island.Server.DrainFiles
  ( drainPublic
  , watchDrain
  ) where

import Control.Exception (IOException, try)
import Data.ByteString qualified as ByteString
import Data.Either.Extra (eitherToMaybe)
import System.FilePath ((</>))
#ifdef INOTIFY
import Control.Concurrent.STM (atomically, check, newTVarIO, readTVar, writeTVar)
import Control.Monad (forever, void)
import Data.ByteString.Char8 qualified as Char8
import System.FilePath (dropTrailingPathSeparator, takeDirectory)
import System.INotify (EventVariety (..), addWatch, withINotify)
#else
import Control.Concurrent (threadDelay)
import Control.Monad (forever)
#endif

drainPublic :: FilePath -> IO (Maybe (ByteString.ByteString, ByteString.ByteString))
drainPublic directory = do
  agreement <- eitherToMaybe <$> try @IOException (ByteString.readFile (directory </> "x25519.pub"))
  kem <- eitherToMaybe <$> try @IOException (ByteString.readFile (directory </> "kem.pub"))
  pure ((,) <$> agreement <*> kem)

{- | Runs the action on start and again whenever inotify says the drain's key files, or their directory, changed: the
drain unit writes them and announces nothing else. The directory may not exist yet, so its parent is watched too.
-}
watchDrain :: FilePath -> IO () -> IO ()
#ifdef INOTIFY
watchDrain directory react = do
  changed <- newTVarIO True
  let poke = const (atomically (writeTVar changed True))
      watch notify path = void (try @IOException (addWatch notify [Create, MoveIn, CloseWrite, Delete, MoveOut] (Char8.pack path) poke))
  withINotify \notify -> do
    watch notify (takeDirectory (dropTrailingPathSeparator directory))
    forever do
      atomically (readTVar changed >>= check >> writeTVar changed False)
      watch notify directory
      react
#else
-- Without inotify (the agent runs on Linux alone) the files are read once, at start.
watchDrain _ react = react >> forever (threadDelay maxBound)
#endif
