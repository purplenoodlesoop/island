# Signs what a release holds as updates of the app and puts the signed documents beside it, together with
# the Mac app that `macos-release` made here. Then the push service gets the documents, and tells every open
# app at once. What is already as it should be is left alone, so it may be run again at any time, also after
# it broke off.
#
#   publish-update            the newest release on GitHub
#   publish-update <folder>   a folder instead, to see what would be there; nobody is told
#
# MOLT_KEYS names the folder with the keys, which stays on this Mac. PUSH is the push service, and FILES the
# address that the apps download from.
set -euo pipefail

app=org.purplenoodlesoop.island
apk=island-android-arm64.apk
mac=mobile/build/macos/island-macos.zip
keys=${MOLT_KEYS:-$HOME/.config/molt/keys}

fail() {
  printf 'publish-update: %s\n' "$1" >&2
  exit 1
}

folder=
tag=
if [ $# = 0 ]; then
  tag=$(gh release view --json tagName --jq .tagName)
  printf 'publish-update: release %s\n' "$tag" >&2
else
  folder=$(cd "$OLDPWD" && cd "$1" && pwd)
fi

has() {
  if [ -n "$folder" ]; then
    [ -e "$folder/$1" ]
  else
    grep -Fxq "$1" <<<"$(gh release view "$tag" --json assets --jq '.assets[].name')"
  fi
}

take() {
  if [ -n "$folder" ]; then
    cp "$folder/$1" "$2/"
  else
    gh release download "$tag" --pattern "$1" --dir "$2" --clobber
  fi
}

put() {
  if [ -n "$folder" ]; then
    cp "$1" "$folder/"
  else
    gh release upload "$tag" "$1" --clobber
  fi
}

# A document without its signatures, of which no two are the same.
said() { sed '/^$/q' "$1"; }

# tell DOCUMENT: once the apps can download what it names. The service takes the same document twice.
tell() {
  [ -z "$folder" ] || return 0
  cmp -s <(curl -fsSL "$FILES/$(basename "$1")") "$1" ||
    fail "$FILES does not have $(basename "$1") of $tag, so no app is told: is $tag the newest release?"
  molt publish "$1" "$PUSH"
}

# publish SYSTEM BUILD VERSION FILE: the file comes before the document that names it. The document stays
# beside it, because the apps up to 0.5.1 look for it there.
publish() {
  local file=$4 document name before
  document=$(molt sign "$keys" "$app" "$1" "$2" "$3" "$file")
  name=$(basename "$document")
  if has "$name"; then
    take "$name" "$work/before"
    before=$(sed -n 's/^build //p' "$work/before/$name")
    if [ "$(said "$work/before/$name")" = "$(said "$document")" ] && has "$(basename "$file")"; then
      tell "$work/before/$name"
      printf '%s: build %s (%s) is there already\n' "$1" "$2" "$3"
      return
    fi
    [ "$before" -le "$2" ] || fail "$1: build $before is there, and this one is only $2"
  fi
  # The APK that was taken from there is not sent back.
  [ "$1" = android ] || put "$file"
  put "$document"
  tell "$document"
  printf '%s: build %s (%s) is out\n' "$1" "$2" "$3"
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/android" "$work/macos" "$work/before"

has "$apk" || fail "there is no $apk yet: the CI puts it there"
take "$apk" "$work/android"
badging=$(aapt2 dump badging "$work/android/$apk")
of() { sed -n "1s/.* $1='\([^']*\)'.*/\1/p" <<<"$badging"; }
version=$(of versionName)
manifest=$(aapt2 dump xmltree --file AndroidManifest.xml "$work/android/$apk")
if grep -Fq '"molt.key"' <<<"$manifest"; then
  publish android "$(of versionCode)" "$version" "$work/android/$apk"
else
  fail "the APK of $version pins no key: it is from before the app updated itself"
fi

if [ ! -e "$mac" ]; then
  echo "macos: there is no $mac; nix run .#macos-release makes it, and then this can be run again" >&2
  exit
fi
cp "$mac" "$work/macos/"
/usr/bin/ditto -x -k "$mac" "$work/unpacked"
bundles=("$work"/unpacked/*.app)
info() { /usr/bin/plutil -extract "$1" raw "${bundles[0]}/Contents/Info.plist"; }
/usr/bin/codesign --verify --deep --strict "${bundles[0]}"
[[ "$(info MoltKey)" =~ ^[0-9a-f]{64}$ ]] || fail "the Mac app pins no key, and would never take another update"
[ "$(info CFBundleShortVersionString)" = "$version" ] ||
  fail "the Mac app here is $(info CFBundleShortVersionString) and the release $version: nix run .#macos-release first"
publish macos "$(info CFBundleVersion)" "$version" "$work/macos/$(basename "$mac")"
