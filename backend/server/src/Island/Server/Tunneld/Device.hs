module Island.Server.Tunneld.Device
  ( Device (..)
  , Caller (..)
  , signAction
  , devicePublic
  , deviceCreate
  , deviceSign
  , startTime
  ) where

import Control.Exception (IOException, try)
import Data.ByteString qualified as ByteString
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Word (Word32)
import Island.Server.Lock qualified as Lock
import Island.Server.Tunneld.Crypto (pairOf, signatureOf)
import Island.Server.Tunneld.Message (Bytes (..), Problem (..), Reply (..))
import System.Directory (doesFileExist, renameFile)
import System.Entropy (getEntropy)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.Posix.Files (setFileMode)
import System.Process (readProcessWithExitCode)
import System.Timeout (timeout)

data Device = Device
  { directory :: FilePath
  , pkcheck :: Maybe FilePath
  }

data Caller = Caller
  { pid :: Int
  , uid :: Word32
  }
  deriving stock (Eq, Show)

signAction :: T.Text
signAction = "dev.island.sign"

seedsFile :: Device -> Word32 -> FilePath
seedsFile device uid = device.directory </> ("lock-" <> show uid)

stored :: Device -> Word32 -> IO (Either T.Text (Maybe (Lock.LockPublic, Lock.LockPrivate)))
stored device uid = do
  let path = seedsFile device uid
  present <- doesFileExist path
  if not present
    then pure (Right Nothing)
    else
      try @IOException (ByteString.readFile path) >>= \case
        Left _ -> pure (Left "the lock key cannot be read")
        Right seeds -> maybe (Left "the lock key is damaged") (Right . Just) <$> Lock.lockFromSeeds seeds

devicePublic :: Device -> Word32 -> IO Reply
devicePublic device uid =
  stored device uid >>= \case
    Left problem -> pure (Failed LockProblem problem)
    Right found -> pure (Lock (pairOf . fst <$> found))

deviceCreate :: Device -> Word32 -> IO Reply
deviceCreate device uid =
  stored device uid >>= \case
    Left problem -> pure (Failed LockProblem problem)
    Right (Just (public, _)) -> pure (Lock (Just (pairOf public)))
    Right Nothing -> do
      seeds <- getEntropy 64
      let path = seedsFile device uid
          fresh = path <> ".new"
      written <- try @IOException do
        ByteString.writeFile fresh ""
        setFileMode fresh 0o600
        ByteString.writeFile fresh seeds
        renameFile fresh path
      case written of
        Left failure -> pure (Failed LockProblem ("the lock key could not be kept: " <> T.pack (show failure)))
        Right () -> devicePublic device uid

deviceSign :: Device -> Caller -> Bytes -> T.Text -> IO Reply
deviceSign device caller (Bytes message) reason
  | T.null (T.strip reason) = pure (Failed LockProblem "lockSign needs a message and a reason")
  | otherwise =
      stored device caller.uid >>= \case
        Left problem -> pure (Failed LockProblem problem)
        Right Nothing -> pure (Failed NoLock "this device has no lock key")
        Right (Just (_, private)) ->
          confirmed device caller reason >>= \case
            Left problem -> pure (Failed Cancelled problem)
            Right () -> maybe (Failed LockProblem "the lock key could not sign") (Signed . signatureOf) <$> Lock.sign private message

startTime :: Int -> IO (Maybe T.Text)
startTime pid =
  try @IOException (TIO.readFile ("/proc" </> show pid </> "stat")) >>= \case
    Left _ -> pure Nothing
    Right text -> pure case drop 19 (T.words (snd (T.breakOnEnd ")" text))) of
      start : _ -> Just start
      [] -> Nothing

confirmed :: Device -> Caller -> T.Text -> IO (Either T.Text ())
confirmed device caller reason = case device.pkcheck of
  Nothing -> pure (Left "polkit's pkcheck is not on this machine, so nobody can confirm")
  Just tool ->
    startTime caller.pid >>= \case
      Nothing -> pure (Left "the asking process is gone")
      Just start -> do
        let subject = T.intercalate "," [T.pack (show caller.pid), start, T.pack (show caller.uid)]
            arguments =
              [ "--action-id"
              , signAction
              , "--process"
              , subject
              , "--allow-user-interaction"
              , "--detail"
              , "reason"
              , reason
              , "--detail"
              , "polkit.message"
              , reason
              ]
        -- A deadline the owner sets (docs/reactive.md, clock 6): the password prompt waits five minutes for them, then the
        -- request is refused rather than left open.
        outcome <- timeout 300_000_000 (try @IOException (readProcessWithExitCode tool (fmap T.unpack arguments) ""))
        pure case outcome of
          Just (Right (ExitSuccess, _, _)) -> Right ()
          Just (Right (ExitFailure _, _, err)) -> Left ("the owner did not confirm" <> foldMap (": " <>) (nonEmpty (T.strip (T.pack err))))
          Just (Left failure) -> Left ("polkit could not ask: " <> T.pack (show failure))
          Nothing -> Left "the owner did not confirm in time"
 where
  nonEmpty text = if T.null text then Nothing else Just text
