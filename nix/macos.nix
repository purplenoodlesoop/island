{
  task,
  flutter,
  parts,
  pkgs,
  inputs,
  system,
  ...
}:
let
  updates = import ./updates.nix { inherit pkgs inputs; };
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
    if [ -z "''${ISLAND_APP_ID:-}" ]; then
      ISLAND_UPDATES=''${ISLAND_UPDATES:-${updates.files}}
      ISLAND_UPDATE_PUSH=''${ISLAND_UPDATE_PUSH:-${updates.push}}
      ISLAND_UPDATE_KEY=''${ISLAND_UPDATE_KEY:-${updates.key}}
    fi
    FLUTTER_ROOT=$(flutter-root)
    export FLUTTER_ROOT
    lay-app

    cd mobile
    flutter build macos --config-only --release --build-number="$(date +%s)" \
      --dart-define=ISLAND_APP_NAME="''${ISLAND_APP_NAME:-island}" \
      --dart-define=ISLAND_UPDATES="''${ISLAND_UPDATES:-}" \
      --dart-define=ISLAND_UPDATE_LINE="''${ISLAND_UPDATE_PUSH:+$ISLAND_UPDATE_PUSH/listen/''${ISLAND_APP_ID:-org.purplenoodlesoop.island}}"
    printf '%s\n' "ISLAND_APP_ID = ''${ISLAND_APP_ID:-org.purplenoodlesoop.island}" "ISLAND_APP_NAME = ''${ISLAND_APP_NAME:-island}" \
      "ISLAND_UPDATE_KEY = ''${ISLAND_UPDATE_KEY:-}" \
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
    about = "Build island-macos.dmg for anyone, and island-macos.zip for the app's own updates: Developer ID signed with the hardened runtime, notarized and stapled";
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

  publish-update = task {
    about = "Sign the newest release's APK, and the Mac app that macos-release made, as updates of the app, put them onto that release and tell the open apps; with a folder, into that instead, and nobody is told";
    on = "darwin";
    tools = [
      inputs.molt.packages.${system}.molt
      pkgs.aapt
      pkgs.bash
      pkgs.coreutils
      pkgs.curl
      pkgs.diffutils
      pkgs.gh
      pkgs.gnugrep
      pkgs.gnused
    ];
    run = ''
      export PUSH=${updates.push} FILES=${updates.files}
      exec bash ${./publish-update.sh} "$@"
    '';
  };
}
