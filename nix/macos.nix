{
  task,
  flutter,
  parts,
  pkgs,
  ...
}:
let
  xcodebuild = "/usr/bin/xcodebuild";
  tools = [
    flutter.sdk
    parts.app.lay
    pkgs.bash
    pkgs.gnumake
    pkgs.gnupatch
    pkgs.go
    pkgs.rsync
  ];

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
    FLUTTER_ROOT=$(flutter-root)
    export FLUTTER_ROOT
    lay-app

    cd mobile
    flutter build macos --config-only --release --build-number="$(date +%s)" \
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
in
{
  macos-app = task {
    about = "Build the island app for macOS with its network extension, signed for development on this team's Macs; with mobile/assets/deployment.json it is pinned to that island, without it it joins any island from an invitation";
    on = "darwin";
    inherit tools;
    run = ''
      ${setup "macos-app"}
      ${xcode "-allowProvisioningUpdates"}
      touch "''${apps[0]}"
      printf '%s\n' "''${apps[0]}"
    '';
  };

  macos-release = task {
    about = "Build island-macos.dmg for anyone: Developer ID signed with the hardened runtime, notarized and stapled";
    on = "darwin";
    inherit tools;
    run = ''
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
      bash ${./macos-release.sh} "$archive" "$PWD/build/macos/release" "$PWD/build/macos/island-macos.dmg"
    '';
  };
}
