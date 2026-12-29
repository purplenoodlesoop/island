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

  # The commands of a Mac, made on Linux.
  mac = "aarch64-darwin";
  forMac = inputs.core-flake.inputs.kelp.lib.project {
    src = ../backend;
    main.island = "IslandOnMac";
    systems = [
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
    installed = "release";
    # Each release test is a build of a whole program. These two take as long as a job may.
    jobs = {
      backend-neighbours = [ "release-Island.Member.NeighboursTest" ];
      backend-steps = [ "release-Island.Member.StepTest" ];
    };
    releaseJobs = 6;
    long = [
      "Island.Commands.EdgeCommandsTest"
      "Island.Commands.JoinTest"
      "Island.Commands.SigningTest"
      "Island.Coordinator.ServerTest"
      "Island.Coordinator.StepTest"
      "Island.Home.StepTest"
    ];
  };

  island = together parts.backend.programs;
  default = parts.island;
}
// lib.optionalAttrs isLinux {
  # The same programs as Kelp makes them every day, module by module.
  island-everyday = together parts.backend.ordinary;

  inherit (parts.backend.programs) trial-ship-logs;

  # Go builds for a Mac anywhere. The release builds and packs the program on a Mac.
  island-cli-for-mac = forMac.legacyPackages.${system}.cross.${mac}.island.overrideAttrs (old: {
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.file ];
    postFixup = ''
      file "$out/bin/island" | grep 'Mach-O 64-bit arm64'
    '';
  });
}
