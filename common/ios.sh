#!/bin/bash
# Shared helpers for iOS 15 arm64 RootHide cross-compilation on macOS.
set -euo pipefail

ios_init() {
  ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
  SDK=$(xcrun --sdk iphoneos --show-sdk-path)
  SHIM_INC="$ROOT/common/sdk-shim"
  TARGET_FLAGS="-arch arm64 -isysroot $SDK -miphoneos-version-min=15.0 -isystem $SHIM_INC"
  case "$(uname -m)" in
    arm64) BUILD_TRIPLET="aarch64-apple-darwin$(uname -r)" ;;
    x86_64) BUILD_TRIPLET="x86_64-apple-darwin$(uname -r)" ;;
    *) echo "Unsupported build machine" >&2; return 1 ;;
  esac
  IOS_HOST_TRIPLET="aarch64-apple-darwin21.5.0"
  NCPU=$(sysctl -n hw.ncpu 2>/dev/null || echo 4)
  SYMREDIRECT="$ROOT/build/symredirect"
  ENTITLEMENTS="$ROOT/common/entitlements.plist"
  mkdir -p "$ROOT/build" "$ROOT/build/dl"

  # Fail fast if Xcode iPhoneOS SDK blocks POSIX process APIs needed by CLI tools.
  local probe_c="$ROOT/build/sdk-probe.c"
  local probe_bin="$ROOT/build/sdk-probe"
  cat > "$probe_c" <<'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
int main(void) {
  pid_t p = fork();
  if (p == 0) _exit(0);
  (void)vfork;
  (void)system;
  (void)popen;
  return 0;
}
EOF
  clang $TARGET_FLAGS -O2 "$probe_c" -o "$probe_bin"
  rm -f "$probe_c" "$probe_bin"
}

fetch_git_sha() {
  local dest="$1" repo="$2" sha="$3"
  if [ -d "$dest/.git" ] && [ "$(git -C "$dest" rev-parse HEAD 2>/dev/null || true)" = "$sha" ]; then
    return 0
  fi
  rm -rf "$dest"
  git init -q "$dest"
  git -C "$dest" fetch -q --depth=1 "https://github.com/$repo.git" "$sha"
  git -C "$dest" checkout -q --detach FETCH_HEAD
  test "$(git -C "$dest" rev-parse HEAD)" = "$sha"
}

verify_sha256() {
  local out="$1" manifest="$2"
  local file dir digest
  file=$(basename "$out")
  dir=$(dirname "$out")
  if [ -z "$manifest" ] || [ ! -f "$manifest" ]; then
    echo "Missing SHA256SUMS manifest for $file: ${manifest:-<unset>}" >&2
    return 1
  fi
  digest=$(awk -v n="$file" '$2==n {print $1}' "$manifest")
  if [[ ! "$digest" =~ ^[a-f0-9]{64}$ ]]; then
    echo "Missing or invalid SHA256 entry for $file in $manifest" >&2
    return 1
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$dir" && printf '%s  %s\n' "$digest" "$file" | sha256sum -c - >/dev/null)
  else
    (cd "$dir" && printf '%s  %s\n' "$digest" "$file" | shasum -a 256 -c - >/dev/null)
  fi
}

fetch_url() {
  local url="$1" out="$2" manifest="${3:-${SHA256SUMS:-}}"
  if [ -z "$manifest" ]; then
    local caller_dir
    caller_dir=$(cd "$(dirname "$0")" && pwd)
    if [ -f "$caller_dir/SHA256SUMS" ]; then
      manifest="$caller_dir/SHA256SUMS"
    fi
  fi
  if [ -s "$out" ]; then
    if verify_sha256 "$out" "$manifest"; then
      return 0
    fi
    echo "Cached archive checksum mismatch for $(basename "$out"), re-downloading..." >&2
    rm -f "$out"
  fi
  local tmp="${out}.tmp.$$"
  curl -fsSL --retry 3 --retry-delay 2 "$url" -o "$tmp"
  mv -f "$tmp" "$out"
  if ! verify_sha256 "$out" "$manifest"; then
    rm -f "$out"
    return 1
  fi
}

build_symredirect() {
  local sha="$1"
  fetch_git_sha "$ROOT/build/roothide" "roothide/libroothide" "$sha"
  if [ ! -x "$SYMREDIRECT" ]; then
    clang++ -std=c++11 "$ROOT/build/roothide/symredirect.cpp" -o "$SYMREDIRECT"
  fi
}

build_openssl() {
  local prefix="$1" ver="$2"
  local marker="$prefix/.openssl-$ver.done"
  [ -f "$marker" ] && return 0
  local tar="$ROOT/build/dl/openssl-$ver.tar.gz"
  local src="$ROOT/build/deps-src/openssl-$ver"
  fetch_url "https://github.com/openssl/openssl/releases/download/openssl-$ver/openssl-$ver.tar.gz" "$tar"
  rm -rf "$src" && mkdir -p "$ROOT/build/deps-src"
  tar -xzf "$tar" -C "$ROOT/build/deps-src"
  (
    cd "$src"
    ./Configure ios64-xcrun \
      -miphoneos-version-min=15.0 \
      no-shared no-dso no-tests no-apps no-docs \
      --prefix="$prefix" \
      --openssldir=/etc/ssl
    make -j"$NCPU" build_libs
    make install_dev
  )
  touch "$marker"
}

build_sqlite_lib() {
  local prefix="$1" year="$2" vernum="$3" ver="$4"
  local marker="$prefix/.sqlite-$ver.done"
  [ -f "$marker" ] && return 0
  local tar="$ROOT/build/dl/sqlite-autoconf-$vernum.tar.gz"
  local src="$ROOT/build/deps-src/sqlite-autoconf-$vernum"
  fetch_url "https://www.sqlite.org/$year/sqlite-autoconf-$vernum.tar.gz" "$tar"
  rm -rf "$src" && mkdir -p "$ROOT/build/deps-src" "$prefix/include" "$prefix/lib/pkgconfig"
  tar -xzf "$tar" -C "$ROOT/build/deps-src"
  local defs=(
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
  )
  ccache clang $TARGET_FLAGS -O2 -g0 -fPIC "${defs[@]}" -c "$src/sqlite3.c" -o "$src/sqlite3.o"
  xcrun ar rcs "$prefix/lib/libsqlite3.a" "$src/sqlite3.o"
  cp "$src/sqlite3.h" "$src/sqlite3ext.h" "$prefix/include/"
  cat > "$prefix/lib/pkgconfig/sqlite3.pc" <<EOF
prefix=$prefix
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: SQLite
Description: SQL database engine
Version: $ver
Libs: -L\${libdir} -lsqlite3 -lm
Cflags: -I\${includedir}
EOF
  touch "$marker"
}

build_expat() {
  local prefix="$1" tag="$2" ver="$3"
  local marker="$prefix/.expat-$ver.done"
  [ -f "$marker" ] && return 0
  local tar="$ROOT/build/dl/expat-$ver.tar.xz"
  local src="$ROOT/build/deps-src/expat-$ver"
  fetch_url "https://github.com/libexpat/libexpat/releases/download/$tag/expat-$ver.tar.xz" "$tar"
  rm -rf "$src" && mkdir -p "$ROOT/build/deps-src"
  tar -xJf "$tar" -C "$ROOT/build/deps-src"
  (
    cd "$src"
    CC="ccache clang $TARGET_FLAGS" \
    CFLAGS="-O2 -g0" \
    LDFLAGS="$TARGET_FLAGS" \
    AR="xcrun ar" RANLIB="xcrun ranlib" \
    ./configure \
      --build="$BUILD_TRIPLET" \
      --host="$IOS_HOST_TRIPLET" \
      --prefix="$prefix" \
      --disable-shared --enable-static \
      --without-xmlwf --without-examples --without-tests --without-docbook
    make -j"$NCPU"
    make install
  )
  touch "$marker"
}

build_pcre2() {
  local prefix="$1" ver="$2"
  local marker="$prefix/.pcre2-$ver.done"
  [ -f "$marker" ] && return 0
  local tar="$ROOT/build/dl/pcre2-$ver.tar.bz2"
  local src="$ROOT/build/deps-src/pcre2-$ver"
  fetch_url "https://github.com/PCRE2Project/pcre2/releases/download/pcre2-$ver/pcre2-$ver.tar.bz2" "$tar"
  rm -rf "$src" && mkdir -p "$ROOT/build/deps-src"
  tar -xjf "$tar" -C "$ROOT/build/deps-src"
  (
    cd "$src"
    # Disable PCRE2 JIT on iOS 15 to avoid RWX mmap/SIGBUS in git grep -P.
    CC="ccache clang $TARGET_FLAGS" \
    CFLAGS="-O2 -g0" \
    LDFLAGS="$TARGET_FLAGS" \
    AR="xcrun ar" RANLIB="xcrun ranlib" \
    ./configure \
      --build="$BUILD_TRIPLET" \
      --host="$IOS_HOST_TRIPLET" \
      --prefix="$prefix" \
      --disable-shared --enable-static \
      --disable-pcre2-16 --disable-pcre2-32 \
      --disable-pcre2grep-callout --disable-jit
    make -j"$NCPU"
    make install
  )
  touch "$marker"
}

build_curl() {
  local prefix="$1" ver="$2"
  local marker="$prefix/.curl-$ver.done"
  [ -f "$marker" ] && return 0
  local tar="$ROOT/build/dl/curl-$ver.tar.xz"
  local src="$ROOT/build/deps-src/curl-$ver"
  fetch_url "https://curl.se/download/curl-$ver.tar.xz" "$tar"
  rm -rf "$src" && mkdir -p "$ROOT/build/deps-src"
  tar -xJf "$tar" -C "$ROOT/build/deps-src"
  (
    cd "$src"
    PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig" \
    PKG_CONFIG_PATH="" \
    CC="ccache clang $TARGET_FLAGS" \
    CFLAGS="-O2 -g0 -I$prefix/include" \
    LDFLAGS="$TARGET_FLAGS -L$prefix/lib" \
    LIBS="-lssl -lcrypto -lz" \
    AR="xcrun ar" RANLIB="xcrun ranlib" \
    ./configure \
      --build="$BUILD_TRIPLET" \
      --host="$IOS_HOST_TRIPLET" \
      --prefix="$prefix" \
      --disable-shared --enable-static \
      --with-openssl="$prefix" \
      --with-zlib \
      --with-ca-bundle=/etc/ssl/cert.pem \
      --with-ca-path=/etc/ssl/certs \
      --without-libpsl --without-libidn2 --without-nghttp2 \
      --without-brotli --without-zstd --without-librtmp --without-libssh2 \
      --disable-ldap --disable-ldaps --disable-rtsp --disable-dict \
      --disable-telnet --disable-tftp --disable-pop3 --disable-smb \
      --disable-smtp --disable-gopher --disable-mqtt --disable-manual \
      --disable-docs --disable-curldebug --disable-ares --disable-libcurl-option
    make -j"$NCPU"
    make install
  )
  touch "$marker"
}

build_libffi() {
  local prefix="$1" ver="$2"
  local marker="$prefix/.libffi-$ver.done"
  [ -f "$marker" ] && return 0
  local tar="$ROOT/build/dl/libffi-$ver.tar.gz"
  local src="$ROOT/build/deps-src/libffi-$ver"
  fetch_url "https://github.com/libffi/libffi/releases/download/v$ver/libffi-$ver.tar.gz" "$tar"
  rm -rf "$src" && mkdir -p "$ROOT/build/deps-src"
  tar -xzf "$tar" -C "$ROOT/build/deps-src"
  (
    cd "$src"
    CC="ccache clang $TARGET_FLAGS" \
    CFLAGS="-O2 -g0 -fPIC" \
    LDFLAGS="$TARGET_FLAGS" \
    AR="xcrun ar" RANLIB="xcrun ranlib" \
    ./configure \
      --build="$BUILD_TRIPLET" \
      --host="$IOS_HOST_TRIPLET" \
      --prefix="$prefix" \
      --disable-shared --enable-static --disable-docs
    make -j"$NCPU"
    make install
  )
  touch "$marker"
}

build_xz() {
  local prefix="$1" ver="$2"
  local marker="$prefix/.xz-$ver.done"
  [ -f "$marker" ] && return 0
  local tar="$ROOT/build/dl/xz-$ver.tar.xz"
  local src="$ROOT/build/deps-src/xz-$ver"
  fetch_url "https://github.com/tukaani-project/xz/releases/download/v$ver/xz-$ver.tar.xz" "$tar"
  rm -rf "$src" && mkdir -p "$ROOT/build/deps-src"
  tar -xJf "$tar" -C "$ROOT/build/deps-src"
  (
    cd "$src"
    CC="ccache clang $TARGET_FLAGS" \
    CFLAGS="-O2 -g0 -fPIC" \
    LDFLAGS="$TARGET_FLAGS" \
    AR="xcrun ar" RANLIB="xcrun ranlib" \
    ./configure \
      --build="$BUILD_TRIPLET" \
      --host="$IOS_HOST_TRIPLET" \
      --prefix="$prefix" \
      --disable-shared --enable-static \
      --disable-xz --disable-xzdec --disable-lzmadec --disable-lzmainfo \
      --disable-scripts --disable-doc --disable-nls
    make -j"$NCPU"
    make install
  )
  touch "$marker"
}

build_bzip2() {
  local prefix="$1" ver="$2"
  local marker="$prefix/.bzip2-$ver.done"
  [ -f "$marker" ] && return 0
  local tar="$ROOT/build/dl/bzip2-$ver.tar.gz"
  local src="$ROOT/build/deps-src/bzip2-$ver"
  fetch_url "https://sourceware.org/pub/bzip2/bzip2-$ver.tar.gz" "$tar"
  rm -rf "$src" && mkdir -p "$ROOT/build/deps-src" "$prefix/include" "$prefix/lib"
  tar -xzf "$tar" -C "$ROOT/build/deps-src"
  (
    cd "$src"
    for f in blocksort huffman crctable randtable compress decompress bzlib; do
      ccache clang $TARGET_FLAGS -O2 -g0 -fPIC -D_FILE_OFFSET_BITS=64 -c "$f.c" -o "$f.o"
    done
    xcrun ar rcs "$prefix/lib/libbz2.a" blocksort.o huffman.o crctable.o randtable.o compress.o decompress.o bzlib.o
    cp bzlib.h "$prefix/include/"
  )
  touch "$marker"
}

# Preserve symlinks and executable permissions across the CI handoff.
stage_for_dpkg() {
  local stage=$1 dest=$2
  mkdir -p "$dest"
  COPYFILE_DISABLE=1 tar -C "$stage" -czf "$dest/payload.tar.gz" .
  if [ "${STAGE_ONLY:-0}" != 1 ]; then
    bash "$ROOT/scripts/package.sh" "$dest"
  fi
}
