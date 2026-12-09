module Island.Server.Agent
  ( runAgent
  ) where

import Control.Concurrent (newMVar)
import Control.Concurrent.STM (newTVarIO, readTVarIO)
import Control.Exception (IOException, try)
import Control.Monad (when)
import Data.ByteString qualified as ByteString
import Data.Map.Strict qualified as Map
import Data.ProtoLens (decodeMessage)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Island.Core.Roster (Roster (..))
import Island.Server.Answer (keepRollingBack)
import Island.Server.Config (Agent (..), Machine (..))
import Island.Server.Delivery (delivery, watching)
import Island.Server.Directory (keepLearning, keepPublishing, signingKey)
import Island.Server.Env (Clock (..), Journal (..), systemClock)
import Island.Server.History (keepHistory)
import Island.Server.Hub (Hub (..), applyMembers, keepReadingDrain, openAuthority)
import Island.Server.Link (Link (..), keepRotating)
import Island.Server.Pairs (loadKept, loadPending)
import Island.Server.Roster (Verified (..), checkTrust, decodeSigned)
import Island.Server.Sampler (keepSampling, newSampler, untilKeyed)
import Island.Server.Serve (limited, running, stopSignal)
import Island.Server.Tagged (Edgeward (..), Remote (..))
import Island.Server.Trust (hubTrust)
import Island.Server.Wg (Wg (..))
import Peculiar.Rpc qualified as Rpc
import System.Exit (exitFailure)
import System.FilePath ((</>))

runAgent :: Agent -> Journal -> Wg -> IO ()
runAgent config journal wg = do
  either (\problem -> journal.write problem >> exitFailure) pure (checkTrust config.lockKeys config.recoveryKey config.rosterDigest)
  stop <- stopSignal
  own <- untilKeyed journal wg config.interface
  stored <- try @IOException (ByteString.readFile (config.state </> "roster"))
  current <- newTVarIO (either (const Nothing) (either (const Nothing) decodeSigned . decodeMessage) stored)
  answered <- newTVarIO Set.empty
  (_, signing) <- signingKey config.directoryKey (config.state </> "signing") >>= either (\problem -> journal.write problem >> exitFailure) pure
  pairs <- loadKept config.state config.keys "pairs" >>= newTVarIO
  confirmed <- loadKept config.state config.keys "confirmed" >>= newTVarIO
  members <- newTVarIO []
  applied <- newTVarIO Nothing
  accepting <- newMVar ()
  pairLock <- newMVar ()
  publicEndpoint <- newTVarIO Nothing
  candidates <- newTVarIO Map.empty
  sampler <- newSampler
  asking <- newTVarIO (Just "the agent started")
  drainKeys <- newTVarIO Nothing
  started <- systemClock.now
  known <- readTVarIO confirmed
  pending <- loadPending config.state >>= newTVarIO . Map.mapMaybeWithKey (resumed known)
  baselines <- newTVarIO Map.empty
  authority <- openAuthority journal (config.state </> "ssh")
  base <- maybe (pure "") (fmap (either (const "") T.strip) . try @IOException . TIO.readFile) config.edgeKeyFile
  let remote = Remote{host = config.coordinator, port = config.port, base, edgeward = Clear}
      hub = Hub{config, journal, wg, own, trust = hubTrust config own, answered, pairs, members, remote, applied, accepting, publicEndpoint, signing, pending, baselines, confirmed, pairLock, started, candidates, authority, drainKeys, sampler, asking}
      link =
        Link
          { interface = config.interface
          , edgeKey = config.edge.publicKey
          , coordinator = config.coordinator
          , port = config.port
          , every = config.rotateEvery
          , base
          , baseIsFallback = True
          , pending = Just (config.state </> "edge-pending")
          , edgeward = Clear
          , enrolment = Nothing
          }
  readTVarIO current >>= mapM_ (\held -> keepHistory hub held >> applyMembers hub held.roster.members)
  when (T.null base) (journal.write "the edge's pre-shared key file is not readable: the coordinator will refuse the hub")
  running
    stop
    [Rpc.serveEndpoints (limited stop Rpc.defaultSettings{Rpc.host = config.hubAddress, Rpc.port = config.deliver}) [Rpc.endpoint (delivery hub current)]]
    [ keepSampling systemClock journal wg config.interface sampler
    , watching hub current
    , keepRotating systemClock journal wg sampler link
    , keepReadingDrain hub
    , keepPublishing hub current
    , keepLearning hub
    , keepRollingBack hub
    ]

resumed :: Map.Map T.Text T.Text -> T.Text -> (T.Text, Integer, T.Text) -> Maybe (T.Text, Integer, T.Text)
resumed confirmed peer held@(_, _, expected)
  | Map.lookup peer confirmed == Just expected = Nothing
  | otherwise = Just held
