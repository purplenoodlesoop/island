#!/bin/sh
# Puts the Kelp library of the apps and the Go they have today into one Go module:
# build.sh <directory>. Then, in the directory:
#
#     go test .              compares them on random packets; -seed, -packets
#     go test ./todaytests   runs today's own tests against the Kelp library
#     go test -bench . .     measures them
#
# The Go here stands in `_go`, since it belongs to that module and not to this one.
set -eu
out=$1
here=$(cd "$(dirname "$0")" && pwd)
top=$(cd "$here/../.." && pwd)
today=$(cd "$top/.." && pwd)
apple=$today/mobile/macos/WireGuardKit/Sources/WireGuardKitGo
android=$today/mobile/packages/island_tunnel/go
mkdir -p "$out/today" "$out/todaytests"
cp "$apple/go.mod" "$apple/go.sum" "$out/"
chmod u+w "$out/go.mod" "$out/go.sum"
for file in edge.go dns.go; do
  sed 's/^package main$/package today/' "$android/$file" > "$out/today/$file"
done
cp "$here/_go/today.go" "$out/today/today.go"
for file in edge_test.go dns_test.go; do
  sed 's/^package main$/package todaytests/' "$android/$file" > "$out/todaytests/$file"
done
cp "$here/_go/shim.go" "$out/todaytests/shim.go"
cp "$here/_go/compare_test.go" "$top/Island/Apps/_go/edge.go" "$out/"
printf 'package main\n\nfunc main() {}\n' > "$out/main.go"
cd "$top"
for part in tunnel parts; do
  cp -R "$(nix build --no-link --print-out-paths "$today#apps-$part")/." "$out/$part"
  chmod -R u+w "$out/$part"
done
