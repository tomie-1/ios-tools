#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/../../common/ios.sh"
ios_init
source "$ROOT/packages/sqlite3/versions"
SHA256SUMS="$ROOT/packages/sqlite3/SHA256SUMS"
build_symredirect "$ROOTHIDE_SHA"

autoconf_tar="$ROOT/build/dl/sqlite-autoconf-$SQLITE_VERNUM.tar.gz"
src_zip="$ROOT/build/dl/sqlite-src-$SQLITE_VERNUM.zip"
fetch_url "https://www.sqlite.org/$SQLITE_YEAR/sqlite-autoconf-$SQLITE_VERNUM.tar.gz" "$autoconf_tar"
fetch_url "https://www.sqlite.org/$SQLITE_YEAR/sqlite-src-$SQLITE_VERNUM.zip" "$src_zip"
fetch_git_sha "$ROOT/build/linenoise" "antirez/linenoise" "$LINENOISE_SHA"

work="$ROOT/build/sqlite3-work"
out="$ROOT/build/sqlite3-out"
rm -rf "$work" "$out"
mkdir -p "$work/autoconf" "$work/full" "$out/usr/bin"
tar -xzf "$autoconf_tar" -C "$work/autoconf" --strip-components=1
unzip -q "$src_zip" -d "$work/full"
full_dir=$(find "$work/full" -mindepth 1 -maxdepth 1 -type d | head -n 1)

defs=(
  -DSQLITE_ENABLE_FTS5
  -DSQLITE_ENABLE_RTREE
  -DSQLITE_ENABLE_MATH_FUNCTIONS
  -DSQLITE_ENABLE_DBSTAT_VTAB
  -DSQLITE_ENABLE_STAT4
  -DSQLITE_ENABLE_COLUMN_METADATA
  -DSQLITE_ENABLE_SESSION
  -DSQLITE_ENABLE_PREUPDATE_HOOK
  -DSQLITE_ENABLE_GEOPOLY
  -DSQLITE_ENABLE_DESERIALIZE
  -DSQLITE_USE_URI=1
  -DSQLITE_THREADSAFE=1
  -DSQLITE_ENABLE_LOAD_EXTENSION=1
  -DSQLITE_HAVE_ZLIB=1
)

if [ "${PREFLIGHT:-false}" = true ]; then
  echo "SQLite $VERSION preflight OK"
  exit 0
fi

ccache clang $TARGET_FLAGS -O2 -g0 "${defs[@]}" -c "$work/autoconf/sqlite3.c" -o "$work/sqlite3.o"
ccache clang $TARGET_FLAGS -O2 -g0 -c "$ROOT/build/linenoise/linenoise.c" -o "$work/linenoise.o"
ccache clang $TARGET_FLAGS -O2 -g0 "${defs[@]}" -DHAVE_LINENOISE=1 \
  -I"$work/autoconf" -I"$ROOT/build/linenoise" \
  -c "$work/autoconf/shell.c" -o "$work/shell.o"
clang $TARGET_FLAGS -Wl,-headerpad,0x1000 \
  "$work/sqlite3.o" "$work/shell.o" "$work/linenoise.o" \
  -lz -lm -o "$out/usr/bin/sqlite3"

# Also build sqldiff for parity with standard SQLite CLI distributions.
sqldiff_inc=(-I"$work/autoconf" -I"$full_dir/src" -I"$full_dir/ext/misc")
sqldiff_srcs=("$full_dir/tool/sqldiff.c")
if [ -f "$full_dir/ext/misc/sqlite3_stdio.c" ]; then
  sqldiff_srcs+=("$full_dir/ext/misc/sqlite3_stdio.c")
elif [ -f "$full_dir/src/sqlite3_stdio.c" ]; then
  sqldiff_srcs+=("$full_dir/src/sqlite3_stdio.c")
fi
clang $TARGET_FLAGS -O2 -g0 "${defs[@]}" "${sqldiff_inc[@]}" -Wl,-headerpad,0x1000 \
  "${sqldiff_srcs[@]}" "$work/sqlite3.o" -lz -lm -o "$out/usr/bin/sqldiff"
