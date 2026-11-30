{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib.fileset) toSource unions;

  given = builtins.getEnv "ISLAND_DEPLOYMENT";
  deployment = lib.optionalString (given != "") "cp ${/. + given} assets/deployment.json";

  # The app's identity; like ISLAND_DEPLOYMENT, these reach the build only with --impure.
  givenId = builtins.getEnv "ISLAND_APP_ID";
  givenName = builtins.getEnv "ISLAND_APP_NAME";
  appId = if givenId != "" then givenId else "org.purplenoodlesoop.island";
  appName = if givenName != "" then givenName else "island";
  defines = pkgs.writeText "island-defines.json" (builtins.toJSON { ISLAND_APP_NAME = appName; });

  source = toSource {
    root = ../mobile;
    fileset = unions [
      ../mobile/pubspec.yaml
      ../mobile/pubspec.lock
      ../mobile/analysis_options.yaml
      ../mobile/lib
      ../mobile/assets/bip39
      ../mobile/assets/fonts
      ../mobile/linux
      ../mobile/packages/island_tunnel/pubspec.yaml
      ../mobile/packages/island_tunnel/lib
      ../mobile/packages/island_tunnel/linux
    ];
  };

  app = pkgs.flutter.buildFlutterApplication {
    pname = "island";
    version = "0.1.0";
    src = source;
    pubspecLock = lib.importJSON ../mobile/pubspec.lock.json;
    flutterBuildFlags = [ "--dart-define-from-file=${defines}" ];
    buildInputs = [ pkgs.libsecret ] ++ scannerLibraries;
    postPatch = ''
      mkdir -p lib/gen assets
      cp -r ${config.flake.packages.proto-dart}/. lib/gen/
      chmod -R u+w lib/gen
      ${deployment}
      substituteInPlace linux/CMakeLists.txt \
        --replace-fail 'set(APPLICATION_ID "org.purplenoodlesoop.island")' ${lib.escapeShellArg ''set(APPLICATION_ID "${appId}")''}
      substituteInPlace linux/runner/my_application.cc \
        --replace-fail 'gtk_window_set_title(window, "island")' ${lib.escapeShellArg ''gtk_window_set_title(window, "${appName}")''}
      substituteInPlace linux/island.desktop \
        --replace-fail Name=island ${lib.escapeShellArg "Name=${appName}"} \
        --replace-fail org.purplenoodlesoop.island ${lib.escapeShellArg appId}
    '';
    postInstall = ''
      install -Dm644 linux/island.png "$out/share/icons/hicolor/256x256/apps/${appId}.png"
    '';
    passthru = { inherit appId appName; };
    meta.mainProgram = "island";
  };

  gst = pkgs.gst_all_1;

  scannerLibraries = [
    gst.gstreamer
    gst.gst-plugins-base
    gst.gst-plugins-good
    pkgs.zbar
  ];

  scannerSource = toSource {
    root = ../mobile/packages/island_tunnel/linux;
    fileset = unions [
      ../mobile/packages/island_tunnel/linux/scanner.h
      ../mobile/packages/island_tunnel/linux/scanner.cc
      ../mobile/packages/island_tunnel/linux/scanner_test.cc
    ];
  };

  invitation = "island:enrol?code=Zm9yIHRoZSBzY2FubmVyIHRlc3Q";

  scannerCheck =
    pkgs.runCommandCC "scanner-check"
      {
        nativeBuildInputs = [
          pkgs.pkg-config
          pkgs.qrencode
        ];
        buildInputs = scannerLibraries;
      }
      ''
        c++ -std=c++17 -Wall -Werror -o scanner-test ${scannerSource}/scanner.cc ${scannerSource}/scanner_test.cc \
          $(pkg-config --cflags --libs gstreamer-1.0 gstreamer-app-1.0 gstreamer-video-1.0 zbar)
        export GST_PLUGIN_SYSTEM_PATH_1_0=${gst.gstreamer.out}/lib/gstreamer-1.0:${gst.gst-plugins-base}/lib/gstreamer-1.0:${gst.gst-plugins-good}/lib/gstreamer-1.0
        export GST_REGISTRY_1_0=$PWD/registry.bin HOME=$PWD
        qrencode -s 8 -m 4 -o invitation.png '${invitation}'
        ./scanner-test "filesrc location=invitation.png ! pngdec ! imagefreeze num-buffers=5" '${invitation}'
        ./scanner-test "videotestsrc pattern=smpte num-buffers=5" ""
        touch $out
      '';

  lockSource = toSource {
    root = ../mobile;
    fileset = unions [
      ../mobile/pubspec.lock
      ../mobile/pubspec.lock.json
    ];
  };
in
{
  flake.packages = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    linux-app = app;
  };

  flake.output.checks = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    scanner-check = scannerCheck;
    pubspec-lock-check =
      pkgs.runCommandLocal "pubspec-lock-check"
        {
          nativeBuildInputs = [
            pkgs.yq
            pkgs.jq
          ];
        }
        ''
          cd ${lockSource}
          diff <(yq -S . pubspec.lock) <(jq -S . pubspec.lock.json)
          touch $out
        '';
  };

  tasks.linux-app = {
    description = "Build the island app for Linux as one file with its helper; with mobile/assets/deployment.json it is pinned to that island, without it it joins any island from an invitation";
    body = ''
      set -euo pipefail
      cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)"
      impure=()
      if [ -s mobile/assets/deployment.json ]; then
        export ISLAND_DEPLOYMENT="$PWD/mobile/assets/deployment.json"
        impure=(--impure)
      else
        echo "No mobile/assets/deployment.json: building the public app, which joins from an invitation." >&2
        unset ISLAND_DEPLOYMENT
      fi
      if [ -n "''${ISLAND_APP_ID:-}''${ISLAND_APP_NAME:-}" ]; then
        impure=(--impure)
      fi
      built=$(nix build "''${impure[@]}" --no-link --print-out-paths .#linux-app-bundle)
      mkdir -p mobile/build/linux
      install -m 755 "$built/bin/island-linux" mobile/build/linux/island-linux-${pkgs.stdenv.hostPlatform.system}
      printf '%s\n' "$PWD/mobile/build/linux/island-linux-${pkgs.stdenv.hostPlatform.system}"
    '';
  };

  tasks.pubspec-lock = {
    description = "Write mobile/pubspec.lock.json, the lock the Linux build reads, from mobile/pubspec.lock";
    body = ''
      set -euo pipefail
      cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)/mobile"
      ${pkgs.yq}/bin/yq . pubspec.lock > pubspec.lock.json
    '';
  };
}
