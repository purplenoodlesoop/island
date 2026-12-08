module Island.Server.NetworkEvents
  ( onNetworkEvents
  , onRouteEvents
  , onInterfaceEvents
  , onResume
  ) where

import Control.Concurrent (threadDelay)
import Control.Exception (IOException, bracket, try)
import Control.Monad (forever, unless, void)
import Data.Bits ((.|.))
import Data.ByteString qualified as ByteString
import Data.Containers.ListUtils (nubOrd)
import Data.Either (fromRight)
import Data.Foldable (fold, for_)
import Data.IORef (atomicModifyIORef', newIORef)
import Data.Maybe (mapMaybe)
import Data.Text qualified as T
import Data.Word (Word16, Word32)
import Island.Core.Netlink (Facts, Message (..), ackFlag, decodeMessages, dumpFlags, encodeMessage, learnFacts, noFacts, requestFlag, touched)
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

noop, done, failed, getLink, getAddress :: Word16
noop = 1
failed = 2
done = 3
getLink = 18
getAddress = 22

{- | Settling a burst into one reaction (docs/reactive.md, clock 6): a network change arrives as several messages within
a moment, and the chain should run once for all of them, not once each.
-}
settleFor :: Int
settleFor = 1_000_000

{- | Reacts to a real change of the network only: an interface coming, going, up or down, an address added or removed,
or one becoming usable or unusable. The facts are read once first, so what netlink repeats afterwards (the address
an IPv6 router advertisement refreshes, a link's statistics) changes nothing and wakes no one.
-}
onNetworkEvents :: Journal -> IO () -> IO ()
onNetworkEvents journal react = onInterfaceEvents journal (const react)

-- | onNetworkEvents, told which interfaces the change touched.
onInterfaceEvents :: Journal -> ([Word32] -> IO ()) -> IO ()
onInterfaceEvents journal react =
  -- Subscribed before the facts are read, so no change falls between the two; one read twice changes nothing.
  onEvents journal [linkGroup, ipv4AddressGroup, ipv6AddressGroup] \subscribed -> do
    known <- newIORef . fromRight noFacts =<< try @IOException seedFacts
    subscribed \messages -> do
      changed <- atomicModifyIORef' known (`learnAll` messages)
      unless (null changed) (react (nubOrd (mapMaybe touched changed)))

-- | Learns each message in turn, and returns those that changed a fact.
learnAll :: Facts -> [Message] -> (Facts, [Message])
learnAll facts = foldl' step (facts, [])
 where
  step (now, changed) message = case learnFacts now message of
    (after, True) -> (after, changed <> [message])
    (after, False) -> (after, changed)

seedFacts :: IO Facts
seedFacts = bracket (socket (GeneralFamily 16) Raw 0) close \asking -> do
  links <- dumped asking getLink 16 noFacts
  dumped asking getAddress 8 links

-- | One dump, read to its end: interfaces or addresses as they are now.
dumped :: Socket -> Word16 -> Int -> Facts -> IO Facts
dumped asking kind header facts = do
  sendAll asking (encodeMessage Message{kind, flags = requestFlag .|. dumpFlags, sequence = 2, port = 0, payload = ByteString.replicate header 0})
  let reading known = do
        messages <- fromRight [] . decodeMessages <$> recv asking 65536
        let learned = fst (learnAll known messages)
        if null messages || any (\message -> message.kind == done || message.kind == failed) messages then pure learned else reading learned
  reading facts

onRouteEvents :: Journal -> IO () -> IO ()
onRouteEvents journal react = onEvents journal [ipv4AddressGroup, ipv4RouteGroup, ipv6AddressGroup, ipv6RouteGroup] \subscribed -> subscribed (const react)

-- | Subscribes to the groups, then hands the caller a way to receive each settled burst of messages.
onEvents :: Journal -> [Int] -> ((([Message] -> IO ()) -> IO ()) -> IO ()) -> IO ()
onEvents journal groups start = do
  outcome <- try @IOException $ bracket (socket (GeneralFamily 16) Raw 0) close \events -> do
    for_ groups (setSocketOption events addMembership)
    sendAll events (encodeMessage Message{kind = noop, flags = requestFlag .|. ackFlag, sequence = 1, port = 0, payload = mempty})
    void (recv events 65536)
    start \react -> forever do
      first <- fold <$> try @IOException (recv events 65536)
      rest <- settled events
      react (foldMap (fromRight [] . decodeMessages) (first : rest))
  for_ (either Just (const Nothing) outcome) \failure -> do
    journal.write ("network events are not watched: " <> T.pack (show failure))
    forever (threadDelay maxBound)

settled :: Socket -> IO [ByteString.ByteString]
settled events =
  timeout settleFor (try @IOException (recv events 65536)) >>= \case
    Just (Right bytes) -> (bytes :) <$> settled events
    Just (Left _) -> settled events
    Nothing -> pure []
