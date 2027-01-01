#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/../../common/ios.sh"
ios_init
source "$ROOT/packages/sqlite3/versions"

mkdir -p "$ROOT/dist/sqlite3" "$ROOT/build"
stage=$(mktemp -d "$ROOT/build/pkg-sqlite3.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
cp -a "$ROOT/build/sqlite3-out/usr" "$stage/usr"
test -x "$stage/usr/bin/sqlite3"
test -x "$stage/usr/bin/sqldiff"

python3 "$ROOT/common/finalize.py" \
  --symredirect "$SYMREDIRECT" \
  --entitlements "$ENTITLEMENTS" \
  --report-dir "$ROOT/dist/sqlite3" \
  --bin "$stage/usr/bin/sqlite3" \
  --bin "$stage/usr/bin/sqldiff"

mkdir -p "$stage/DEBIAN" "$stage/usr/share/doc/sqlite3"
cat > "$stage/usr/share/doc/sqlite3/copyright" <<'COPY'
SQLite is in the Public Domain (https://www.sqlite.org/copyright.html).
Linenoise is licensed under the BSD 2-Clause License.
COPY

PACKAGE_VERSION="${VERSION}${REVISION:+-$REVISION}"
sed "s/@VERSION@/$PACKAGE_VERSION/g" "$ROOT/packages/sqlite3/control.in" > "$stage/DEBIAN/control"
stage_for_dpkg "$stage" "$ROOT/dist/sqlite3"
