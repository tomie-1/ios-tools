#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/../../common/ios.sh"
ios_init
cd "$ROOT"
source packages/nodejs/versions
dist="$ROOT/dist/nodejs"
mkdir -p "$dist"
stage=$(mktemp -d "$PWD/build/pkg.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
(cd build/node && python3 tools/install.py install --dest-dir "$stage" --prefix /usr --silent)
bin=$stage/usr/bin/node
test -x "$bin"
for cmd in npm npx; do
  test -L "$stage/usr/bin/$cmd"
  test -x "$stage/usr/bin/$cmd"
done
test -f "$stage/usr/include/node/node.h"
python3 common/finalize.py --symredirect "$SYMREDIRECT" --entitlements "$ENTITLEMENTS" \
  --report-dir "$dist" --bin "$bin"
mkdir -p "$stage/DEBIAN" "$stage/usr/share/doc/nodejs"
cp build/node/LICENSE "$stage/usr/share/doc/nodejs/copyright"
PACKAGE_VERSION="${VERSION}${REVISION:+-$REVISION}"
sed -e "s/@VERSION@/$PACKAGE_VERSION/g" -e "s/@NPM_VERSION@/$NPM_VERSION/g" \
  packages/nodejs/control.in > "$stage/DEBIAN/control"
stage_for_dpkg "$stage" "$dist"
