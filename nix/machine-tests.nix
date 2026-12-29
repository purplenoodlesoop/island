# The machine tests. These have the everyday build of the programs, and those that wait for WireGuard
# have a clock that runs fast. `installed.nix` has them with the programs that a host gets.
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
    programs = parts.island-everyday;
    module = inputs.self.nixosModules.default;
    level = 0;
  }
)
