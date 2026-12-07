module Island.Server.Cli.Agent
  ( main
  ) where

import Control.Monad ((>=>))
import Data.Aeson (encode)
import Data.Foldable (for_)
import Data.Text qualified as T
import Island.Server.Agent (runAgent)
import Island.Server.Cli.Options (Pins (..), TunnelFlags, buildMachines, buildTunnel, installing, loaded, lockKeysOf, machineFlags, pinFlags, placementFlag, tunnelFlags)
import Island.Server.Config (Agent (..), Machine (..), Range (..), Tunnel (..))
import Island.Server.Drain (runDrain)
import Island.Server.Env (Journal (..), stderrJournal)
import Island.Server.Install (Placement, Unit (..), installUnit, required)
import Island.Server.Kernel (netlinkWg)
import Island.Server.Tunnel (bringUp, describeTunnelError)
import Options.Applicative
import System.Exit (exitFailure)

data Installing = Installing
  { interface :: T.Text
  , coordinator :: Maybe T.Text
  , port :: Int
  , deliver :: Int
  , machines :: [T.Text]
  , hubAddress :: Maybe T.Text
  , domain :: T.Text
  , rotateEvery :: Int
  , edgePresharedKeyFile :: Maybe FilePath
  , poolFirst :: Maybe T.Text
  , poolLast :: Maybe T.Text
  , edgeAddress :: Maybe T.Text
  , edgeKey :: Maybe T.Text
  , pins :: Pins
  , publicAddressSources :: [T.Text]
  , hubPort :: Int
  , directoryKey :: Maybe T.Text
  , tunnel :: TunnelFlags
  , placement :: Placement
  }

data Command
  = Run FilePath
  | Drain FilePath
  | Install Installing

main :: IO ()
main = execParser (info (commands <**> helper) (progDesc "island-agent: keep the hub's WireGuard peers equal to the island's members")) >>= run

commands :: Parser Command
commands =
  hsubparser
    ( command "run" (info (Run <$> strArgument (metavar "CONFIG")) (progDesc "Run the agent on the hub"))
        <> command "drain" (info (Drain <$> strArgument (metavar "CONFIG")) (progDesc "Take members' sealed logs and hand them to the log store"))
        <> command "install" (info (Install <$> installing') (progDesc "Write the configuration and a hardened systemd unit, then start it"))
    )
 where
  maybeText name description = optional (strOption (long name <> help description))
  installing' =
    Installing
      <$> strOption (long "interface" <> value "island")
      <*> maybeText "coordinator" "The edge's island address"
      <*> option auto (long "port" <> value 7401 <> help "The coordinator's plaintext port for the agent")
      <*> option auto (long "deliver" <> value 740 <> help "Where members deliver rosters to the hub")
      <*> machineFlags
      <*> maybeText "hub-address" "This machine's island address"
      <*> strOption (long "domain" <> value "island")
      <*> option auto (long "rotate-every" <> value 120)
      <*> optional (strOption (long "edge-psk-file" <> help "The pre-shared key of the edge's peer"))
      <*> maybeText "pool-first" "The first address the coordinator gives members"
      <*> maybeText "pool-last" "The last address the coordinator gives members"
      <*> maybeText "edge-address" "The edge's island address"
      <*> maybeText "edge-key" "The edge's WireGuard public key"
      <*> pinFlags
      <*> (defaulted <$> many (strOption (long "public-address-source" <> help "An HTTPS service that answers the hub's public IPv4 address")))
      <*> option auto (long "hub-port" <> value 51820)
      <*> optional (strOption (long "directory-key"))
      <*> tunnelFlags "/etc/island/agent.key"
      <*> placementFlag
  defaulted = \case
    [] -> ["https://api.ipify.org", "https://ipv4.icanhazip.com"]
    sources -> sources

run :: Command -> IO ()
run = \case
  Run path -> loaded path \(config :: Agent) -> do
    for_ config.tunnel (bringUp config.interface >=> either (\problem -> stderrJournal.write (describeTunnelError problem) >> exitFailure) pure)
    runAgent config stderrJournal netlinkWg
  Drain path -> loaded path runDrain
  Install flags -> installing (install flags)

install :: Installing -> IO ()
install flags = do
  coordinator <- required "coordinator" flags.coordinator
  hubAddress <- required "hub-address" flags.hubAddress
  first <- required "pool-first" flags.poolFirst
  last' <- required "pool-last" flags.poolLast
  edgeAddress <- required "edge-address" flags.edgeAddress
  edgeKey <- required "edge-key" flags.edgeKey
  machines <- buildMachines flags.machines
  lockKeys <- lockKeysOf flags.pins
  tunnel <- buildTunnel flags.tunnel
  let config =
        Agent
          { interface = flags.interface
          , coordinator
          , port = flags.port
          , deliver = flags.deliver
          , machines
          , hubAddress
          , keys = "/run/island-agent"
          , names = "/var/lib/island-names/members"
          , domain = flags.domain
          , rotateEvery = flags.rotateEvery
          , edgeKeyFile = flags.edgePresharedKeyFile
          , pool = Range{first, last = last'}
          , edge = Machine{address = edgeAddress, publicKey = edgeKey, name = Nothing}
          , state = "/var/lib/island-agent"
          , lockKeys
          , minRosterVersion = Just flags.pins.minRosterVersion
          , recoveryKey = flags.pins.recoveryKey
          , publicAddressSources = flags.publicAddressSources
          , hubPort = flags.hubPort
          , rosterDigest = flags.pins.rosterDigest
          , directoryKey = flags.directoryKey
          , tunnel
          , prefix = fmap (.prefix) tunnel
          , services = Nothing
          , limited = Nothing
          , name = Nothing
          , drain = Nothing
          }
  installUnit
    flags.placement
    Unit
      { name = "island-agent"
      , description = "Keep the hub's island peers equal to the members"
      , binary = "/usr/local/bin/island-agent"
      , config = "/etc/island/agent.json"
      , stateDirectories = ["island-agent", "island-names"]
      , runtimeDirectory = "island-agent"
      , preserveRuntime = True
      , capabilities = ["CAP_NET_ADMIN", "CAP_NET_BIND_SERVICE"]
      , memoryMax = Just "512M"
      , sharedDirectories = ["/var/lib/island-names"]
      }
    (encode config)
