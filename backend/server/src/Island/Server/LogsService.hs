{-# LANGUAGE TemplateHaskell #-}

module Island.Server.LogsService
  ( LogsServer (..)
  , LogsClient (..)
  ) where

import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

Rpc.deriveService ''Wire.Logs
