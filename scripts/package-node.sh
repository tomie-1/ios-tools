#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source packages/nodejs/versions
mkdir -p dist build
stage=$(mktemp -d "$PWD/build/pkg.XXXXXXXX")
(cd build/node && python3 tools/install.py install --dest-dir "$stage" --prefix /usr --silent)
bin=$stage/usr/bin/node
test -x "$bin"
for cmd in npm npx; do
  test -L "$stage/usr/bin/$cmd"
  test -x "$stage/usr/bin/$cmd"
done
test -f "$stage/usr/include/node/node.h"
test "$(lipo -archs "$bin")" = arm64
strip -x "$bin"
build/symredirect "$bin"
python3 packages/nodejs/sign.py "$stage/usr"
otool -L "$bin" | tee dist/links.txt
xcrun vtool -show-build "$bin" | tee dist/platform.txt
grep -Eq 'platform +IOS$' dist/platform.txt
grep -Eq 'minos +15\.0(\.0)?$' dist/platform.txt
grep -Fq '@loader_path/.jbroot/usr/lib/libvrootapi.dylib' dist/links.txt
awk 'NR>1 && $1 !~ /^\/(usr\/lib|System\/Library)\// && $1 != "@loader_path/.jbroot/usr/lib/libvrootapi.dylib" {print "Unknown library", $1; exit 1}' dist/links.txt
mkdir -p "$stage/DEBIAN" "$stage/usr/share/doc/nodejs"
cp build/node/LICENSE "$stage/usr/share/doc/nodejs/copyright"
sed -e "s/@NODE_VERSION@/$NODE_VERSION/g" -e "s/@NPM_VERSION@/$NPM_VERSION/g" \
  packages/nodejs/control.in > "$stage/DEBIAN/control"
deb=dist/nodejs_${NODE_VERSION}_iphoneos-arm64e.deb
COPYFILE_DISABLE=1 dpkg-deb --root-owner-group -Zxz -b "$stage" "$deb"
test "$(dpkg-deb -f "$deb" Package)" = nodejs
test "$(dpkg-deb -f "$deb" Version)" = "$NODE_VERSION"
test "$(dpkg-deb -f "$deb" Architecture)" = iphoneos-arm64e
dpkg-deb -I "$deb"
dpkg-deb -c "$deb" > dist/files.txt
(cd dist && shasum -a 256 "$(basename "$deb")" > SHA256SUMS)
