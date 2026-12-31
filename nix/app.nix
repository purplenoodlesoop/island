# The app, and its APK. An island of one's own is given while Nix evaluates, by the task `apk`: the app
# is then another one, by its id and name, and pinned to the island in the deployment.
{
  flutter,
  task,
  parts,
  pkgs,
  lib,
  inputs,
  ...
}:
let
  updates = import ./updates.nix { inherit pkgs inputs; };
  given = name: other: if builtins.getEnv name != "" then builtins.getEnv name else other;
  id = given "ISLAND_APP_ID" "org.purplenoodlesoop.island";
  name = given "ISLAND_APP_NAME" "island";
  deployment = given "ISLAND_DEPLOYMENT" null;
  unlessOwn = value: if builtins.getEnv "ISLAND_APP_ID" != "" then "" else value;
  files = given "ISLAND_UPDATES" (unlessOwn updates.files);
  push = given "ISLAND_UPDATE_PUSH" (unlessOwn updates.push);
  key = given "ISLAND_UPDATE_KEY" (unlessOwn updates.key);
in
{
  app = flutter {
    src = ../mobile;
    targets = [ "android" ];
    messages = parts.contract;
    defines = {
      ISLAND_APP_NAME = name;
      ISLAND_UPDATES = files;
      ISLAND_UPDATE_LINE = if push == "" then "" else "${push}/listen/${id}";
    };
    files = {
      "packages/molt" = updates.molt;
      "android/app/src/main/jniLibs" = pkgs.callPackage ./libwg-go.nix {
        inherit (flutter) ndk;
        packageName = id;
        minSdk = 26;
      };
      "android/identity.properties" = pkgs.writeText "identity.properties" ''
        id=${id}
        name=${name}
        updateKey=${key}
        listen=${if push == "" then "" else "${push}/listen"}
      '';
    }
    // lib.optionalAttrs (deployment != null) { "assets/deployment.json" = /. + deployment; };
  };

  apk = task {
    about = "Build the island app's APK, for the island in mobile/assets/deployment.json if there is one, and sign it with the key in the folder SIGNING, or with one for this machine alone";
    tools = [
      pkgs.apksigner
      pkgs.jdk17
    ];
    run = ''
      impure=()
      unset ISLAND_DEPLOYMENT
      if [ -s mobile/assets/deployment.json ]; then
        export ISLAND_DEPLOYMENT="$PWD/mobile/assets/deployment.json"
        impure=(--impure)
      else
        echo "No mobile/assets/deployment.json: building the public app, which joins from an invitation." >&2
      fi
      if [ -n "''${ISLAND_APP_ID:-}''${ISLAND_APP_NAME:-}''${ISLAND_UPDATES:-}''${ISLAND_UPDATE_PUSH:-}''${ISLAND_UPDATE_KEY:-}" ]; then
        impure=(--impure)
      fi
      built=$(nix build "''${impure[@]}" --no-link --print-out-paths .#packages.x86_64-linux.app-apk)

      if [ -z "''${SIGNING:-}" ]; then
        SIGNING="''${XDG_CONFIG_HOME:-$HOME/.config}/island/signing"
        echo "SIGNING is not set: signing with the key in $SIGNING, which no other machine has." >&2
        if [ ! -e "$SIGNING/keystore.jks" ]; then
          mkdir -p "$SIGNING"
          printf island-debug >"$SIGNING/password"
          keytool -genkeypair -keystore "$SIGNING/keystore.jks" -storepass island-debug -alias island \
            -keyalg RSA -keysize 2048 -validity 10000 -dname CN=island
        fi
      fi
      mkdir -p mobile/build
      apksigner sign --ks "$SIGNING/keystore.jks" --ks-pass "file:$SIGNING/password" \
        --out mobile/build/island.apk "$built/app.apk"
      printf '%s\n' "$PWD/mobile/build/island.apk"
    '';
  };
}
