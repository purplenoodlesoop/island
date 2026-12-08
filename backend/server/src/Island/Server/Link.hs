module Island.Server.Link
  ( Link (..)
  , Enrolling (..)
  , keepRotating
  , keepLinked
  , rejoinEdge
  ) where

import Control.Concurrent (MVar, modifyMVar, newMVar, threadDelay, withMVar)
import Control.Concurrent.Async (concurrently_, mapConcurrently_)
import Control.Concurrent.STM (TVar, atomically, newTVarIO, readTVarIO, writeTVar)
import Control.Exception (IOException, fromException, throwIO, try)
import Control.Monad (forever, unless, void, when)
import Data.Containers.ListUtils (nubOrd)
import Data.Foldable (find, for_)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Island.Core.Dump (PeerState (..))
import Island.Core.Keys (rotated)
import Island.Core.Rejoin (rejoinIssued, rejoinProof)
import Island.Core.Sampler (aliveAt, silentAfter)
import Island.Server.Env (Clock (..), Journal (..), systemClock, trySync)
import Island.Server.IslandService (EnrolmentClient (..), IslandClient (..))
import Island.Server.Kem (decapsulate, keyPair)
import Island.Server.NetworkEvents (onNetworkEvents, onResume)
import Island.Server.Pinned (withEdge)
import Island.Server.Sampler (Listener, Sampler (..), awaitPeer, keepSampling, listen, newSampler)
import Island.Server.Tagged (Edgeward, Remote (..), briefly, calling)
import Island.Server.Wg (Wg (..), describeWgError)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire
import System.Directory (removeFile)
import System.Timeout (timeout)

data Link = Link
  { interface :: T.Text
  , edgeKey :: T.Text
  , coordinator :: T.Text
  , port :: Int
  , every :: Int
  , base :: T.Text
  , baseIsFallback :: Bool
  , pending :: Maybe FilePath
  , edgeward :: Edgeward
  , enrolment :: Maybe Enrolling
  }

data Enrolling = Enrolling
  { host :: T.Text
  , port :: Int
  , own :: T.Text
  , issued :: MVar Integer
  -- ^ The second the last rejoin was issued at, taken before it is sent, as the edge may take it though its answer is lost.
  }

data Rotating = Rotating
  { clock :: Clock
  , journal :: Journal
  , wg :: Wg
  , sampler :: Sampler
  , link :: Link
  , guard :: TVar Guard
  , turn :: MVar ()
  }

data Guard = Guard
  { switched :: Integer
  , fallbacks :: [T.Text]
  }

data Confirmation
  = Confirmed
  | Refused
  | Unanswered

confirmFor :: Integer
confirmFor = 60

keepRotating :: Clock -> Journal -> Wg -> Sampler -> Link -> IO ()
keepRotating clock journal wg sampler link = do
  started <- clock.now
  left <- maybe (pure Nothing) (fmap (either (const Nothing) (Just . T.strip)) . try @IOException . TIO.readFile) link.pending
  guard <- newTVarIO Guard{switched = started, fallbacks = foldMap pure left}
  turn <- newMVar ()
  listener <- listen sampler
  let context = Rotating{clock, journal, wg, sampler, link, guard, turn}
      rejoin = withMVar turn \_ -> rejoinEdge journal wg link
  -- A network change or a wake from sleep rejoins the edge at once: the edge sets the base key, so the link handshakes
  -- whatever was rotated, or reset by the edge's backstop, while this side could not answer.
  mapConcurrently_ id [rotating context, guarding context listener, for_ link.enrolment \_ -> concurrently_ (onNetworkEvents journal rejoin) (onResume journal rejoin)]

keepLinked :: Clock -> Journal -> Wg -> Link -> IO ()
keepLinked clock journal wg link = do
  sampler <- newSampler
  concurrently_ (keepSampling clock journal wg link.interface sampler) (keepRotating clock journal wg sampler link)

rotating :: Rotating -> IO ()
rotating context@Rotating{..} = forever do
  -- Key freshness is policy, not a way to notice anything: the link moves off its key every `every` seconds.
  threadDelay (link.every * 1_000_000)
  state <- linkState context
  now <- clock.now
  for_ state \(current, handshake) -> when (aliveAt now handshake) do
    outcome <- trySync (withMVar turn \_ -> rotateOnce context current)
    either (\failure -> journal.write ("the link to the edge was not rotated: " <> T.pack (show failure))) pure outcome

rotateOnce :: Rotating -> T.Text -> IO ()
rotateOnce context@Rotating{..} current = do
  (public, private) <- keyPair >>= either (throwIO . userError . show) pure
  response <- withRemote link "Rotate" (\remote -> remote.rotate (defMessage & #kemPublicKey .~ public))
  secret <- decapsulate private (response ^. #kemCiphertext) >>= either (throwIO . userError . show) pure
  next <- either (throwIO . userError . show) pure (rotated link.base secret)
  started <- clock.now
  for_ link.pending (`TIO.writeFile` next)
  confirmation <- confirm context (defMessage & #rotation .~ response ^. #rotation) (started + confirmFor)
  now <- clock.now
  case confirmation of
    Confirmed -> do
      install journal wg link next
      forgetPending link
      atomically (writeTVar guard Guard{switched = now, fallbacks = []})
    Refused -> forgetPending link >> journal.write "the edge refused the rotation"
    Unanswered -> do
      install journal wg link next
      atomically (writeTVar guard Guard{switched = now, fallbacks = [current]})
      journal.write "the edge never answered the confirmation; keeping the previous key as a fallback"

confirm :: Rotating -> Wire.ConfirmRequest -> Integer -> IO Confirmation
confirm Rotating{clock, journal, sampler, link} request deadline = do
  listener <- listen sampler
  let attempt = do
        outcome <- trySync (withRemote link "Confirm" (\remote -> remote.confirm request))
        case outcome of
          Right _ -> pure Confirmed
          Left failure
            | answered failure -> pure Refused
            | otherwise -> do
                now <- clock.now
                if now >= deadline
                  then pure Unanswered
                  else do
                    -- Retried when the link to the edge handshakes or moves; the one backstop is a last try at the deadline.
                    heard <- awaitPeer (deadline - now) link.edgeKey listener
                    unless heard (journal.write "the confirmation had no answer and the link to the edge no news; trying once more")
                    attempt
  attempt
 where
  answered failure = case fromException failure of
    Just (rpcFailure :: Rpc.RpcError) -> rpcFailure.status.code `notElem` [Rpc.Unavailable, Rpc.DeadlineExceeded, Rpc.Unknown, Rpc.Cancelled]
    Nothing -> False

forgetPending :: Link -> IO ()
forgetPending link = for_ link.pending (void . try @IOException . removeFile)

withRemote :: Link -> T.Text -> (IslandClient -> IO a) -> IO a
withRemote link = calling Remote{host = link.coordinator, port = link.port, base = link.base, edgeward = link.edgeward} `flip` briefly

guarding :: Rotating -> Listener -> IO ()
guarding context@Rotating{..} listener = forever do
  -- Driven by the sampler's news about the link to the edge. The one backstop: a key tried after silence has
  -- silentAfter seconds to handshake, and no transition says it did not, so the guard looks again then.
  heard <- awaitPeer silentAfter link.edgeKey listener
  state <- linkState context
  now <- clock.now
  current <- readTVarIO guard
  for_ state \(installed, handshake) ->
    if handshake > current.switched
      then unless (null current.fallbacks) (atomically (writeTVar guard current{fallbacks = []}))
      else unless (now - current.switched < silentAfter || aliveAt now handshake) do
        let candidates = filter (/= installed) (nubOrd (current.fallbacks <> [link.base | link.baseIsFallback]))
        case candidates of
          [] -> pure ()
          candidate : rest -> do
            install journal wg link candidate
            atomically (writeTVar guard Guard{switched = now, fallbacks = rest <> [installed]})
            journal.write (if heard then "the link to the edge is silent; trying another key" else "the key tried on the link to the edge never handshook; trying another")

linkState :: Rotating -> IO (Maybe (T.Text, Integer))
linkState Rotating{wg, sampler, link} = do
  keys <- wg.presharedKeys link.interface
  peers <- readTVarIO sampler.latest
  pure do
    current <- either (const Nothing) (Map.lookup link.edgeKey) keys
    peer <- find (\state -> state.publicKey == link.edgeKey) peers
    pure (current, peer.latestHandshake)

install :: Journal -> Wg -> Link -> T.Text -> IO ()
install journal wg link key = wg.setKey link.interface link.edgeKey key >>= either (journal.write . describeWgError) pure

rejoinEdge :: Journal -> Wg -> Link -> IO ()
rejoinEdge journal wg link = for_ link.enrolment \enrolling -> do
  outcome <- trySync do
    now <- systemClock.now
    issued <- modifyMVar enrolling.issued \taken -> let next = rejoinIssued now taken in pure (next, next)
    proof <- either (throwIO . userError . show) pure (rejoinProof link.base enrolling.own issued)
    -- A call deadline (docs/reactive.md, clock 6): a connection that never completes is given up, not waited on;
    -- the next network or wake event rejoins again.
    answered <- timeout 15_000_000 $ withEdge link.edgeward enrolling.host enrolling.port \transport -> do
      let remote = Rpc.client Rpc.defaultOptions{Rpc.deadline = Just (Rpc.seconds 10)} transport :: EnrolmentClient
      void (remote.rejoin (defMessage & #publicKey .~ enrolling.own & #issuedUnix .~ fromIntegral issued & #proof .~ proof))
    maybe (throwIO (userError "the edge did not answer")) pure answered
    -- Restarted, not set in place, so the link handshakes on the base key at once, whatever it sent before.
    wg.restartPeer link.interface link.edgeKey link.base >>= either (throwIO . userError . T.unpack . describeWgError) pure
  journal.write (either (("the edge was not rejoined: " <>) . T.pack . show) (const "rejoined the edge on the base key") outcome)
