# The machine tests, of one build of the programs and at one speed of the clock.
{
  pkgs,
  lib,
  # nixpkgs' runNixOSTest, or a part `machine`.
  runTest,
  clock,
  # The packages of the project.
  packages,
  programs,
  module,
  # How well the app for Linux is packed: 0 to 9.
  level,
}:
let
  inherit (import ./bundles.nix { inherit lib pkgs; }) bundlesOf together;
in
lib.mergeAttrsList (
  map
    (
      file:
      import file {
        inherit
          clock
          lib
          module
          pkgs
          runTest
          ;
        bundles = together level (bundlesOf programs) packages.linux-app-folder;
        protocol = {
          proto = ../protocol/proto;
          vectors = ../protocol/vectors/vectors.json;
        };
        programs = {
          edge = programs;
          hub = programs;
          member = programs;
        };
        inherit (packages) trial-ship-logs;
        inherit (packages.linux-app-folder) appId;
      }
    )
    (
      [
        ./vm-test.nix
        ./lan-vm-test.nix
        ./ssh-vm-test.nix
        ./tunneld-vm-test.nix
        ./drain-vm-test.nix
      ]
      ++ lib.optional (pkgs.stdenv.hostPlatform.system == "x86_64-linux") ./bundle-vm-test.nix
    )
)
