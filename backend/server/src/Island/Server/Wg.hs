module Island.Server.Wg
  ( Wg (..)
  , WgError (..)
  , HasWg (..)
  , systemWg
  , serialized
  , describeWgError
  ) where

import Control.Concurrent (MVar, withMVar)
import Control.Monad (void)
import Data.Either.Extra (mapLeft)
import Data.Foldable (find)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Island.Core.Dump (DumpError, Endpoint, PeerState (..), parseDump, renderEndpoint)
import Island.Core.Netlink (NetlinkError)
import Island.Core.Peers (Wanted (..))
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO (hClose, hPutStr)
import System.IO.Temp (withTempFile)
import System.Process (readProcessWithExitCode)
import Text.Read (readMaybe)

data WgError
  = WgFailed [T.Text] T.Text
  | Unreadable DumpError
  | KernelFailed NetlinkError
  deriving stock (Eq, Show)

data Wg = Wg
  { peers :: T.Text -> IO (Either WgError [PeerState])
  , setPeer :: T.Text -> Wanted -> IO (Either WgError ())
  , removePeer :: T.Text -> T.Text -> IO (Either WgError ())
  , setKey :: T.Text -> T.Text -> T.Text -> IO (Either WgError ())
  , restartPeer :: T.Text -> T.Text -> T.Text -> IO (Either WgError ())
  -- ^ Sets the key by removing the peer and adding it again as it was, so a handshake starts at once on the new key.
  , setRoute :: T.Text -> T.Text -> T.Text -> IO (Either WgError ())
  , clearRoute :: T.Text -> T.Text -> IO (Either WgError ())
  , setEndpoint :: T.Text -> T.Text -> Endpoint -> Maybe Int -> IO (Either WgError ())
  , ownKey :: T.Text -> IO (Either WgError T.Text)
  , privateKey :: T.Text -> IO (Either WgError T.Text)
  , presharedKeys :: T.Text -> IO (Either WgError (Map.Map T.Text T.Text))
  , secret :: IO (Either WgError T.Text)
  , listenPort :: T.Text -> IO (Either WgError Int)
  , handshakeAt :: T.Text -> T.Text -> IO (Either WgError Integer)
  {- ^ A peer's latest handshake in nanoseconds since the epoch (0 for none), so one after a given moment is told apart
  from one earlier in the same second. The command line knows only the second.
  -}
  }

class HasWg env where
  wg :: env -> Wg

{- | One change to WireGuard at a time among the loops that share the lock. A restarted peer is read and then written
back, so a change another loop made between the two (an endpoint, a route) would otherwise be undone.
-}
serialized :: MVar () -> Wg -> Wg
serialized lock wg =
  wg
    { setPeer = \interface -> one . wg.setPeer interface
    , removePeer = \interface -> one . wg.removePeer interface
    , setKey = \interface key -> one . wg.setKey interface key
    , restartPeer = \interface key -> one . wg.restartPeer interface key
    , setRoute = \interface key -> one . wg.setRoute interface key
    , clearRoute = \interface -> one . wg.clearRoute interface
    , setEndpoint = \interface key endpoint -> one . wg.setEndpoint interface key endpoint
    }
 where
  one :: IO a -> IO a
  one = withMVar lock . const

describeWgError :: WgError -> T.Text
describeWgError = \case
  WgFailed arguments output -> "wg " <> T.unwords arguments <> " failed: " <> T.strip output
  Unreadable reason -> "wg show could not be read: " <> T.pack (show reason)
  KernelFailed reason -> "the kernel's WireGuard refused: " <> T.pack (show reason)

systemWg :: FilePath -> FilePath -> Wg
systemWg binary scratch =
  Wg
    { peers = \interface -> do
        output <- run ["show", interface, "dump"]
        pure (output >>= mapLeft Unreadable . parseDump)
    , setPeer = \interface wanted ->
        withTempFile scratch "psk" \path handle -> do
          hPutStr handle (T.unpack wanted.presharedKey)
          hClose handle
          result <-
            run
              [ "set"
              , interface
              , "peer"
              , wanted.publicKey
              , "preshared-key"
              , T.pack path
              , "allowed-ips"
              , wanted.address <> "/32"
              ]
          pure (void result)
    , removePeer = \interface key -> void <$> run ["set", interface, "peer", key, "remove"]
    , setKey = \interface key psk ->
        withTempFile scratch "psk" \path handle -> do
          hPutStr handle (T.unpack psk)
          hClose handle
          void <$> run ["set", interface, "peer", key, "preshared-key", T.pack path]
    , -- The command line has no single call that removes and adds a peer, so here the key is set in place.
      restartPeer = \interface key psk ->
        withTempFile scratch "psk" \path handle -> do
          hPutStr handle (T.unpack psk)
          hClose handle
          void <$> run ["set", interface, "peer", key, "preshared-key", T.pack path]
    , presharedKeys = \interface -> fmap keyed <$> run ["show", interface, "preshared-keys"]
    , setRoute = \interface key address -> void <$> run ["set", interface, "peer", key, "allowed-ips", address <> "/32"]
    , clearRoute = \interface key -> void <$> run ["set", interface, "peer", key, "allowed-ips", ""]
    , setEndpoint = \interface key endpoint keepalive -> void <$> run (["set", interface, "peer", key, "endpoint", renderEndpoint endpoint] <> foldMap (\every -> ["persistent-keepalive", T.pack (show every)]) keepalive)
    , ownKey = \interface -> fmap T.strip <$> run ["show", interface, "public-key"]
    , privateKey = \interface -> fmap T.strip <$> run ["show", interface, "private-key"]
    , secret = fmap T.strip <$> run ["genpsk"]
    , listenPort = \interface -> (>>= \output -> maybe (Left (WgFailed ["show", interface, "listen-port"] output)) Right (readMaybe (T.unpack (T.strip output)))) <$> run ["show", interface, "listen-port"]
    , handshakeAt = \interface key -> fmap (maybe 0 ((* 1_000_000_000) . (.latestHandshake)) . find (\state -> state.publicKey == key)) . (>>= mapLeft Unreadable . parseDump) <$> run ["show", interface, "dump"]
    }
 where
  keyed output = Map.fromList [(key, psk) | line <- T.lines output, [key, psk] <- [T.splitOn "\t" line], psk /= "(none)"]
  run arguments = do
    (code, out, err) <- readProcessWithExitCode (binary </> "wg") (fmap T.unpack arguments) ""
    pure case code of
      ExitSuccess -> Right (T.pack out)
      ExitFailure _ -> Left (WgFailed arguments (T.pack err))
