{
  pkgs,
  lib,
  config,
  ...
}:
let
  xcodebuild = "/usr/bin/xcodebuild";
  copySdk = "${pkgs.rsync}/bin/rsync --archive --copy-unsafe-links --chmod=Du+rwx,Fu+rw";
  release = "${pkgs.bash}/bin/bash ${./macos-release.sh}";
  needsAMac = task: ''
    set -euo pipefail
    printf '%s\n' '${task} needs a Mac: Xcode links and signs the bundle, and Xcode runs on macOS only.' >&2
    exit 1
  '';

  setup = task: ''
    if ! ${xcodebuild} -version >/dev/null 2>&1; then
      printf '%s\n' '${task} needs Xcode, and ${xcodebuild} does not answer: install Xcode and point xcode-select at it.' >&2
      exit 1
    fi
    if [ -z "''${ISLAND_DEVELOPMENT_TEAM:-}" ]; then
      printf '%s\n' '${task} signs with your Apple developer team: set ISLAND_DEVELOPMENT_TEAM to its ten-character team ID.' >&2
      exit 1
    fi
    export ISLAND_DEVELOPMENT_TEAM
    FLUTTER_ROOT="''${XDG_CACHE_HOME:-$HOME/.cache}/island/flutter/${baseNameOf pkgs.flutter.outPath}"
    export FLUTTER_ROOT
    if [ ! -d "$FLUTTER_ROOT" ]; then
      printf '%s\n' "${task}: copying the Flutter SDK into $FLUTTER_ROOT" >&2
      staging="$FLUTTER_ROOT.staging.$$"
      trap 'rm -rf "$staging"' EXIT
      rm -rf "$staging"
      mkdir -p "$staging"
      ${copySdk} '${pkgs.flutter}/' "$staging/"
      rm -f "$staging/bin/dart"
      ln -s cache/dart-sdk/bin/dart "$staging/bin/dart"
      if [ -d "$FLUTTER_ROOT" ]; then
        rm -rf "$staging"
      else
        mv "$staging" "$FLUTTER_ROOT"
      fi
    fi
    ${lib.getExe config.flake.apps.codegen}

    cd mobile
    export PATH=${pkgs.go}/bin:${pkgs.gnupatch}/bin:${pkgs.rsync}/bin:${pkgs.gnumake}/bin:$PATH
    ${pkgs.flutter}/bin/flutter build macos --config-only --release --build-number="$(date +%s)" \
      --dart-define=ISLAND_APP_NAME="''${ISLAND_APP_NAME:-island}"
    printf '%s\n' "ISLAND_APP_ID = ''${ISLAND_APP_ID:-org.purplenoodlesoop.island}" "ISLAND_APP_NAME = ''${ISLAND_APP_NAME:-island}" \
      > macos/Flutter/ephemeral/Identity.xcconfig
    products="$PWD/build/macos/Build/Products/Release"
    rm -rf "$products"/*.app
  '';

  xcode = signing: ''
    ${xcodebuild} \
      -workspace macos/Runner.xcworkspace \
      -scheme Runner \
      -configuration Release \
      -derivedDataPath build/macos \
      -destination generic/platform=macOS \
      -quiet \
      ${signing} \
      OBJROOT="$PWD/build/macos/Build/Intermediates.noindex" \
      SYMROOT="$PWD/build/macos/Build/Products" \
      COMPILER_INDEX_STORE_ENABLE=NO
    shopt -s nullglob
    apps=("$products"/*.app)
    shopt -u nullglob
    if [ "''${#apps[@]}" -ne 1 ]; then
      printf '%s\n' "expected one .app under $products, found ''${#apps[@]}" >&2
      exit 1
    fi
  '';

  development = ''
    set -euo pipefail
    cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)"
    ${setup "macos-app"}
    ${xcode "-allowProvisioningUpdates"}
    touch "''${apps[0]}"
    printf '%s\n' "''${apps[0]}"
  '';

  distribution = ''
    set -euo pipefail
    cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)"
    ${setup "macos-release"}
    archive="$PWD/build/macos/island.xcarchive"
    intermediates="$PWD/build/macos/Build/Intermediates.noindex/ArchiveIntermediates"
    if [ -d "$intermediates" ]; then
      chmod -R u+w "$intermediates"
    fi
    rm -rf "$archive" "$intermediates"
    ${xcodebuild} archive \
      -workspace macos/Runner.xcworkspace \
      -scheme Runner \
      -configuration Release \
      -derivedDataPath build/macos \
      -destination generic/platform=macOS \
      -archivePath "$archive" \
      -allowProvisioningUpdates \
      -quiet \
      COMPILER_INDEX_STORE_ENABLE=NO
    ${release} "$archive" "$PWD/build/macos/release" "$PWD/build/macos/island-macos.dmg"
  '';
in
{
  tasks.macos-app = {
    description = "Build the island app for macOS with its network extension, signed for development on this team's Macs; with mobile/assets/deployment.json it is pinned to that island, without it it joins any island from an invitation";
    body = if pkgs.stdenv.hostPlatform.isDarwin then development else needsAMac "macos-app";
  };

  tasks.macos-release = {
    description = "Build island-macos.dmg for anyone: Developer ID signed with the hardened runtime, notarized and stapled";
    body = if pkgs.stdenv.hostPlatform.isDarwin then distribution else needsAMac "macos-release";
  };
}
