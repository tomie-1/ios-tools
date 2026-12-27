#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source nodejs/versions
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
python3 nodejs/finalize.py "$stage/usr"
otool -L "$bin" | tee dist/links.txt
xcrun vtool -show-build "$bin" | tee dist/platform.txt
grep -Eq 'platform +IOS$' dist/platform.txt
grep -Eq 'minos +15\.0(\.0)?$' dist/platform.txt
grep -Fq '@loader_path/.jbroot/usr/lib/libvrootapi.dylib' dist/links.txt
awk 'NR>1 && $1 !~ /^\/(usr\/lib|System\/Library)\// && $1 != "@loader_path/.jbroot/usr/lib/libvrootapi.dylib" {print "Unknown library", $1; exit 1}' dist/links.txt
mkdir -p "$stage/DEBIAN" "$stage/usr/share/doc/nodejs"
cp build/node/LICENSE "$stage/usr/share/doc/nodejs/copyright"
version=$NODE_VERSION-$REVISION
cat > "$stage/DEBIAN/control" <<CONTROL
Package: nodejs
Name: Node.js LTS (RootHide)
Version: $version
Architecture: iphoneos-arm64e
Section: Development
Maintainer: tomie-1 <tomie-1@users.noreply.github.com>
Depends: firmware (>= 15.0), roothide (>= 0.1.0), libiosexec1 (>= 1.3.1-2), coreutils, dash
Provides: npm (= $NPM_VERSION)
Conflicts: npm, nodejs-lts
Description: Node.js for RootHide with npm, npx and headers.
 Native iOS arm64 build with V8 JIT/WASM, full ICU, Inspector, and SQLite.
CONTROL
deb=dist/nodejs_${version}_iphoneos-arm64e.deb
COPYFILE_DISABLE=1 dpkg-deb --root-owner-group -Zxz -b "$stage" "$deb"
dpkg-deb -I "$deb"
dpkg-deb -c "$deb" > dist/files.txt
(cd dist && shasum -a 256 "$(basename "$deb")" > SHA256SUMS)
