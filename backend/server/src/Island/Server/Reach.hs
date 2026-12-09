module Island.Server.Reach
  ( located
  , offering
  , locate
  , choose
  , route
  ) where

import Control.Concurrent.STM (atomically, modifyTVar', readTVarIO, writeTVar)
import Control.Monad (unless, void, when)
import Data.ByteString qualified as ByteString
import Data.Containers.ListUtils (nubOrd)
import Data.Either (fromRight)
import Data.Either.Extra (eitherToMaybe)
import Data.Foldable (for_)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Time.Clock.POSIX (getPOSIXTime)
import Island.Core.Candidate (candidatesOf, chosen, introduced, ladderOf, remembered, restarted, roamed, shifted, step)
import Island.Core.Dump (Endpoint (..), renderEndpoint)
import Island.Core.Mesh (direct)
import Island.Server.Env (Clock (..), Journal (..), systemClock)
import Island.Server.HubService (HubClient (..), withHub)
import Island.Server.Kernel (localAddresses)
import Island.Server.Neighbours (Mesh (..), Tables (..), handshakes, neighbours, offers, publicOf, report)
import Island.Server.Sightings (Sighting (..), sightingsOf, verifyDirectory)
import Island.Server.Wg (Wg (..))
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire

located :: Mesh -> IO ()
located mesh = do
  offered <- offering mesh
  response <- uncurry withHub mesh.hub \remote -> remote.directory (defMessage & #candidates .~ offered & #start .~ mesh.tables.start)
  void (locate mesh (response ^. #directory))

offering :: Mesh -> IO [Wire.Candidate]
offering mesh = do
  addresses <- fromRight [] <$> localAddresses mesh.interface
  port <- eitherToMaybe <$> mesh.wg.listenPort mesh.interface
  let offered = foldMap (\at -> candidatesOf mesh.island (fromIntegral at) addresses) port
  atomically (writeTVar mesh.tables.addresses addresses)
  pure [defMessage & #host .~ candidate.host & #port .~ fromIntegral candidate.port | candidate <- offered]

locate :: Mesh -> Wire.SignedDirectory -> IO (Maybe Wire.Directory)
locate mesh signed = do
  now <- systemClock.now
  verifyDirectory mesh.signing now signed >>= \case
    Nothing -> Nothing <$ mesh.journal.write "the hub's directory did not verify"
    Just directory ->
      Just directory <$ do
        let everyone = sightingsOf mesh.island directory
            sightings = [sighting | sighting <- everyone, sighting.publicKey /= mesh.own]
            listed = Map.fromList [(sighting.publicKey, sighting.candidates) | sighting <- everyone]
            observed = Map.fromList [(sighting.publicKey, sighting.endpoint) | sighting <- everyone]
            starts = Map.fromList [(sighting.publicKey, sighting.start) | sighting <- sightings]
        before <- readTVarIO mesh.tables.candidates
        began <- readTVarIO mesh.tables.starts
        -- When a neighbour left, to the nanosecond: its next handshake may come in the same second (since).
        moment <- floor . (* 1_000_000_000) <$> getPOSIXTime
        seen <- readTVarIO mesh.tables.observed
        routed <- readTVarIO mesh.tables.routed
        kept <- readTVarIO mesh.tables.pairs
        let changed = nubOrd (shifted before listed <> roamed seen observed)
            itself = mesh.own `elem` changed
            again = restarted began starts
            met = introduced began starts
            moved = if itself then Map.keys kept else nubOrd (changed <> again)
        when itself (mesh.journal.write "the hub lists this device on another network: every neighbour through the hub until it answers here")
        atomically do
          writeTVar mesh.tables.candidates (remembered (not . null) before listed)
          writeTVar mesh.tables.observed observed
          writeTVar mesh.tables.starts (remembered (not . ByteString.null) began starts)
          modifyTVar' mesh.tables.restarts (Set.union (Set.fromList (filter (offers mesh) (again <> met))))
          modifyTVar' mesh.tables.trials (`Map.withoutKeys` Set.fromList moved)
          modifyTVar' mesh.tables.left (Map.union (Map.fromList [(peer, moment) | peer <- moved]))
          modifyTVar' mesh.tables.routed (`Set.difference` Set.fromList moved)
          writeTVar mesh.tables.taking (Map.fromList [(sighting.publicKey, sighting.endpoint) | sighting <- sightings, Map.member sighting.publicKey mesh.machines])
          modifyTVar' mesh.tables.endpoints (Map.union (Map.fromList [(sighting.publicKey, sighting.endpoint) | sighting <- sightings, Map.notMember sighting.publicKey mesh.machines]))
        for_ [peer | peer <- moved, Set.member peer routed] \peer -> do
          report mesh (mesh.wg.clearRoute mesh.interface peer)
          unless itself (mesh.journal.write (if peer `elem` changed then "the hub lists " <> peer <> " on another network: through the hub until it answers there" else "the hub lists " <> peer <> " as started again: through the hub until it answers"))

choose :: Mesh -> IO ()
choose mesh = do
  wanted <- neighbours mesh
  kept <- readTVarIO mesh.tables.pairs
  own <- readTVarIO mesh.tables.addresses
  local <- readTVarIO mesh.tables.candidates
  seen <- since mesh
  now <- systemClock.now
  for_ (Map.keys (Map.restrictKeys wanted (Map.keysSet kept))) \peer -> do
    public <- publicOf mesh peer
    before <- Map.lookup peer <$> readTVarIO mesh.tables.trials
    let after = step now (sum (lookup peer seen)) (ladderOf own public (Map.findWithDefault [] peer local)) before
    atomically (modifyTVar' mesh.tables.trials (Map.alter (const after) peer))
    for_ after \trial -> when (fmap chosen before /= Just (chosen trial)) do
      for_ (Map.lookup peer kept) \psk -> do
        report mesh (mesh.wg.removePeer mesh.interface peer)
        report mesh (mesh.wg.setKey mesh.interface peer psk)
      report mesh (mesh.wg.setEndpoint mesh.interface peer (chosen trial) (Just 5))
      mesh.journal.write ("trying " <> peer <> " at " <> renderEndpoint (chosen trial))

route :: Mesh -> IO ()
route mesh = do
  wanted <- neighbours mesh
  kept <- readTVarIO mesh.tables.pairs
  let known = Map.restrictKeys wanted (Map.keysSet kept)
  seen <- since mesh
  now <- systemClock.now
  let fresh = direct now [(key, handshake) | (key, handshake) <- seen, Map.member key known]
  current <- readTVarIO mesh.tables.routed
  for_ (Map.toList known) \(key, address) -> do
    let should = Set.member key fresh
    unless (should == Set.member key current) do
      report mesh (if should then mesh.wg.setRoute mesh.interface key address else mesh.wg.clearRoute mesh.interface key)
      mesh.journal.write ((if should then "direct to " else "through the hub to ") <> address)
  atomically (writeTVar mesh.tables.routed fresh)

since :: Mesh -> IO [(T.Text, Integer)]
since mesh = do
  seen <- handshakes mesh
  left <- readTVarIO mesh.tables.left
  -- A handshake counts only if it came after the neighbour left (in nanoseconds). One in that very second is told apart
  -- by the kernel's nanoseconds: a neighbour that starts again often handshakes within it, and its next handshake would
  -- come only at the two-minute rekey.
  let after peer handshake = case Map.lookup peer left of
        Nothing -> pure True
        Just at
          | handshake * 1_000_000_000 > at -> pure True
          | (handshake + 1) * 1_000_000_000 <= at -> pure False
          | otherwise -> any (> at) <$> mesh.wg.handshakeAt mesh.interface peer
  traverse (\(peer, handshake) -> (\counted -> (peer, if counted then handshake else 0)) <$> after peer handshake) seen
