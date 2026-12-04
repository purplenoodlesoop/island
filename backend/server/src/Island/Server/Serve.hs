module Island.Server.Serve
  ( runCoordinator
  , limited
  , stopSignal
  , running
  ) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (mapConcurrently_, race_)
import Control.Concurrent.MVar (MVar, newEmptyMVar, readMVar, tryPutMVar)
import Control.Exception (IOException, try)
import Control.Monad (forever, void, (<=<), (>=>))
import Data.ByteString qualified as ByteString
import Data.Either.Extra (eitherToMaybe)
import Data.Foldable (for_)
import Data.ProtoLens (decodeMessage)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Island.Server.Admin (makeKem)
import Island.Server.Certificate (ensureCertificate)
import Island.Server.Config (Coordinator (..), Enrolment (..), Machine (..))
import Island.Server.Coordinator (enrolment, island)
import Island.Server.Edge (Capabilities (..), healMembers, newEdge, reconcileEdge, watchSightings)
import Island.Server.Env (Journal (..), stderrJournal, systemClock)
import Island.Server.Kem (decapsulationFrom)
import Island.Server.Kernel (netlinkWg)
import Island.Server.Random (systemRandom)
import Island.Server.Roster (checkTrust, decodeSigned)
import Island.Server.Served (announceOffer, checkServed)
import Island.Server.Store (Store (..), openStore)
import Island.Server.Tunnel (bringUp, describeTunnelError, routeSubnet)
import Peculiar.Rpc qualified as Rpc
import System.Exit (exitFailure)
import System.FilePath ((</>))
import System.Posix.Signals (Handler (..), installHandler, sigINT, sigTERM)

stopSignal :: IO (MVar ())
stopSignal = do
  stop <- newEmptyMVar
  for_ [sigTERM, sigINT] \signal -> installHandler signal (CatchOnce (void (tryPutMVar stop ()))) Nothing
  pure stop

running :: MVar () -> [IO ()] -> [IO ()] -> IO ()
running stop servers loops = mapConcurrently_ id (race_ (readMVar stop) (mapConcurrently_ id loops) : servers)

limited :: MVar () -> Rpc.Settings -> Rpc.Settings
limited stop settings =
  settings
    { Rpc.stopWhen = readMVar stop
    , Rpc.grace = Rpc.seconds 5
    , Rpc.calls = Rpc.defaultCalls{Rpc.receiveLimit = Just 262144, Rpc.headerLimit = Just 16384, Rpc.revealErrors = False}
    , Rpc.maxConnections = Just 256
    , Rpc.idleTimeout = Just (Rpc.seconds 300)
    }

readKey :: FilePath -> IO (Maybe T.Text)
readKey path = either (const Nothing) (Just . T.strip) <$> try @IOException (TIO.readFile path)

runCoordinator :: Coordinator -> IO ()
runCoordinator config = do
  either (\problem -> stderrJournal.write problem >> exitFailure) pure (checkTrust config.lockKeys config.recoveryKey config.rosterDigest)
  let failing problem = stderrJournal.write problem >> exitFailure
  for_ config.tunnel (bringUp config.interface >=> either (failing . describeTunnelError) pure)
  routeSubnet config.interface config.hub.address config.prefix >>= either (failing . describeTunnelError) pure
  makeKem config.enrolmentKem
  checkServed config >>= either failing stderrJournal.write
  for_ ((,) <$> config.enrolment.certificate <*> config.enrolment.key) \(certificate, key) ->
    ensureCertificate certificate key >>= either (failing . ("the enrolment certificate could not be made: " <>) . T.pack . show) (stderrJournal.write . ("the enrolment certificate's SHA-256 is " <>))
  stop <- stopSignal
  store <- openStore config.database
  hubBase <- maybe (pure Nothing) readKey config.hubKeyFile
  current <- (>>= (decodeSigned <=< eitherToMaybe . decodeMessage)) <$> store.latestRoster
  kem <- maybe (stderrJournal.write "the enrolment ML-KEM key is missing" >> exitFailure) pure . (decapsulationFrom <=< eitherToMaybe) =<< try @IOException (ByteString.readFile (config.enrolmentKem </> "kem.key"))
  edge <- newEdge config Capabilities{clock = systemClock, journal = stderrJournal, wg = netlinkWg, store, random = systemRandom, hubBase, current, kem}
  tls <- case (config.enrolment.certificate, config.enrolment.key) of
    (Just certificate, Just key) -> Rpc.tlsFromFiles certificate key >>= either (\reason -> stderrJournal.write ("tls: " <> T.pack (show reason)) >> exitFailure) (pure . Just)
    _ -> pure Nothing
  let serving host port tlsSettings =
        Rpc.serveEndpoints (limited stop Rpc.defaultSettings{Rpc.host = host, Rpc.port = port, Rpc.tls = tlsSettings})
      adminSocket = Rpc.serveEndpoints (limited stop Rpc.defaultSettings{Rpc.unixSocket = Just config.adminSocket})
  reconcileEdge edge
  announceOffer edge
  running
    stop
    [ serving config.edge.address config.listen tls [Rpc.endpoint (island edge)]
    , serving config.edge.address config.agentListen Nothing [Rpc.endpoint (island edge)]
    , adminSocket [Rpc.endpoint (island edge)]
    , serving config.enrolment.host config.enrolment.port tls [Rpc.endpoint (enrolment edge)]
    ]
    [ watchSightings edge
    , forever (threadDelay 30_000_000 >> reconcileEdge edge >> healMembers edge)
    ]
