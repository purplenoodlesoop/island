#!/bin/sh
set -eu
hash=@hash@
offset=@offset@
self=$0
case $self in
*/*) ;;
*) self=$(command -v -- "$self") ;;
esac
case $self in
/*) ;;
*) self=$PWD/$self ;;
esac
if [ "$(id -u)" = 0 ]; then
  base=/var/lib/island/runtime
else
  base=${XDG_CACHE_HOME:-$HOME/.cache}/island
fi
directory=$base/$hash
if [ ! -d "$directory" ]; then
  mkdir -p "$base"
  staging=$(mktemp -d "$base/.$hash.XXXXXX")
  tail -c +"$offset" "$self" | xz -dc | tar -xf - -C "$staging"
  chmod 755 "$staging"
  if ! mv "$staging" "$directory" 2>/dev/null || [ -d "$directory/${staging##*/}" ]; then
    rm -rf "$staging" "$directory/${staging##*/}"
  fi
fi
case "${1:-}" in
tunneld | join | follow | roster | lock-keygen | --help)
  exec "$directory/cli/island" "$@"
  ;;
desktop)
  data=${XDG_DATA_HOME:-$HOME/.local/share}
  mkdir -p "$data/applications" "$data/icons/hicolor/256x256/apps"
  cp "$directory/app/data/island.png" "$data/icons/hicolor/256x256/apps/@appId@.png"
  sed "s|^Exec=.*|Exec=\"$self\"|" "$directory/app/data/island.desktop" > "$data/applications/@appId@.desktop"
  printf '%s\n' "@appName@ is in the applications menu: $data/applications/@appId@.desktop"
  exit 0
  ;;
esac
host=/run/opengl-driver/lib:/usr/lib/x86_64-linux-gnu:/usr/lib64:/lib/x86_64-linux-gnu:/lib64:/usr/lib:/lib
vendors=/run/opengl-driver/share/glvnd/egl_vendor.d:/etc/glvnd/egl_vendor.d:/usr/share/glvnd/egl_vendor.d
unset LD_LIBRARY_PATH LD_PRELOAD LOCALE_ARCHIVE LOCPATH GCONV_PATH GIO_EXTRA_MODULES GTK_PATH GTK_MODULES GTK_IM_MODULE_FILE GDK_PIXBUF_MODULE_FILE GST_PLUGIN_SYSTEM_PATH GST_PLUGIN_PATH GST_PLUGIN_PATH_1_0 GST_PLUGIN_SCANNER GST_PLUGIN_SCANNER_1_0
__EGL_VENDOR_LIBRARY_DIRS=${__EGL_VENDOR_LIBRARY_DIRS:-$vendors}
XKB_CONFIG_ROOT=$directory/share/X11/xkb
LC_ALL=C.UTF-8
GST_PLUGIN_SYSTEM_PATH_1_0=$directory/app/gst
GST_REGISTRY_1_0=$base/gst-$hash.bin
GST_REGISTRY_FORK=no
export __EGL_VENDOR_LIBRARY_DIRS XKB_CONFIG_ROOT LC_ALL GST_PLUGIN_SYSTEM_PATH_1_0 GST_REGISTRY_1_0 GST_REGISTRY_FORK
if [ -z "${FONTCONFIG_FILE:-}" ] && [ -e /etc/fonts/fonts.conf ]; then
  FONTCONFIG_FILE=/etc/fonts/fonts.conf
  export FONTCONFIG_FILE
fi
exec "$directory/app/@loader@" --library-path "$directory/app/lib:$host" "$directory/app/island" "$@"
