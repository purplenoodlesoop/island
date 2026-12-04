module Island.Server.Link
  ( Link (..)
  , keepRotating
  , staleAfter
  ) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (concurrently_)
import Control.Concurrent.STM (TVar, atomically, newTVarIO, readTVarIO, writeTVar)
import Control.Exception (IOException, fromException, throwIO, try)
import Control.Monad (forever, unless, void)
import Data.Containers.ListUtils (nubOrd)
import Data.Foldable (find, for_)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Island.Core.Dump (PeerState (..))
import Island.Core.Keys (rotated)
import Island.Server.Env (Clock (..), Journal (..), trySync)
import Island.Server.IslandService (IslandClient (..))
import Island.Server.Kem (decapsulate, keyPair)
import Island.Server.Tagged (Edgeward, Remote (..), briefly, calling)
import Island.Server.Wg (Wg (..), describeWgError)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire
import System.Directory (removeFile)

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
  }

data Rotating = Rotating
  { clock :: Clock
  , journal :: Journal
  , wg :: Wg
  , link :: Link
  , guard :: TVar Guard
  }

data Guard = Guard
  { switched :: Integer
  , fallbacks :: [T.Text]
  }

data Confirmation
  = Confirmed
  | Refused
  | Unanswered

staleAfter :: Integer
staleAfter = 200

confirmFor :: Integer
confirmFor = 60

keepRotating :: Clock -> Journal -> Wg -> Link -> IO ()
keepRotating clock journal wg link = do
  started <- clock.now
  left <- maybe (pure Nothing) (fmap (either (const Nothing) (Just . T.strip)) . try @IOException . TIO.readFile) link.pending
  guard <- newTVarIO Guard{switched = started, fallbacks = foldMap pure left}
  let context = Rotating{clock, journal, wg, link, guard}
  concurrently_ (rotating context) (guarding context)

rotating :: Rotating -> IO ()
rotating context@Rotating{..} = forever do
  threadDelay (link.every * 1_000_000)
  state <- linkState wg link
  now <- clock.now
  for_ state \(current, handshake) -> unless (now - handshake >= staleAfter) do
    outcome <- trySync (rotateOnce context current)
    either (\failure -> journal.write ("the link to the edge was not rotated: " <> T.pack (show failure))) pure outcome

rotateOnce :: Rotating -> T.Text -> IO ()
rotateOnce Rotating{..} current = do
  (public, private) <- keyPair >>= either (throwIO . userError . show) pure
  response <- withRemote link "Rotate" (\remote -> remote.rotate (defMessage & #kemPublicKey .~ public))
  secret <- decapsulate private (response ^. #kemCiphertext) >>= either (throwIO . userError . show) pure
  next <- either (throwIO . userError . show) pure (rotated link.base secret)
  started <- clock.now
  for_ link.pending (`TIO.writeFile` next)
  confirmation <- confirm clock link (defMessage & #rotation .~ response ^. #rotation) (started + confirmFor)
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

confirm :: Clock -> Link -> Wire.ConfirmRequest -> Integer -> IO Confirmation
confirm clock link request deadline = do
  outcome <- trySync (withRemote link "Confirm" (\remote -> remote.confirm request))
  case outcome of
    Right _ -> pure Confirmed
    Left failure
      | answered failure -> pure Refused
      | otherwise -> do
          now <- clock.now
          if now >= deadline then pure Unanswered else threadDelay 3_000_000 >> confirm clock link request deadline
 where
  answered failure = case fromException failure of
    Just (rpcFailure :: Rpc.RpcError) -> rpcFailure.status.code `notElem` [Rpc.Unavailable, Rpc.DeadlineExceeded, Rpc.Unknown, Rpc.Cancelled]
    Nothing -> False

forgetPending :: Link -> IO ()
forgetPending link = for_ link.pending (void . try @IOException . removeFile)

withRemote :: Link -> T.Text -> (IslandClient -> IO a) -> IO a
withRemote link = calling Remote{host = link.coordinator, port = link.port, base = link.base, edgeward = link.edgeward} `flip` briefly

guarding :: Rotating -> IO ()
guarding Rotating{..} = forever do
  threadDelay 5_000_000
  state <- linkState wg link
  now <- clock.now
  current <- readTVarIO guard
  for_ state \(installed, handshake) ->
    if handshake > current.switched
      then unless (null current.fallbacks) (atomically (writeTVar guard current{fallbacks = []}))
      else unless (now - current.switched < staleAfter || now - handshake < staleAfter) do
        let candidates = filter (/= installed) (nubOrd (current.fallbacks <> [link.base | link.baseIsFallback]))
        case candidates of
          [] -> pure ()
          candidate : rest -> do
            install journal wg link candidate
            atomically (writeTVar guard Guard{switched = now, fallbacks = rest <> [installed]})
            journal.write "the link to the edge is silent; trying another key"

linkState :: Wg -> Link -> IO (Maybe (T.Text, Integer))
linkState wg link = do
  keys <- wg.presharedKeys link.interface
  peers <- wg.peers link.interface
  pure do
    current <- either (const Nothing) (Map.lookup link.edgeKey) keys
    peer <- either (const Nothing) (find (\state -> state.publicKey == link.edgeKey)) peers
    pure (current, peer.latestHandshake)

install :: Journal -> Wg -> Link -> T.Text -> IO ()
install journal wg link key = wg.setKey link.interface link.edgeKey key >>= either (journal.write . describeWgError) pure
