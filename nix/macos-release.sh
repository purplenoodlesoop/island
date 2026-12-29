set -euo pipefail

tunnel_id=${ISLAND_APP_ID:-org.purplenoodlesoop.island}.tunnel.system
name=${ISLAND_APP_NAME:-island}
team="${ISLAND_DEVELOPMENT_TEAM:?macos-release signs with your Apple developer team: set ISLAND_DEVELOPMENT_TEAM}"

options() {
  local out="$1"
  /usr/bin/plutil -create xml1 "$out"
  /usr/bin/plutil -insert method -string developer-id "$out"
  /usr/bin/plutil -insert signingStyle -string automatic "$out"
  /usr/bin/plutil -insert teamID -string "$team" "$out"
  /usr/bin/plutil -insert destination -string upload "$out"
}

retarget() {
  local bundle="$1" entitlements="$2"
  /usr/bin/codesign -d --entitlements - --xml "$bundle" 2>/dev/null |
    sed 's|<string>packet-tunnel-provider</string>|<string>packet-tunnel-provider-systemextension</string>|' >"$entitlements"
  /usr/bin/plutil -lint "$entitlements" >/dev/null
  /usr/bin/codesign --force --sign - --preserve-metadata=identifier,flags --entitlements "$entitlements" "$bundle"
}

notarize() {
  local archive="$1" work="$2" tries=0
  local archived=("$archive"/Products/Applications/*.app)
  retarget "${archived[0]}/Contents/Library/SystemExtensions/$tunnel_id.systemextension" "$work/tunnel.entitlements"
  retarget "${archived[0]}" "$work/app.entitlements"
  options "$work/upload.plist"
  printf '%s\n' "macos-release: signing for Developer ID and sending the app to Apple's notary service with Xcode's account" >&2
  /usr/bin/xcodebuild -exportArchive \
    -archivePath "$archive" \
    -exportOptionsPlist "$work/upload.plist" \
    -exportPath "$work/upload" \
    -allowProvisioningUpdates
  printf '%s\n' "macos-release: waiting for Apple to notarize it" >&2
  until /usr/bin/xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath "$work/notarized" >"$work/notarized.log" 2>&1; do
    if grep -qi -e invalid -e rejected "$work/notarized.log"; then
      cat "$work/notarized.log" >&2
      exit 1
    fi
    tries=$((tries + 1))
    if [ "$tries" -ge 120 ]; then
      printf '%s\n' "macos-release: Apple has not notarized it after an hour:" >&2
      cat "$work/notarized.log" >&2
      exit 1
    fi
    sleep 30
  done
}

package() {
  local archive="$1" work="$2" out="$3"
  rm -rf "$work"
  mkdir -p "$work/disk"
  notarize "$archive" "$work"
  local apps=("$work"/notarized/*.app)
  local app="$work/disk/$name.app"
  /usr/bin/ditto "${apps[0]}" "$app"
  if [ ! -d "$app/Contents/Library/SystemExtensions/$tunnel_id.systemextension" ]; then
    printf '%s\n' "macos-release: the app has no $tunnel_id.systemextension" >&2
    exit 1
  fi
  /usr/bin/xcrun stapler validate "$app"
  /usr/sbin/spctl --assess --type execute --verbose=2 "$app"
  ln -s /Applications "$work/disk/Applications"
  rm -f "$out"
  /usr/bin/hdiutil create -volname "$name" -srcfolder "$work/disk" -fs HFS+ -format UDZO -ov "$out" >/dev/null
  rm -f "${out%.dmg}.zip"
  /usr/bin/ditto -c -k --keepParent "$app" "${out%.dmg}.zip"
  printf '%s\n' "$out"
}

package "$1" "$2" "$3"
