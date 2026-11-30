{
  pkgs,
  lib,
  config,
  nixpkgs,
  ...
}:
let
  androidPkgs = import nixpkgs {
    inherit (pkgs.stdenv.hostPlatform) system;
    config = {
      allowUnfree = true;
      android_sdk.accept_license = true;
    };
  };
  ndkVersion = "28.2.13676358";
  platformVersions = [
    "35"
    "36"
  ];
  cmakeVersion = "3.22.1";
  buildToolsVersion = "36.0.0";

  androidSdk =
    (androidPkgs.androidenv.composeAndroidPackages {
      inherit platformVersions;
      buildToolsVersions = [ buildToolsVersion ];
      includeNDK = true;
      ndkVersions = [ ndkVersion ];
      includeEmulator = false;
      includeSystemImages = false;
      includeCmake = true;
      cmakeVersions = [ cmakeVersion ];
    }).androidsdk;

  sdk = "${androidSdk}/libexec/android-sdk";

  # ISLAND_APP_ID reaches the evaluation only with --impure; the APK and its
  # libwg-go must agree on it, since libwg-go keeps its sockets in the app's
  # data directory.
  given = builtins.getEnv "ISLAND_APP_ID";
  appId = if given != "" then given else "org.purplenoodlesoop.island";

  jdk = pkgs.jdk17;

  libwgGo = pkgs.callPackage ./libwg-go.nix {
    ndk = "${sdk}/ndk/${ndkVersion}";
    packageName = appId;
    minSdk = 26;
  };

  libwgGoPath = builtins.unsafeDiscardStringContext libwgGo.outPath;
in
{

  tasks.apk = {
    description = "Build the island app's APK; with mobile/assets/deployment.json it is pinned to that island, without it it joins any island from an invitation";
    body = ''
      set -euo pipefail
      cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)"
      ${lib.getExe config.flake.apps.codegen}

      export ANDROID_HOME='${sdk}'
      export ANDROID_SDK_ROOT="$ANDROID_HOME"
      export JAVA_HOME='${jdk}'
      export ISLAND_LIBWG_GO='${libwgGo}'
      if [ "''${ISLAND_APP_ID:-org.purplenoodlesoop.island}" != '${appId}' ]; then
        echo "ISLAND_APP_ID is ''${ISLAND_APP_ID:-unset} but this evaluation built libwg-go for ${appId}: run with nix run --impure." >&2
        exit 1
      fi
      GRADLE_USER_HOME="''${XDG_CACHE_HOME:-$HOME/.cache}/island/gradle"
      export GRADLE_USER_HOME
      mkdir -p "$GRADLE_USER_HOME"
      cat > "$GRADLE_USER_HOME/gradle.properties" <<EOF
      android.aapt2FromMavenOverride=$ANDROID_HOME/build-tools/${buildToolsVersion}/aapt2
      org.gradle.java.home=$JAVA_HOME
      org.gradle.jvmargs=-Xmx2G -XX:MaxMetaspaceSize=1G -XX:ReservedCodeCacheSize=256m
      org.gradle.workers.max=2
      org.gradle.parallel=false
      org.gradle.daemon=false
      kotlin.compiler.execution.strategy=in-process
      EOF
      if [ -z "''${ISLAND_KEYSTORE:-}" ]; then
        echo "ISLAND_KEYSTORE is not set: signing with the debug key." >&2
      fi
      if [ -s mobile/assets/deployment.json ]; then
        echo "Pinning the island in mobile/assets/deployment.json." >&2
      else
        echo "No mobile/assets/deployment.json: building the public app, which joins from an invitation." >&2
      fi

      cd mobile
      ${pkgs.flutter}/bin/flutter build apk --release --split-per-abi --target-platform android-arm64 \
        --dart-define=ISLAND_APP_NAME="''${ISLAND_APP_NAME:-island}"

      apk="$PWD/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk"
      test -f "$apk"
      printf '%s\n' "$apk"
    '';
  };

  tasks.apk-ready = {
    description = "Fail unless a cache holds the patched-Go libwg-go the APK needs, so CI never compiles Go";
    body = ''
      set -euo pipefail
      if ! ${pkgs.nix}/bin/nix-store --realise '${libwgGoPath}' >/dev/null; then
        printf '%s\n' "The APK needs ${libwgGoPath}, built with a patched Go, and no cache holds it." "Push it to the island-vpn cache from a machine that has built it, then run this again." >&2
        exit 1
      fi
    '';
  };

  tasks.release-apk = {
    description = "Build the release-signed APK into a directory as island-android-arm64.apk and print its certificate";
    body = ''
      set -euo pipefail
      directory=$(${pkgs.coreutils}/bin/realpath -m "''${1:?release-apk needs the release directory}")
      if [ -z "''${ISLAND_KEYSTORE:-}" ]; then
        echo "release-apk signs with the release key: set ISLAND_KEYSTORE and its passwords." >&2
        exit 1
      fi
      ${lib.getExe config.flake.apps.apk}
      apk="$(${pkgs.git}/bin/git rev-parse --show-toplevel)/mobile/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk"
      mkdir -p "$directory"
      cp "$apk" "$directory/island-android-arm64.apk"
      PATH='${jdk}/bin':$PATH '${sdk}/build-tools/${buildToolsVersion}/apksigner' verify --print-certs "$directory/island-android-arm64.apk"
    '';
  };
}
