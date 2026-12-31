# The contract, and the programs in backend/.
{
  proto,
  kelp,
  parts,
  pkgs,
  lib,
  system,
  inputs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;

  # Only Linux has what the edge and home need. A Mac gets the commands of `island`.
  programs =
    if isDarwin then
      { island = "IslandOnMac"; }
    else
      {
        island-coordinator = "Coordinator";
        island-agent = "HomeAgent";
        island = "Island";
      };

  together =
    built:
    pkgs.symlinkJoin {
      name = "island";
      paths = map (program: built.${program}) (lib.attrNames programs);
      meta.mainProgram = "island";
    };

  # Kelp checks the Go imports of every source module together. The Linux
  # firewall uses nftables, which has no Darwin implementation.
  macSource = lib.fileset.toSource {
    root = ../backend;
    fileset = lib.fileset.difference ../backend (
      lib.fileset.unions [
        ../backend/Linux
        ../backend/Coordinator.kelp
        ../backend/HomeAgent.kelp
        ../backend/Island.kelp
      ]
    );
  };

  # The commands of a Mac, made on Linux.
  mac = "aarch64-darwin";
  forMac = inputs.core-flake.inputs.kelp.lib.project {
    src = macSource;
    main.island = "IslandOnMac";
    systems = lib.unique [
      system
      mac
    ];
  };
in
{
  contract = proto { src = ../protocol/proto; };

  backend = kelp {
    src = ../backend;
    main = programs // lib.optionalAttrs isLinux { trial-ship-logs = "Trial.ShipLogs"; };
    messages = parts.contract;
    types = ../backend/Island/Wire.types;
    testFiles = pkgs: {
      "vectors.json" = ../protocol/vectors/vectors.json;
      # Home certifies with it, and the tests do so for real.
      "ssh-keygen" = lib.getExe' pkgs.openssh "ssh-keygen";
    };
    # Some modules need Linux to compile.
    testedOn = "linux";
    # The filter and the answers about names that run inside WireGuard in the apps, for Go to call. The second is what
    # backend/Differential/Apps compares with the Go that the apps have.
    libraries = {
      apps-tunnel = {
        module = "Island.Apps.Tunnel";
        path = "golang.zx2c4.com/wireguard/apple/tunnel";
      };
      apps-parts = {
        module = "Differential.Apps.Parts";
        path = "golang.zx2c4.com/wireguard/apple/parts";
      };
    };
  };

  inherit (parts.backend.programs) apps-tunnel apps-parts;

  island = together (if isDarwin then forMac.packages.${mac} else parts.backend.programs);
  default = parts.island;
}
// lib.optionalAttrs isLinux {
  inherit (parts.backend.programs) trial-ship-logs;

  # Go builds for a Mac anywhere. What is published is built on a Mac.
  island-cli-for-mac = forMac.legacyPackages.${system}.cross.${mac}.island.overrideAttrs (old: {
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.file ];
    postFixup = ''
      file "$out/bin/island" | grep 'Mach-O 64-bit arm64'
    '';
  });
}
