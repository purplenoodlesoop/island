# What a release has: the programs, each one file, for every system, the APK and the app for Linux. The app for macOS is
# signed and notarized by the task `macos-release`, on the Mac of the one who releases it.
{
  job,
  release,
  parts,
  pkgs,
  lib,
  system,
  ...
}:
let
  inherit (import ./bundles.nix { inherit lib pkgs; }) programs bundlesOf appBundle;
  bundles = bundlesOf parts.island;
in
{
  release = pkgs.runCommandLocal "island-release-${system}" { } ''
    mkdir -p "$out"
    ${lib.concatMapStringsSep "\n" (
      program: ''cp ${bundles.${program}}/bin/${program} "$out/${program}-${system}"''
    ) programs}
    cd "$out"
    sha256sum * > SHA256SUMS
  '';

  published = release {
    on = "tag";
    files =
      lib.listToAttrs (
        map (
          program: lib.nameValuePair "${program}-${system}" "${bundles.${program}}/bin/${program}"
        ) programs
      )
      // {
        "island-android-arm64.apk" = parts.app.apk;
      }
      # The one that a machine test installs and starts.
      // lib.optionalAttrs (system == "x86_64-linux") {
        "island-linux-app-x86_64" = "${parts.linux-app-bundle}/bin/island-linux";
      };
  };

  # What a release has for ARM is built as it will be; the other checks have x86_64-linux's.
  bundles = job {
    system = "aarch64-linux";
    checks = [ "release" ];
  };
}
// lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
  linux-app-bundle = appBundle 9 bundles parts.linux-app-folder;
}
