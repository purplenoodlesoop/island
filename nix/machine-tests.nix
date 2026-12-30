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
let
  # Jobs of CI that take about as long as each other. A test that is in none has one of its own.
  jobs = {
    machines-1 = [
      "island"
      "island-standby"
    ];
    machines-2 = [
      "island-lan-dialled"
      "island-lan-direct"
    ];
    machines-3 = [
      "island-lan-machine"
      "island-nat-direct"
    ];
    machines-4 = [
      "island-changes"
      "island-ssh"
    ];
    machines-5 = [
      "island-bundle"
      "island-drain"
      "island-tunneld"
    ];
  };
  jobOf = test: lib.findFirst (job: lib.elem test jobs.${job}) null (lib.attrNames jobs);
in
lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux (
  import ./tests.nix {
    inherit pkgs lib;
    runTest = test: machine (test // { job = jobOf test.name; });
    clock = 5;
    packages = parts;
    programs = parts.island;
    module = inputs.self.nixosModules.default;
    level = 0;
  }
)
