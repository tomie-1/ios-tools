#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/lib-ios-common.sh"
ios_init
source "$ROOT/sqlite3/versions"

mkdir -p "$ROOT/dist/sqlite3" "$ROOT/build"
stage=$(mktemp -d "$ROOT/build/pkg-sqlite3.XXXXXXXX")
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

version="${SQLITE_VERSION}-${REVISION}"
cat > "$stage/DEBIAN/control" <<CONTROL
Package: sqlite3
Name: SQLite 3 (RootHide)
Version: $version
Architecture: iphoneos-arm64e
Section: Data_Storage
Maintainer: tomie-1 <tomie-1@users.noreply.github.com>
Depends: firmware (>= 15.0), roothide (>= 0.1.0)
Description: Command-line interface for SQLite 3 (RootHide).
 Native iOS arm64 standalone build with FTS5, RTree, JSON, Math, Session,
 Geopoly, DBSTAT, zlib archive support, linenoise editing, and sqldiff.
CONTROL

deb="$ROOT/dist/sqlite3/sqlite3_${version}_iphoneos-arm64e.deb"
stage_for_dpkg "$stage" "$ROOT/dist/sqlite3"
COPYFILE_DISABLE=1 dpkg-deb --root-owner-group -Zxz -b "$stage" "$deb"
dpkg-deb -I "$deb"
dpkg-deb -c "$deb" > "$ROOT/dist/sqlite3/files.txt"
(cd "$ROOT/dist/sqlite3" && shasum -a 256 "$(basename "$deb")" > SHA256SUMS)
