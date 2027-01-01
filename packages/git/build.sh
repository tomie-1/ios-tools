#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/../../common/ios.sh"
ios_init
source "$ROOT/packages/git/versions"
SHA256SUMS="$ROOT/packages/git/SHA256SUMS"
build_symredirect "$ROOTHIDE_SHA"

DEPS="$ROOT/build/deps-git"
mkdir -p "$DEPS"
build_openssl "$DEPS" "$OPENSSL_VERSION"
build_expat "$DEPS" "$EXPAT_TAG" "$EXPAT_VERSION"
build_pcre2 "$DEPS" "$PCRE2_VERSION"
build_curl "$DEPS" "$CURL_VERSION"

git_tar="$ROOT/build/dl/git-$VERSION.tar.xz"
fetch_url "https://www.kernel.org/pub/software/scm/git/git-$VERSION.tar.xz" "$git_tar"

work="$ROOT/build/git-src"
out="$ROOT/build/git-out"
rm -rf "$work" "$out"
mkdir -p "$work" "$out"
tar -xJf "$git_tar" -C "$work" --strip-components=1

cd "$work"
python3 "$ROOT/packages/git/prepare.py"

cat > config.mak <<EOF
uname_S = Darwin
uname_M = arm64
uname_R = 21.5.0
CC = ccache clang $TARGET_FLAGS
AR = xcrun ar
prefix = /usr
sysconfdir = /etc
SHELL_PATH = /bin/sh
DEFAULT_PAGER = less
NO_APPLE_COMMON_CRYPTO = YesPlease
OPENSSLDIR = $DEPS
NEEDS_SSL_WITH_CRYPTO = YesPlease
NEEDS_CRYPTO_WITH_SSL = YesPlease
EXPATDIR = $DEPS
USE_LIBPCRE2 = YesPlease
LIBPCREDIR = $DEPS
CURL_CONFIG = $DEPS/bin/curl-config
CURL_CFLAGS = -DCURL_STATICLIB -I$DEPS/include
CURL_LDFLAGS = -L$DEPS/lib -lcurl -lssl -lcrypto -lz
NO_GETTEXT = YesPlease
NO_TCLTK = YesPlease
NO_PERL = YesPlease
NO_PYTHON = YesPlease
NO_RUST = YesPlease
INSTALL_SYMLINKS = YesPlease
NO_INSTALL_HARDLINKS = YesPlease
RUNTIME_PREFIX = YesPlease
NO_DARWIN_PORTS = YesPlease
NO_FINK = YesPlease
USE_HOMEBREW_LIBICONV =
NEEDS_GOOD_LIBICONV =
CFLAGS = -O2 -g0 $TARGET_FLAGS -I$DEPS/include
LDFLAGS = $TARGET_FLAGS -L$DEPS/lib -Wl,-headerpad,0x1000
EOF

if [ "${PREFLIGHT:-false}" = true ]; then
  echo "Git $VERSION preflight OK"
  exit 0
fi

make -k -j"$NCPU" all
make DESTDIR="$out" install
