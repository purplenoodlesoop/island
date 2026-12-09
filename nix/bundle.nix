{
  config,
  lib,
  pkgs,
  ...
}:
let
  server = config.flake.packages.island;
  system = pkgs.stdenv.hostPlatform.system;

  programs = [
    "island"
    "island-agent"
    "island-coordinator"
  ];

  collect = ''
    collect() {
      local destination=$1
      shift
      interpreter=$(patchelf --print-interpreter "$1")
      loader=$(basename "$interpreter")
      mkdir -p "$destination"
      cp -L "$interpreter" "$destination/$loader"
      declare -A seen=(["$loader"]=1)
      for present in "$destination"/*; do
        seen[$(basename "$present")]=1
      done
      local queue=("$@")
      while [ "''${#queue[@]}" -gt 0 ]; do
        object=''${queue[0]}
        queue=("''${queue[@]:1}")
        origin=$(dirname "$(readlink -f "$object")")
        rpath=$(patchelf --print-rpath "$object" 2>/dev/null || true)
        rpath=''${rpath//\$ORIGIN/$origin}
        for needed in $(patchelf --print-needed "$object" 2>/dev/null || true); do
          name=$(basename "$needed")
          if [ -n "''${seen[$name]:-}" ]; then continue; fi
          found=""
          if [ "''${needed:0:1}" = / ] && [ -e "$needed" ]; then
            found=$needed
          fi
          for directory in ''${rpath//:/ } "$(dirname "$interpreter")"; do
            if [ -z "$found" ] && [ -e "$directory/$needed" ]; then
              found=$directory/$needed
            fi
          done
          if [ -z "$found" ]; then
            echo "$object needs $needed, which is in none of its search paths" >&2
            exit 1
          fi
          seen[$name]=1
          cp -L "$found" "$destination/$name"
          queue+=("$found")
        done
      done
      chmod -R u+w "$destination"
      for object in "$destination"/*; do
        for needed in $(patchelf --print-needed "$object" 2>/dev/null || true); do
          if [ "''${needed:0:1}" = / ]; then
            patchelf --replace-needed "$needed" "$(basename "$needed")" "$object"
          fi
        done
      done
    }
  '';

  bundle =
    program:
    pkgs.runCommand "${program}-bundle"
      {
        nativeBuildInputs = [
          pkgs.patchelf
          pkgs.xz
          pkgs.gnutar
        ];
        meta.mainProgram = program;
      }
      ''
        set -euo pipefail
        root=$PWD/payload
        mkdir -p "$root/bin" "$root/lib" "$out/bin"
        binary=${server}/bin/${program}
        cp "$binary" "$root/bin/${program}"
        ${collect}
        collect "$root/lib" "$binary"
        chmod -R u+w "$root"
        for object in "$root"/bin/* "$root"/lib/*; do
          if [ "$(basename "$object")" != "$loader" ]; then
            patchelf --remove-rpath "$object"
          fi
        done
        tar --sort=name --mtime=@1 --owner=0 --group=0 --numeric-owner -C "$root" -cf - . | xz -9 -T1 > payload.tar.xz
        hash=$(sha256sum payload.tar.xz | cut -c1-32)
        fill() {
          substitute ${./bundle-launcher.sh} launcher \
            --subst-var-by hash "$hash" \
            --subst-var-by program ${program} \
            --subst-var-by loader "$loader" \
            --subst-var-by offset "$1"
        }
        fill 0000000000
        offset=$(printf '%010d' $(($(stat -c %s launcher) + 1)))
        fill "$offset"
        cat launcher payload.tar.xz > "$out/bin/${program}"
        chmod 755 "$out/bin/${program}"
        ls "$root/lib" > "$out/libraries"
      '';

  bundles = lib.genAttrs programs bundle;

  glvnd = [
    "libEGL.so.1"
    "libGL.so.1"
    "libGLX.so.0"
    "libGLdispatch.so.0"
    "libOpenGL.so.0"
  ];

  gstPlugins = [
    "${pkgs.gst_all_1.gstreamer.out}/lib/gstreamer-1.0/libgstcoreelements.so"
    "${pkgs.gst_all_1.gst-plugins-base}/lib/gstreamer-1.0/libgstapp.so"
    "${pkgs.gst_all_1.gst-plugins-base}/lib/gstreamer-1.0/libgstvideoconvertscale.so"
    "${pkgs.gst_all_1.gst-plugins-base}/lib/gstreamer-1.0/libgstvideotestsrc.so"
    "${pkgs.gst_all_1.gst-plugins-good}/lib/gstreamer-1.0/libgstvideo4linux2.so"
    "${pkgs.gst_all_1.gst-plugins-good}/lib/gstreamer-1.0/libgstpng.so"
    "${pkgs.gst_all_1.gst-plugins-good}/lib/gstreamer-1.0/libgstimagefreeze.so"
  ];

  appBundle =
    app:
    pkgs.runCommand "island-linux-bundle"
      {
        nativeBuildInputs = [
          pkgs.patchelf
          pkgs.xz
          pkgs.gnutar
        ];
        meta.mainProgram = "island-linux";
      }
      ''
        set -euo pipefail
        root=$PWD/payload
        mkdir -p "$root/app" "$root/cli" "$root/share/X11" "$out/bin"
        cp -rL ${app}/app/island/. "$root/app/"
        cp ${bundles.island}/bin/island "$root/cli/island"
        cp -rL ${pkgs.xkeyboard-config}/share/X11/xkb "$root/share/X11/xkb"
        chmod -R u+w "$root"
        ${lib.concatMapStringsSep "\n" (
          name: ''cp -L ${pkgs.libglvnd}/lib/${name} "$root/app/lib/${name}"''
        ) glvnd}
        chmod -R u+w "$root"
        ${collect}
        mkdir -p "$root/app/gst"
        cp -L ${lib.concatStringsSep " " gstPlugins} "$root/app/gst/"
        chmod -R u+w "$root"
        collect "$root/app/lib" "$root/app/island" "$root"/app/lib/*.so* "$root"/app/gst/*.so
        mv "$root/app/lib/$loader" "$root/app/$loader"
        chmod -R u+w "$root"
        for object in "$root"/app/gst/*; do
          for needed in $(patchelf --print-needed "$object"); do
            if [ "''${needed:0:1}" = / ]; then
              patchelf --replace-needed "$needed" "$(basename "$needed")" "$object"
            fi
          done
        done
        for object in "$root/app/island" "$root"/app/lib/* "$root"/app/gst/*; do
          patchelf --remove-rpath "$object" 2>/dev/null || true
        done
        tar --sort=name --mtime=@1 --owner=0 --group=0 --numeric-owner -C "$root" -cf - . | xz -9 -T0 > payload.tar.xz
        hash=$(sha256sum payload.tar.xz | cut -c1-32)
        fill() {
          substitute ${./bundle-app-launcher.sh} launcher \
            --subst-var-by hash "$hash" \
            --subst-var-by appId ${lib.escapeShellArg app.appId} \
            --subst-var-by appName ${lib.escapeShellArg app.appName} \
            --subst-var-by loader "$loader" \
            --subst-var-by offset "$1"
        }
        fill 0000000000
        offset=$(printf '%010d' $(($(stat -c %s launcher) + 1)))
        fill "$offset"
        cat launcher payload.tar.xz > "$out/bin/island-linux"
        chmod 755 "$out/bin/island-linux"
        ls "$root/app/lib" > "$out/libraries"
      '';

  release = pkgs.runCommandLocal "island-release-${system}" { } ''
    mkdir -p "$out"
    ${lib.concatMapStringsSep "\n" (
      program: ''cp ${bundles.${program}}/bin/${program} "$out/${program}-${system}"''
    ) programs}
    cd "$out"
    sha256sum * > SHA256SUMS
  '';
in
{
  flake.packages = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    island-bundle = bundles.island;
    island-agent-bundle = bundles.island-agent;
    island-coordinator-bundle = bundles.island-coordinator;
    linux-app-bundle = appBundle config.flake.packages.linux-app;
    inherit release;
  };
}
