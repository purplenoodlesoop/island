module Island.Server.NetworkEvents
  ( onNetworkEvents
  , onRouteEvents
  , onInterfaceEvents
  , onResume
  ) where

import Control.Concurrent (threadDelay)
import Control.Exception (IOException, bracket, try)
import Control.Monad (forever, void)
import Data.Bits ((.|.))
import Data.ByteString qualified as ByteString
import Data.Containers.ListUtils (nubOrd)
import Data.Either (fromRight)
import Data.Foldable (fold, for_)
import Data.Maybe (mapMaybe)
import Data.Text qualified as T
import Data.Word (Word16, Word32)
import Island.Core.Netlink (Message (..), ackFlag, decodeMessages, encodeMessage, requestFlag, touched)
import Island.Server.Env (Journal (..))
import Island.Server.Tunneld.Wake (onResume)
import Network.Socket (Socket, SocketOption (..), close, setSocketOption, socket, pattern GeneralFamily, pattern Raw)
import Network.Socket.ByteString (recv, sendAll)
import System.Timeout (timeout)

linkGroup, ipv4AddressGroup, ipv4RouteGroup, ipv6AddressGroup, ipv6RouteGroup :: Int
linkGroup = 1
ipv4AddressGroup = 5
ipv4RouteGroup = 7
ipv6AddressGroup = 9
ipv6RouteGroup = 11

addMembership :: SocketOption
addMembership = SockOpt 270 1

noop :: Word16
noop = 1

settleFor :: Int
settleFor = 1_000_000

onNetworkEvents :: Journal -> IO () -> IO ()
onNetworkEvents journal react = onEvents journal [linkGroup, ipv4AddressGroup, ipv6AddressGroup] (const react)

onRouteEvents :: Journal -> IO () -> IO ()
onRouteEvents journal react = onEvents journal [ipv4AddressGroup, ipv4RouteGroup, ipv6AddressGroup, ipv6RouteGroup] (const react)

onInterfaceEvents :: Journal -> ([Word32] -> IO ()) -> IO ()
onInterfaceEvents journal = onEvents journal [linkGroup, ipv4AddressGroup, ipv6AddressGroup]

onEvents :: Journal -> [Int] -> ([Word32] -> IO ()) -> IO ()
onEvents journal groups react = do
  outcome <- try @IOException $ bracket (socket (GeneralFamily 16) Raw 0) close \events -> do
    for_ groups (setSocketOption events addMembership)
    sendAll events (encodeMessage Message{kind = noop, flags = requestFlag .|. ackFlag, sequence = 1, port = 0, payload = mempty})
    void (recv events 65536)
    forever do
      first <- fold <$> try @IOException (recv events 65536)
      rest <- settled events
      react (nubOrd (mapMaybe touched (foldMap (fromRight [] . decodeMessages) (first : rest))))
  for_ (either Just (const Nothing) outcome) \failure -> do
    journal.write ("network events are not watched: " <> T.pack (show failure))
    forever (threadDelay maxBound)

settled :: Socket -> IO [ByteString.ByteString]
settled events =
  timeout settleFor (try @IOException (recv events 65536)) >>= \case
    Just (Right bytes) -> (bytes :) <$> settled events
    Just (Left _) -> settled events
    Nothing -> pure []
