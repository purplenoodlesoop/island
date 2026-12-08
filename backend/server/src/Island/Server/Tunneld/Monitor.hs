module Island.Server.Tunneld.Monitor
  ( monitor
  , watchdog
  , forgetDns
  , currentState
  , announce
  ) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.MVar (modifyMVar, modifyMVar_, readMVar)
import Control.Concurrent.STM (atomically, check, orElse, readTVar, readTVarIO, registerDelay, writeTVar)
import Control.Exception (IOException, SomeException, try)
import Control.Monad (forever, unless, when)
import Data.Foldable (for_)
import Data.IORef (atomicModifyIORef', modifyIORef', readIORef, writeIORef)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text qualified as T
import Data.Time.Clock.POSIX (getPOSIXTime)
import Data.Word (Word32)
import GHC.Clock (getMonotonicTime)
import Island.Core.EdgeFilter (EdgeRule (..))
import Island.Core.Links (age, alive, homeOf, named, started)
import Island.Core.Quick (Quick (..), QuickPeer (..), keepPeers)
import Island.Core.WireGuard (DeviceReport (..), PeerReport (..))
import Island.Server.Env (Journal (..))
import Island.Server.Kernel (deviceOf, encodeKey)
import Island.Server.Tunneld.Daemon
import Island.Server.Tunneld.Interface (applyQuick, describeApplyError)
import Island.Server.Tunneld.Logbook (wantedBy)
import Island.Server.Tunneld.Message (Pushed (..))
import Network.Socket (ifNameToIndex)
import System.Exit (ExitCode (..))
import System.Process (readProcessWithExitCode)

monitor :: Daemon -> IO ()
monitor daemon = forever do
  try @SomeException (announce daemon >> look daemon >> announce daemon) >>= either (\failure -> daemon.journal.write ("looking at the tunnel failed: " <> T.pack (show failure))) pure
  sampled <- registerDelay (lookEvery * 1_000_000)
  atomically ((readTVar daemon.pushing.nudged >>= check) `orElse` (readTVar sampled >>= check))
  atomically (writeTVar daemon.pushing.nudged False)

currentState :: Daemon -> IO T.Text
currentState daemon = do
  current <- readMVar daemon.applied
  up <- isJust <$> ifNameToIndex (T.unpack daemon.settings.interface)
  waiting <- maybe (pure False) (wantedBy daemon.settings.state . (.owner)) current
  pure (if up then "connected" else if waiting then "connecting" else "disconnected")

announce :: Daemon -> IO ()
announce daemon = do
  now <- currentState daemon
  before <- atomicModifyIORef' daemon.pushing.shown (Just now,)
  unless (before == Just now) (push daemon Nothing (StateChanged now))

look :: Daemon -> IO ()
look daemon =
  readMVar daemon.applied >>= \case
    Nothing -> forgetDns daemon
    Just each ->
      ifNameToIndex (T.unpack daemon.settings.interface) >>= \case
        Nothing -> restore daemon each
        Just index -> do
          writeIORef daemon.retry (0, fromIntegral lookEvery)
          watchLinks daemon each (fromIntegral index)

forgetDns :: Daemon -> IO ()
forgetDns daemon = do
  writeIORef daemon.dns Nothing
  writeIORef daemon.links Map.empty
  writeIORef daemon.pushing.handshook Map.empty

edgeOf :: Applied -> Maybe Word32
edgeOf each = (.address) <$> each.edge

restore :: Daemon -> Applied -> IO ()
restore daemon each = do
  forgetDns daemon
  on <- wantedBy daemon.settings.state each.owner
  now <- getMonotonicTime
  (next, _) <- readIORef daemon.retry
  when (on && now >= next) do
    note daemon each.owner "tunnel" False "the tunnel's interface is gone while island is on: starting it again"
    outcome <- modifyMVar daemon.applied \held -> case held of
      Just again
        | again.text == each.text
        , again.owner == each.owner -> do
            still <- wantedBy daemon.settings.state again.owner
            gone <- null <$> ifNameToIndex (T.unpack daemon.settings.interface)
            if still && gone then (held,) . Just <$> applyQuick daemon.settings.interface again.edge Nothing again.quick else pure (held, Nothing)
      _ -> pure (held, Nothing)
    case outcome of
      Just (Right ()) -> do
        note daemon each.owner "tunnel" False ("started again: " <> started each.quick (edgeOf each) <> "; DNS stays with the network until home answers")
        writeIORef daemon.retry (0, fromIntegral lookEvery)
        writeIORef daemon.failure Nothing
      Just (Left problem) -> do
        writeIORef daemon.failure (Just (describeApplyError problem))
        note daemon each.owner "tunnel" True ("starting again failed, again on the next network event or in " <> T.pack (show (round restoreBackstop :: Int)) <> " s: " <> describeApplyError problem)
        writeIORef daemon.retry (now + restoreBackstop, restoreBackstop)
      Nothing -> pure ()

watchLinks :: Daemon -> Applied -> Word32 -> IO ()
watchLinks daemon each index =
  deviceOf daemon.settings.interface >>= \case
    Left _ -> pure ()
    Right report -> do
      now <- floor <$> getPOSIXTime
      let heard = Map.fromList [(encodeKey peer.publicKey, peer.handshake) | peer <- report.peers]
          at peer = Map.findWithDefault 0 peer.publicKey heard
          name = named each.quick (edgeOf each)
      known <- readIORef daemon.links
      told <- readIORef daemon.pushing.handshook
      for_ each.quick.peers \peer -> do
        let living = alive now (at peer)
            before = Map.lookup peer.publicKey known
            flipped = before /= Just living && (isJust before || living)
        when flipped do
          note daemon each.owner "tunnel" False (name peer <> " is " <> (if living then "alive" else "silent") <> ": last handshake " <> age now (at peer))
        when (flipped || Map.lookup peer.publicKey told /= Just (at peer)) (push daemon (Just each.owner) (LinkChanged peer.publicKey (at peer)))
      writeIORef daemon.links (Map.fromList [(peer.publicKey, alive now (at peer)) | peer <- each.quick.peers])
      writeIORef daemon.pushing.handshook (Map.fromList [(peer.publicKey, at peer) | peer <- each.quick.peers])
      current <- readIORef daemon.dns
      let onHome = current == Just (index, each.quick.dns)
      clock <- getMonotonicTime
      last' <- readIORef daemon.aged
      when (clock - last' >= 60) do
        writeIORef daemon.aged clock
        note daemon each.owner "tunnel" False ("handshakes: " <> T.intercalate ", " [name peer <> " " <> age now (at peer) | peer <- each.quick.peers] <> "; DNS " <> (if onHome then "through home" else "from the network"))
      for_ (homeOf each.quick) \home -> do
        let wanted = alive now (at home)
        unless (wanted == onHome) (switch daemon each index wanted (age now (at home)))

switch :: Daemon -> Applied -> Word32 -> Bool -> T.Text -> IO ()
switch daemon each index home since = for_ daemon.resolver \tool -> do
  let interface = T.unpack daemon.settings.interface
      steps =
        if home
          then [["dns", interface] <> fmap T.unpack each.quick.dns, ["domain", interface, "~."], ["default-route", interface, "true"]]
          else [["revert", interface]]
  outcomes <- traverse (\arguments -> try @IOException (readProcessWithExitCode tool arguments "")) steps
  case [problem | outcome <- outcomes, Just problem <- [failed outcome]] of
    problem : _ -> note daemon each.owner "tunnel" True ("DNS could not switch " <> (if home then "to home" else "to the network") <> ": " <> problem)
    [] -> do
      writeIORef daemon.dns (if home then Just (index, each.quick.dns) else Nothing)
      note daemon each.owner "tunnel" False $
        if home
          then "DNS through home's resolver: home's last handshake " <> since
          else "DNS from the network: home's last handshake " <> since <> ", island names do not resolve until home is back"
 where
  failed = \case
    Left failure -> Just (T.pack (show failure))
    Right (ExitFailure _, _, err) -> Just (T.strip (T.pack err))
    Right (ExitSuccess, _, _) -> Nothing

watchdog :: Daemon -> IO ()
watchdog daemon = forever do
  -- Stream liveness: the app speaks to the helper while it runs, so one that has not spoken for forgetAfter seconds, with
  -- no event stream open, is gone and its neighbours are dropped. This looks at that once a minute at most.
  threadDelay (min 60 daemon.settings.forgetAfter * 1_000_000)
  now <- getMonotonicTime
  last' <- readIORef daemon.heard
  watching <- readTVarIO daemon.pushing.watchers
  when (watching == 0 && now - last' > fromIntegral daemon.settings.forgetAfter) do
    modifyMVar_ daemon.applied \case
      Just current
        | not current.trimmed
        , length current.quick.peers > 2 -> do
            let alone = keepPeers 2 current.quick
            applyQuick daemon.settings.interface current.edge (Just current.quick) alone >>= \case
              Left problem -> do
                note daemon current.owner "watchdog" True ("the neighbours could not be dropped: " <> describeApplyError problem)
                pure (Just current)
              Right () -> do
                note daemon current.owner "watchdog" False ("the app has not spoken for five minutes: keeping only home and the edge, dropping " <> T.pack (show (length current.quick.peers - 2)) <> " neighbours")
                modifyIORef' daemon.links (Map.filterWithKey (\key _ -> key `elem` fmap (.publicKey) alone.peers))
                pure (Just current{quick = alone, trimmed = True})
      other -> pure other

{- | The restore chain's one backstop (docs/reactive.md, clock 5): a tunnel that failed to start again is tried again on
the next network event (Events.changed clears the wait), and only otherwise once this many seconds later, logged.
-}
restoreBackstop :: Double
restoreBackstop = 60
