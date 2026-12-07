{-# OPTIONS_GHC -O0 #-}

module Island.Server.Config
  ( Machine (..)
  , Range (..)
  , LockKeyConfig (..)
  , Enrolment (..)
  , Coordinator (..)
  , Agent (..)
  , AgentDrain (..)
  , Service (..)
  , Trusting (..)
  , Tunnel (..)
  , TunnelPeer (..)
  , readConfig
  ) where

import Data.Aeson (FromJSON, ToJSON, eitherDecodeFileStrict)
import Data.Either.Extra (mapLeft)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Word (Word64)
import GHC.Generics (Generic, Generically (..))

data Machine = Machine
  { address :: T.Text
  , publicKey :: T.Text
  , name :: Maybe T.Text
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Machine

data LockKeyConfig = LockKeyConfig
  { name :: T.Text
  , ed25519 :: T.Text
  , mlDsa :: T.Text
  , recovery :: Maybe Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically LockKeyConfig

data Range = Range
  { first :: T.Text
  , last :: T.Text
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Range

data Enrolment = Enrolment
  { host :: T.Text
  , port :: Int
  , certificate :: Maybe FilePath
  , key :: Maybe FilePath
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Enrolment

data TunnelPeer = TunnelPeer
  { publicKey :: T.Text
  , allowedIps :: [T.Text]
  , endpoint :: Maybe T.Text
  , presharedKeyFile :: Maybe FilePath
  , persistentKeepalive :: Maybe Int
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically TunnelPeer

data Tunnel = Tunnel
  { privateKeyFile :: FilePath
  , listenPort :: Int
  , address :: T.Text
  , prefix :: Int
  , peers :: [TunnelPeer]
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Tunnel

data Coordinator = Coordinator
  { interface :: T.Text
  , hub :: Machine
  , edge :: Machine
  , edgeHost :: T.Text
  , edgePort :: Int
  , machines :: [Machine]
  , prefix :: Int
  , pool :: Range
  , dns :: T.Text
  , listen :: Int
  , enrolment :: Enrolment
  , database :: FilePath
  , keys :: FilePath
  , hubKeyFile :: Maybe FilePath
  , agentListen :: Int
  , adminSocket :: FilePath
  , lockKeys :: [LockKeyConfig]
  , enrolmentKem :: FilePath
  , minRosterVersion :: Maybe Word64
  , recoveryKey :: Maybe T.Text
  , rosterDigest :: Maybe T.Text
  , tunnel :: Maybe Tunnel
  , network :: Maybe FilePath
  , limited :: Maybe (Map.Map T.Text T.Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Coordinator

data Service = Service
  { address :: T.Text
  , name :: T.Text
  , url :: T.Text
  , limited :: Maybe [T.Text]
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Service

data Agent = Agent
  { interface :: T.Text
  , coordinator :: T.Text
  , port :: Int
  , deliver :: Int
  , machines :: [Machine]
  , hubAddress :: T.Text
  , keys :: FilePath
  , names :: FilePath
  , domain :: T.Text
  , rotateEvery :: Int
  , edgeKeyFile :: Maybe FilePath
  , pool :: Range
  , edge :: Machine
  , state :: FilePath
  , lockKeys :: [LockKeyConfig]
  , minRosterVersion :: Maybe Word64
  , recoveryKey :: Maybe T.Text
  , publicAddressSources :: [T.Text]
  , hubPort :: Int
  , rosterDigest :: Maybe T.Text
  , directoryKey :: Maybe T.Text
  , tunnel :: Maybe Tunnel
  , prefix :: Maybe Int
  , services :: Maybe [Service]
  , limited :: Maybe (Map.Map T.Text T.Text)
  , name :: Maybe T.Text
  , drain :: Maybe AgentDrain
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Agent

data AgentDrain = AgentDrain
  { url :: T.Text
  , keys :: FilePath
  , members :: FilePath
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically AgentDrain

data Trusting = Trusting
  { lockKeys :: [LockKeyConfig]
  , recoveryKey :: Maybe T.Text
  , minRosterVersion :: Maybe Word64
  , pool :: Range
  , reservedKeys :: [T.Text]
  , reservedAddresses :: [T.Text]
  , hubAddress :: T.Text
  , deliverPort :: Int
  , rosterDigest :: Maybe T.Text
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Trusting

readConfig :: (FromJSON a) => FilePath -> IO (Either T.Text a)
readConfig path = mapLeft T.pack <$> eitherDecodeFileStrict path
