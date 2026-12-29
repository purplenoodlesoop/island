# The machine tests, where those that wait for WireGuard have a clock that runs fast. `installed.nix` has them
# on the real clock.
{
  machine,
  parts,
  pkgs,
  lib,
  inputs,
  ...
}:
lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux (
  import ./tests.nix {
    inherit pkgs lib;
    runTest = machine;
    clock = 5;
    packages = parts;
    programs = parts.island;
    module = inputs.self.nixosModules.default;
    level = 0;
  }
)
