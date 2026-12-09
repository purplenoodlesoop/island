module Island.Server.Hub
  ( Hub (..)
  , admittedOf
  , applyMembers
  , openAuthority
  , sampledPeers
  , awaitEdge
  , readDrain
  , keepReadingDrain
  , publishInputs
  ) where

import Control.Concurrent (MVar, threadDelay)
import Control.Concurrent.STM (STM, TVar, atomically, readTVar, readTVarIO, writeTVar)
import Control.Monad (forever, unless, when, (>=>))
import Data.ByteString qualified as ByteString
import Data.Either (rights)
import Data.Foldable (for_)
import Data.Map.Strict qualified as Map
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Word (Word64)
import Island.Core.Drain (membersText)
import Island.Core.Dump (Endpoint, PeerState (..))
import Island.Core.Peers (Wanted (..))
import Island.Core.Roster (Admitted (..), Roster (..), admissible)
import Island.Server.Config (Agent (..), AgentDrain (..), Machine (..))
import Island.Server.DrainFiles (drainPublic, watchDrain)
import Island.Server.Env (Clock (..), Journal (..), systemClock)
import Island.Server.Lock (LockPrivate)
import Island.Server.Pairs (publicFile, updatePairs)
import Island.Server.Random (Random (..), systemRandom)
import Island.Server.Roster (Trust (..), Verified (..))
import Island.Server.Sampler (Sampler (..), awaitPeer, listen)
import Island.Server.SshAuthority (Authority, openAuthority)
import Island.Server.Tagged (Remote)
import Island.Server.Wg (Wg (..), describeWgError)
import Lens.Family2 ((^.))
import Proto.Island.V1.Island qualified as Wire

data Hub = Hub
  { config :: Agent
  , journal :: Journal
  , wg :: Wg
  , own :: T.Text
  , trust :: Trust
  , answered :: TVar (Set.Set ByteString.ByteString)
  , pairs :: TVar (Map.Map T.Text T.Text)
  , members :: TVar [Admitted]
  , remote :: Remote
  , applied :: TVar (Maybe ([Admitted], Integer))
  , accepting :: MVar ()
  , publicEndpoint :: TVar (Maybe (T.Text, Int))
  , signing :: LockPrivate
  , pending :: TVar (Map.Map T.Text (T.Text, Integer, T.Text))
  , baselines :: TVar (Map.Map T.Text Integer)
  {- ^ For each pending key, its peer's handshake in nanoseconds read right after the key was set (Answer.switchTo).
  Held in memory: a key pending from before a restart is followed only in a later second.
  -}
  , confirmed :: TVar (Map.Map T.Text T.Text)
  , pairLock :: MVar ()
  , started :: Integer
  , candidates :: TVar (Map.Map T.Text ([Endpoint], ByteString.ByteString, Integer))
  , authority :: Authority
  , drainKeys :: TVar (Maybe (ByteString.ByteString, ByteString.ByteString))
  , sampler :: Sampler
  , asking :: TVar (Maybe T.Text)
  }

admittedOf :: Hub -> Wire.WatchPeersResponse -> [Admitted]
admittedOf hub message =
  [ admitted
  | peer <- message ^. #peers
  , let admitted = Admitted{name = peer ^. #name, publicKey = peer ^. #publicKey, address = peer ^. #address, approvedBy = mempty}
  , Right _ <- [admissible hub.trust.policy admitted]
  ]

applyMembers :: Hub -> [Admitted] -> IO ()
applyMembers hub members = do
  now <- systemClock.now
  due <- atomically do
    last' <- readTVar hub.applied
    let fresh = case last' of
          Just (before, at) -> before == members && now - at < 300
          Nothing -> False
    unless fresh (writeTVar hub.applied (Just (members, now)) >> writeTVar hub.members members)
    pure (not fresh)
  when due (reconcile hub members)

reconcile :: Hub -> [Admitted] -> IO ()
reconcile hub members = do
  kept <- readTVarIO hub.pairs
  let interface = hub.config.interface
      report = either (hub.journal.write . describeWgError) pure
      fixed = Set.fromList (fmap (.publicKey) hub.config.machines)
      wanted = Set.fromList (fmap (.publicKey) members)
  hub.wg.peers interface >>= \case
    Left failure -> hub.journal.write (describeWgError failure)
    Right states -> do
      let present = Set.fromList (fmap (.publicKey) states)
      for_ members \member ->
        if Set.member member.publicKey present
          then hub.wg.setRoute interface member.publicKey member.address >>= report
          else do
            key <- maybe systemRandom.throwaway pure (Map.lookup member.publicKey kept)
            hub.wg.setPeer interface Wanted{publicKey = member.publicKey, address = member.address, presharedKey = key} >>= report
      for_ [state.publicKey | state <- states, Set.notMember state.publicKey fixed, Set.notMember state.publicKey wanted] (hub.wg.removePeer interface >=> report)
      when (any (`Set.notMember` wanted) (Map.keys kept)) (updatePairs hub.pairLock hub.config.state "pairs" hub.pairs (Map.filterWithKey (\key _ -> Set.member key wanted)))
  publicFile hub.config.names (T.unlines [member.address <> " " <> name <> "." <> hub.config.domain | member <- members, name <- rights [admissible hub.trust.policy member]])
  for_ hub.config.drain \drain -> publicFile drain.members (membersText [(member.publicKey, name) | member <- members, name <- rights [admissible hub.trust.policy member]])
  hub.journal.write ("the hub holds " <> T.pack (show (length members)) <> " members")

sampledPeers :: Hub -> IO [PeerState]
sampledPeers hub = readTVarIO hub.sampler.latest

awaitEdge :: Hub -> Integer -> Integer -> IO Bool
awaitEdge hub since seconds = do
  listener <- listen hub.sampler
  peers <- sampledPeers hub
  if any (\peer -> peer.publicKey == hub.config.edge.publicKey && peer.latestHandshake >= since) peers
    then pure True
    else awaitPeer seconds hub.config.edge.publicKey listener

readDrain :: IO (Maybe (ByteString.ByteString, ByteString.ByteString)) -> TVar (Maybe (ByteString.ByteString, ByteString.ByteString)) -> IO ()
readDrain drain held = drain >>= \drained -> atomically (readTVar held >>= \before -> when (before /= drained) (writeTVar held drained))

keepReadingDrain :: Hub -> IO ()
keepReadingDrain hub = case hub.config.drain of
  Nothing -> readDrain (pure Nothing) hub.drainKeys >> forever (threadDelay maxBound)
  -- The drain's key files are read when inotify says they changed, not on a clock.
  Just drain -> watchDrain drain.keys (readDrain (drainPublic drain.keys) hub.drainKeys)

publishInputs :: TVar [Admitted] -> TVar (Maybe Verified) -> TVar (Maybe (T.Text, Int)) -> TVar (Maybe (ByteString.ByteString, ByteString.ByteString)) -> STM ([Admitted], Maybe Word64, Maybe (T.Text, Int), Maybe (ByteString.ByteString, ByteString.ByteString))
publishInputs members current endpoint drain = (,,,) <$> readTVar members <*> (fmap (.roster.version) <$> readTVar current) <*> readTVar endpoint <*> readTVar drain
