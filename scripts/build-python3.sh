#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/lib-ios-common.sh"
ios_init
source "$ROOT/python3/versions"
build_symredirect "$ROOTHIDE_SHA"

DEPS="$ROOT/build/deps-python3"
mkdir -p "$DEPS"
build_openssl "$DEPS" "$OPENSSL_VERSION"
build_sqlite_lib "$DEPS" "$SQLITE_YEAR" "$SQLITE_VERNUM" "$SQLITE_VERSION"
build_libffi "$DEPS" "$LIBFFI_VERSION"
build_xz "$DEPS" "$XZ_VERSION"
build_bzip2 "$DEPS" "$BZIP2_VERSION"

py_tar="$ROOT/build/dl/Python-$PYTHON_VERSION.tar.xz"
fetch_url "https://www.python.org/ftp/python/$PYTHON_VERSION/Python-$PYTHON_VERSION.tar.xz" "$py_tar"

src="$ROOT/build/python-src"
host_dir="$ROOT/build/python-host"
ios_dir="$ROOT/build/python-ios"
out="$ROOT/build/python3-out"
rm -rf "$src" "$ios_dir" "$out"
mkdir -p "$src" "$host_dir" "$ios_dir" "$out"
tar -xJf "$py_tar" -C "$src" --strip-components=1

(cd "$src" && python3 "$ROOT/python3/prepare.py")

# 1. Build native macOS host python of the exact same 3.13.9 version for --with-build-python.
if [ ! -x "$host_dir/python.exe" ] && [ ! -x "$host_dir/python" ]; then
  rm -rf "$host_dir" && mkdir -p "$host_dir"
  (
    cd "$host_dir"
    CC="ccache clang" \
    "$src/configure" --disable-test-modules --without-ensurepip
    make -j"$NCPU"
  )
fi
if [ -x "$host_dir/python.exe" ]; then
  BUILD_PY="$host_dir/python.exe"
else
  BUILD_PY="$host_dir/python"
fi

# 2. Cross-compile iOS 15 arm64 CLI Python.
cd "$ios_dir"
unset MACOSX_DEPLOYMENT_TARGET || true
PKG_CONFIG_LIBDIR="$DEPS/lib/pkgconfig" \
PKG_CONFIG_PATH="" \
CC="ccache clang $TARGET_FLAGS" \
CXX="ccache clang++ $TARGET_FLAGS" \
AR="xcrun ar" \
RANLIB="xcrun ranlib" \
CFLAGS="-O2 -g0 -I$DEPS/include" \
CPPFLAGS="-I$DEPS/include" \
LDFLAGS="$TARGET_FLAGS -L$DEPS/lib -Wl,-headerpad,0x1000" \
LIBFFI_INCLUDEDIR="$DEPS/include" \
LIBFFI_CFLAGS="-I$DEPS/include" \
LIBFFI_LIBS="$DEPS/lib/libffi.a" \
LIBLZMA_CFLAGS="-I$DEPS/include" \
LIBLZMA_LIBS="$DEPS/lib/liblzma.a" \
BZIP2_CFLAGS="-I$DEPS/include" \
BZIP2_LIBS="$DEPS/lib/libbz2.a" \
LIBSQLITE3_CFLAGS="-I$DEPS/include" \
LIBSQLITE3_LIBS="$DEPS/lib/libsqlite3.a -lm" \
ZLIB_CFLAGS="" \
ZLIB_LIBS="-lz" \
OPENSSL_INCLUDES="-I$DEPS/include" \
OPENSSL_LDFLAGS="-L$DEPS/lib" \
OPENSSL_LIBS="$DEPS/lib/libssl.a $DEPS/lib/libcrypto.a" \
"$src/configure" \
  --build="$BUILD_TRIPLET" \
  --host="$IOS_HOST_TRIPLET" \
  --with-build-python="$BUILD_PY" \
  --prefix=/usr \
  --enable-ipv6 \
  --disable-shared \
  --disable-test-modules \
  --without-ensurepip \
  --with-openssl="$DEPS" \
  --with-openssl-rpath=no \
  --with-system-ffi \
  --enable-loadable-sqlite-extensions \
  --with-readline=no \
  ac_cv_file__dev_ptmx=yes \
  ac_cv_file__dev_ptc=no \
  ac_cv_working_tzset=yes \
  ac_cv_buggy_getaddrinfo=no \
  ac_cv_func_sendfile=no \
  ac_cv_func_mkfifoat=no \
  ac_cv_func_mknodat=no \
  ac_cv_func_fexecve=no \
  ac_cv_func_utimensat=yes \
  ac_cv_func_futimens=yes \
  ac_cv_func_getentropy=yes \
  py_cv_module__scproxy=n/a

if [ "${PREFLIGHT:-false}" = true ]; then
  echo "Python $PYTHON_VERSION preflight OK"
  exit 0
fi

make -j"$NCPU"
make DESTDIR="$out" install
