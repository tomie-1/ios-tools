#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/../../common/ios.sh"
ios_init
source "$ROOT/packages/curl/versions"
build_symredirect "$ROOTHIDE_SHA"

prefix="$ROOT/build/deps-curl"
src="$ROOT/build/curl-src"
mkdir -p "$prefix"/{include,lib,licenses} "$src"
fetch() {
  local file=$1 url=$2 digest
  digest=$(awk -v n="$file" '$2==n {print $1}' "$ROOT/packages/curl/SHA256SUMS")
  [[ "$digest" =~ ^[a-f0-9]{64}$ ]]
  fetch_url "$url" "$ROOT/build/dl/$file"
  (cd "$ROOT/build/dl" && echo "$digest  $file" | shasum -a 256 -c -)
  if [[ $# -gt 2 ]]; then
    mkdir -p "$src/$3"
    tar -xf "$ROOT/build/dl/$file" -C "$src/$3" --strip-components=1
  fi
}
fetch "curl-$VERSION.tar.xz" "https://curl.se/download/curl-$VERSION.tar.xz" curl
if [[ ! -f "$prefix/.openssl-$OPENSSL_VERSION.done" ]]; then
  fetch "openssl-$OPENSSL_VERSION.tar.gz" "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VERSION/openssl-$OPENSSL_VERSION.tar.gz"
  build_openssl "$prefix" "$OPENSSL_VERSION"
  cp "$ROOT/build/deps-src/openssl-$OPENSSL_VERSION/LICENSE.txt" "$prefix/licenses/OpenSSL"
fi

# Use target-only search paths. Never load Homebrew's host libraries.
autoconf_ios() {
  env PKG_CONFIG_PATH= PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig" \
    CC="ccache clang $TARGET_FLAGS" CXX="ccache clang++ $TARGET_FLAGS" \
    CFLAGS="-O2 -g0" CPPFLAGS="-I$prefix/include" \
    LDFLAGS="$TARGET_FLAGS -L$prefix/lib -Wl,-headerpad,0x1000" \
    AR="$(xcrun --find ar)" RANLIB="$(xcrun --find ranlib)" \
    ./configure --build="$BUILD_TRIPLET" --host="$IOS_HOST_TRIPLET" \
      --prefix="$prefix" --disable-shared --enable-static "$@"
}
cmake_ios() {
  cmake -S "$1" -B "$1/out" -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
    -DCMAKE_OSX_SYSROOT="$SDK" -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DBUILD_SHARED_LIBS=OFF "${@:2}"
  cmake --build "$1/out" --parallel "$NCPU"
  cmake --install "$1/out"
}

if [[ ! -f "$prefix/licenses/nghttp2" ]]; then
  fetch "nghttp2-$NGHTTP2_VERSION.tar.xz" "https://github.com/nghttp2/nghttp2/releases/download/v$NGHTTP2_VERSION/nghttp2-$NGHTTP2_VERSION.tar.xz" nghttp2
  (cd "$src/nghttp2" && autoconf_ios --enable-lib-only && make -C lib -j"$NCPU" && make -C lib install)
  cp "$src/nghttp2/COPYING" "$prefix/licenses/nghttp2"
fi
if [[ ! -f "$prefix/licenses/libssh2" ]]; then
  fetch "libssh2-$LIBSSH2_VERSION.tar.xz" "https://libssh2.org/download/libssh2-$LIBSSH2_VERSION.tar.xz" libssh2
  (cd "$src/libssh2" && autoconf_ios --with-crypto=openssl --with-libssl-prefix="$prefix" --with-libz --disable-examples-build && make -C src -j"$NCPU" && make -C src install)
  cp "$src/libssh2/include/"*.h "$prefix/include/"
  cp "$src/libssh2/COPYING" "$prefix/licenses/libssh2"
fi
if [[ ! -f "$prefix/licenses/brotli" ]]; then
  fetch "brotli-$BROTLI_VERSION.tar.gz" "https://codeload.github.com/google/brotli/tar.gz/refs/tags/v$BROTLI_VERSION" brotli
  cmake_ios "$src/brotli" -DBROTLI_BUILD_TOOLS=OFF -DBROTLI_DISABLE_TESTS=ON
  cp "$src/brotli/LICENSE" "$prefix/licenses/brotli"
fi
if [[ ! -f "$prefix/licenses/zstd" ]]; then
  fetch "zstd-$ZSTD_VERSION.tar.gz" "https://github.com/facebook/zstd/releases/download/v$ZSTD_VERSION/zstd-$ZSTD_VERSION.tar.gz" zstd
  cmake_ios "$src/zstd/build/cmake" -DZSTD_BUILD_PROGRAMS=OFF -DZSTD_BUILD_SHARED=OFF -DZSTD_BUILD_STATIC=ON -DZSTD_BUILD_TESTS=OFF
  cp "$src/zstd/LICENSE" "$prefix/licenses/zstd"
fi
if [[ ! -f "$prefix/licenses/libidn2" ]] || nm -u "$prefix/lib/libidn2.a" 2>/dev/null | grep -qw '_strchrnul'; then
  rm -rf "$src/idn2" "$prefix/lib/libidn2.a" "$prefix/licenses/libidn2"
  fetch "libidn2-$IDN2_VERSION.tar.gz" "https://ftp.gnu.org/gnu/libidn/libidn2-$IDN2_VERSION.tar.gz" idn2
  (
    cd "$src/idn2"
    # iOS 15.5 lacks strchrnul (added in iOS 18.4); force gnulib fallback instead of weak-linking it from Xcode 26 SDK.
    ac_cv_func_strchrnul=no autoconf_ios --disable-nls --with-included-libunistring
    for sub in gl unistring lib; do make -C "$sub" -j"$NCPU"; done
    make -C lib install
  )
  cp "$src/idn2/COPYING.LESSERv3" "$prefix/licenses/libidn2"
  cp "$src/idn2/COPYING" "$prefix/licenses/GPLv3"
  cp "$src/idn2/COPYING.unicode" "$prefix/licenses/Unicode"
fi

cd "$src/curl"
python3 "$ROOT/packages/curl/prepare.py"
LIBS="-lbrotlicommon -lssl -lcrypto -lz -liconv" autoconf_ios \
  --prefix=/usr --with-openssl="$prefix" --with-zlib \
  --with-brotli="$prefix" --with-zstd="$prefix" --with-nghttp2="$prefix" \
  --with-libidn2="$prefix" --with-libssh2="$prefix" \
  --with-ca-bundle=/etc/ssl/cert.pem --without-ca-path --enable-threaded-resolver \
  --enable-ipv6 --enable-proxy --disable-ldap --disable-ldaps --without-libpsl \
  --disable-docs
for feature in USE_OPENSSL USE_NGHTTP2 USE_LIBSSH2 HAVE_LIBIDN2 HAVE_BROTLI HAVE_ZSTD USE_RESOLV_THREADED; do
  grep -Eq "^#define $feature 1$" lib/curl_config.h || {
    echo "Missing curl feature: $feature" >&2
    exit 1
  }
done
if [[ "${PREFLIGHT:-false}" != true ]]; then
  make -j"$NCPU"
  test -x src/curl
fi
