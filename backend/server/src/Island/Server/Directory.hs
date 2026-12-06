module Island.Server.Directory
  ( signingKey
  , keepPublishing
  , keepLearning
  ) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.STM (TVar, atomically, readTVarIO, writeTVar)
import Control.Exception (throwIO)
import Control.Monad (forever, void, when)
import Data.ByteString qualified as ByteString
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Island.Core.Address (parseAddress, renderAddress)
import Island.Server.Config (Agent (..))
import Island.Server.Env (Journal (..), trySync)
import Island.Server.Fetch (Fetcher, fetchSmall, newFetcher)
import Island.Server.Hub (Hub (..))
import Island.Server.IslandService (IslandClient (..))
import Island.Server.Lock (LockPrivate (..), LockPublic (..), lockKeyPair)
import Island.Server.Roster (Verified)
import Island.Server.Sightings (View (..), signView, viewOf)
import Island.Server.Tagged (briefly, calling)
import Lens.Family2 ((&), (.~))
import System.Directory (createDirectoryIfMissing, doesFileExist)
import System.FilePath ((</>))
import System.Posix.Files (ownerModes, ownerReadMode, ownerWriteMode, setFileMode, unionFileModes)

signingKey :: Maybe T.Text -> FilePath -> IO (Either T.Text (LockPublic, LockPrivate))
signingKey pinned directory = do
  made <- doesFileExist (directory </> "ml-dsa.key")
  if made
    then Right <$> ((,) <$> (LockPublic <$> part "ed25519.pub" <*> part "ml-dsa.pub") <*> (LockPrivate <$> part "ed25519.key" <*> part "ml-dsa.key"))
    else
      if not (all T.null pinned)
        then pure (Left "the directory key is pinned in every app but missing here; restore it rather than make a new one")
        else Right <$> fresh
 where
  part file = ByteString.readFile (directory </> file)
  fresh = do
    (public, private) <- lockKeyPair >>= maybe (throwIO (userError "the directory signing key could not be made")) pure
    createDirectoryIfMissing True directory
    setFileMode directory ownerModes
    let write file bytes = ByteString.writeFile (directory </> file) bytes >> setFileMode (directory </> file) (ownerReadMode `unionFileModes` ownerWriteMode)
    write "ed25519.key" private.ed25519
    write "ml-dsa.key" private.mlDsa
    write "ed25519.pub" public.ed25519
    write "ml-dsa.pub" public.mlDsa
    pure (public, private)

keepPublishing :: Hub -> TVar (Maybe Verified) -> IO ()
keepPublishing hub current = go Nothing 0
 where
  go previous published = do
    view <- readTVarIO current >>= \held -> viewOf hub held False []
    let undated = view{issued = 0}
        due = previous /= Just undated || view.issued - published >= 120
    outcome <- if due then trySync (publish view) else pure (Right ())
    either (\failure -> hub.journal.write ("the directory was not published: " <> T.pack (show failure))) pure outcome
    threadDelay 10_000_000
    either (const (go previous published)) (const (if due then go (Just undated) view.issued else go previous published)) outcome
  publish view = do
    signed <- signView hub.signing view >>= maybe (throwIO (userError "the directory could not be signed")) pure
    void (calling hub.remote "Publish" briefly \remote -> remote.publish (defMessage & #directory .~ signed))

keepLearning :: Hub -> IO ()
keepLearning hub =
  newFetcher >>= \fetcher -> forever do
    answers <- traverse (ask fetcher) hub.config.publicAddressSources
    case answers of
      first : rest
        | Just address <- first
        , all (== first) rest -> do
            before <- readTVarIO hub.publicEndpoint
            let endpoint = (address, hub.config.hubPort)
            when (before /= Just endpoint) do
              atomically (writeTVar hub.publicEndpoint (Just endpoint))
              hub.journal.write "the hub's public address changed"
      _ -> pure ()
    threadDelay 60_000_000
 where
  ask :: Fetcher -> T.Text -> IO (Maybe T.Text)
  ask fetcher source =
    trySync (fetchSmall fetcher source) >>= \case
      Right (Right bytes)
        | Right text <- T.strip <$> TE.decodeUtf8' bytes
        , Just address <- parseAddress text
        , renderAddress address == text ->
            pure (Just text)
      _ -> pure Nothing
