# The machine tests on the real clock, with the app packed as it is published, which CI runs every night
# (.github/workflows/machines.yml): `nix build .#installed.x86_64-linux.island-vm`.
inputs:
let
  inherit (inputs.core-flake.inputs) nixpkgs;
in
nixpkgs.lib.genAttrs
  [
    "aarch64-linux"
    "x86_64-linux"
  ]
  (
    system:
    let
      pkgs = nixpkgs.legacyPackages.${system};
      packages = inputs.self.packages.${system};
    in
    import ./tests.nix {
      inherit pkgs packages;
      inherit (nixpkgs) lib;
      runTest = pkgs.testers.runNixOSTest;
      clock = 1;
      programs = packages.island;
      module = inputs.self.nixosModules.default;
      level = 9;
    }
  )
