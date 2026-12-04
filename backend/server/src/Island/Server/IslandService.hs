{-# LANGUAGE TemplateHaskell #-}

module Island.Server.IslandService
  ( IslandServer (..)
  , IslandClient (..)
  , EnrolmentServer (..)
  , EnrolmentClient (..)
  ) where

import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

Rpc.deriveService ''Wire.Island
Rpc.deriveService ''Wire.Enrolment
