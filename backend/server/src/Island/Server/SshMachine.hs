module Island.Server.SshMachine
  ( Keeping (..)
  , keepCertified
  , principalsFile
  ) where

import Control.Concurrent (threadDelay)
import Control.Exception (IOException, throwIO, try)
import Control.Monad (forever, unless, when)
import Data.Aeson (eitherDecodeFileStrict)
import Data.ByteString qualified as ByteString
import Data.Either (isLeft)
import Data.Either.Extra (eitherToMaybe)
import Data.Foldable (for_)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Island.Core.Principals (Access, knownHostsLine, machineConfig, renderPrincipals, safeUser)
import Island.Core.Ssh (Certificate (..), Kind (..), certifies, parseCertificate, parsePublicKey, renderPublicKey, renewDue)
import Island.Server.Env (Clock (..), Journal (..), systemClock, trySync)
import Island.Server.HubService (HubClient (..), withHubAsRoot)
import Island.Server.SshKeygen (keygen, makeKey, placeFile, readPublicKey)
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire
import System.Directory (createDirectoryIfMissing, doesFileExist)
import System.FilePath ((</>))
import System.Posix.Files (setFileMode, setOwnerAndGroup)
import System.Posix.User (getUserEntryForName, userGroupID, userID)

data Keeping = Keeping
  { hub :: T.Text
  , port :: Int
  , state :: FilePath
  , hostKey :: Maybe FilePath
  , users :: [T.Text]
  , every :: Int
  }

keepCertified :: Journal -> Keeping -> IO ()
keepCertified journal keeping = do
  for_ keeping.users \user -> unless (safeUser user) (throwIO (userError ("not a user name: " <> T.unpack user)))
  createDirectoryIfMissing True (keeping.state </> "users")
  setFileMode keeping.state 0o755
  setFileMode (keeping.state </> "users") 0o755
  forever do
    trySync (withHubAsRoot keeping.hub keeping.port (keepRound journal keeping)) >>= either (\failure -> journal.write ("the hub did not answer for SSH: " <> T.pack (show failure))) pure
    -- Certificate freshness is policy, like key rotation: a certificate is short-lived, so it is renewed and the
    -- revocation list read again every `every` seconds, whether or not anything changed.
    threadDelay (keeping.every * 1_000_000)

data Round = Round
  { journal :: Journal
  , keeping :: Keeping
  , client :: HubClient
  , authority :: ByteString.ByteString
  , revocations :: FilePath
  }

data Wanted = Wanted
  { kind :: Kind
  , public :: FilePath
  , path :: FilePath
  }

keepRound :: Journal -> Keeping -> HubClient -> IO ()
keepRound journal keeping client = do
  answer <- client.revoked defMessage
  authority <- either (const (throwIO (userError "the hub's certificate authority does not parse"))) pure (parsePublicKey (answer ^. #authority))
  let hosts = answer ^. #hosts
      round' = Round{journal, keeping, client, authority, revocations = keeping.state </> "revoked.krl"}
      attempt what action = trySync action >>= either (\failure -> journal.write (what <> " was not renewed: " <> T.pack (show failure))) pure
  refresh journal "the SSH revocation list" round'.revocations (answer ^. #krl)
  refresh journal "the SSH certificate authority" (keeping.state </> "authority.pub") (TE.encodeUtf8 (answer ^. #authority <> "\n"))
  refresh journal "the SSH known hosts" (keeping.state </> "known_hosts") (TE.encodeUtf8 (knownHostsLine hosts (answer ^. #authority)))
  refresh journal "the SSH client configuration" (keeping.state </> "ssh_config") (TE.encodeUtf8 (machineConfig keeping.state hosts keeping.users))
  for_ keeping.hostKey \key -> attempt "the host certificate" (certified round' Wanted{kind = Host, public = key <> ".pub", path = keeping.state </> "host-cert.pub"})
  for_ keeping.users \user -> attempt ("the SSH certificate of " <> user) (keepUser round' user)

keepUser :: Round -> T.Text -> IO ()
keepUser round' user = do
  entry <- getUserEntryForName (T.unpack user)
  let directory = round'.keeping.state </> "users" </> T.unpack user
      key = directory </> "id_ed25519"
  createDirectoryIfMissing True directory
  setFileMode directory 0o755
  fresh <- not <$> doesFileExist key
  makeKey key (user <> "@island") >>= either (throwIO . userError . T.unpack) pure
  when fresh do
    setFileMode key 0o600
    setOwnerAndGroup key (userID entry) (userGroupID entry)
    setFileMode (key <> ".pub") 0o644
    round'.journal.write ("made an SSH key for " <> user)
  certified round' Wanted{kind = User, public = key <> ".pub", path = key <> "-cert.pub"}

certified :: Round -> Wanted -> IO ()
certified round' wanted = do
  raw <- readPublicKey wanted.public >>= either (throwIO . userError . T.unpack) pure
  now <- fromIntegral <$> systemClock.now
  held <- either (const Nothing) (eitherToMaybe . parseCertificate . TE.decodeLatin1) <$> try @IOException (ByteString.readFile wanted.path)
  withdrawn <- if null held then pure False else isLeft <$> keygen ["-Q", "-f", T.pack round'.revocations, T.pack wanted.path]
  let due = case held of
        Just certificate -> not (certifies round'.authority raw wanted.kind certificate) || renewDue now certificate || withdrawn
        Nothing -> True
  when due do
    answer <- round'.client.certify (defMessage & #publicKey .~ renderPublicKey raw & #kind .~ wireKind)
    let text = answer ^. #certificate
    certificate <- either (const (throwIO (userError "the hub's certificate does not parse"))) pure (parseCertificate text)
    unless (certifies round'.authority raw wanted.kind certificate) (throwIO (userError "the hub's certificate is not for this key"))
    placeFile 0o644 wanted.path (TE.encodeUtf8 (text <> "\n"))
    round'.journal.write ("SSH " <> T.toLower (T.pack (show wanted.kind)) <> " certificate " <> certificate.keyId <> " for " <> T.intercalate "," certificate.principals <> " until " <> T.pack (show certificate.validBefore))
 where
  wireKind = if wanted.kind == Host then Wire.CERTIFICATE_KIND_HOST else Wire.CERTIFICATE_KIND_USER

refresh :: Journal -> T.Text -> FilePath -> ByteString.ByteString -> IO ()
refresh journal what path bytes = do
  held <- eitherToMaybe <$> try @IOException (ByteString.readFile path)
  unless (held == Just bytes) do
    placeFile 0o644 path bytes
    journal.write (what <> " changed")

principalsFile :: FilePath -> IO ()
principalsFile path =
  eitherDecodeFileStrict path >>= \case
    Left problem -> throwIO (userError problem)
    Right (access :: [Access]) -> either (throwIO . userError . show) TIO.putStr (renderPrincipals access)
