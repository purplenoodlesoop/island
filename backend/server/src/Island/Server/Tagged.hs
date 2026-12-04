module Island.Server.Tagged
  ( Remote (..)
  , Edgeward (..)
  , calling
  , briefly
  ) where

import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Island.Core.Keys (callHeader, callValue)
import Island.Server.Env (Clock (..), systemClock)
import Island.Server.IslandService (IslandClient (..))
import Island.Server.Pinned (Edgeward (..), withEdge)
import Peculiar.Rpc qualified as Rpc

data Remote = Remote
  { host :: T.Text
  , port :: Int
  , base :: T.Text
  , edgeward :: Edgeward
  }

calling :: Remote -> T.Text -> Maybe Rpc.Timeout -> (IslandClient -> IO a) -> IO a
calling remote method deadline call = do
  now <- systemClock.now
  let path = "/island.v1.Island/" <> method
      metadata = foldMap (Rpc.header callHeader) (callValue remote.base (TE.encodeUtf8 path) now)
  withEdge remote.edgeward remote.host remote.port (call . Rpc.client Rpc.defaultOptions{Rpc.deadline = deadline, Rpc.requestMetadata = metadata, Rpc.receiveLimit = Just 1_048_576})

briefly :: Maybe Rpc.Timeout
briefly = Just (Rpc.seconds 15)
