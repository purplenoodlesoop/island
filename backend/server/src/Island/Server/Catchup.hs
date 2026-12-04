module Island.Server.Catchup
  ( heard
  , catchUp
  , pairDirectly
  , movedFrom
  ) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.STM (TVar, atomically, readTVarIO, writeTVar)
import Control.Exception (throwIO)
import Control.Monad (when)
import Data.ByteString qualified as ByteString
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Island.Core.Roster (Roster (..))
import Island.Server.Env (Journal (..), trySync)
import Island.Server.HubService (HubClient (..), withHub)
import Island.Server.IslandService (IslandClient (..))
import Island.Server.Network (content, decodeNetwork)
import Island.Server.Roster (Trust, Verified (..), verifySigned)
import Island.Server.Tagged (Remote, briefly, calling)
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire

heard :: Trust -> Journal -> TVar (Maybe Verified) -> Wire.SignedRoster -> IO Bool
heard trust journal held signed = do
  current <- readTVarIO held
  if fmap ((^. #roster) . (.signed)) current == Just (signed ^. #roster)
    then pure True
    else
      verifySigned trust current signed >>= \case
        Right verified -> do
          atomically (writeTVar held (Just verified))
          journal.write ("roster version " <> T.pack (show verified.roster.version) <> " accepted")
          pure True
        Left _ -> pure False

catchUp :: Trust -> Journal -> (T.Text, Int) -> Maybe Remote -> TVar (Maybe Verified) -> IO ()
catchUp trust journal (host, port) edge held =
  trySync (withHub host port \hub -> walk \after -> (^. #rosters) <$> hub.history (defMessage & #after .~ after)) >>= \case
    Right () -> pure ()
    Left failure -> maybe (throwIO failure) (\remote -> calling remote "History" briefly \relay -> walk \after -> (^. #rosters) <$> relay.history (defMessage & #after .~ after)) edge
 where
  walk fetch = do
    current <- readTVarIO held
    batch <- fetch (maybe 0 (.roster.version) current)
    taken <- traverse (heard trust journal held) batch
    when (not (null batch) && and taken) (walk fetch)

movedFrom :: TVar (Maybe Verified) -> ByteString.ByteString -> IO ByteString.ByteString
movedFrom held current = do
  threadDelay 5_000_000
  next <- (>>= (.descriptor)) <$> readTVarIO held
  case next of
    Just bytes | fmap content (decodeNetwork bytes) /= fmap content (decodeNetwork current) -> pure bytes
    _ -> movedFrom held current

pairDirectly :: (T.Text, Int) -> Wire.PairRequest -> IO Wire.PairResponse
pairDirectly (host, port) offer = withHub host port \remote -> (^. #answer) <$> remote.pair (defMessage & #offer .~ offer)
