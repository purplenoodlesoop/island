module Main (main) where

import Candidates (candidateTests)
import Descriptor (networkTests)
import Hedgehog (checkParallel)
import Hedgehog.Main (defaultMain)
import Server (serverTests)

main :: IO ()
main = defaultMain (checkParallel <$> [serverTests, networkTests, candidateTests])
