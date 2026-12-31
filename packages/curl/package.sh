#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/../../common/ios.sh"
ios_init
source "$ROOT/packages/curl/versions"
stage=$(mktemp -d "$ROOT/build/pkg-curl.XXXXXXXX")
dist="$ROOT/dist/curl"
src="$ROOT/build/curl-src/curl"
doc="$stage/usr/share/doc/curl"
mkdir -p "$stage/DEBIAN" "$stage/usr/bin" "$doc" "$dist"
grep -Eq "^#define LIBCURL_VERSION +\"$VERSION\"$" "$src/include/curl/curlver.h"
install -m 0755 "$src/src/curl" "$stage/usr/bin/curl"
cp "$src/COPYING" "$doc/copyright"
cp -R "$ROOT/build/deps-curl/licenses" "$doc/"
cp "$ROOT/packages/curl/SHA256SUMS" "$doc/sources.sha256"
python3 "$ROOT/common/finalize.py" \
  --symredirect "$SYMREDIRECT" --entitlements "$ENTITLEMENTS" \
  --report-dir "$dist" --bin "$stage/usr/bin/curl"
if grep -Eq '/lib(curl|crypto|ssl|ssh2|nghttp2|brotli|zstd|idn2)[^/ ]*\.dylib' "$dist/links.txt"; then
  echo 'Expected static third-party libraries' >&2
  exit 1
fi
if nm -m "$stage/usr/bin/curl" | grep -q 'weak external'; then
  echo 'Unexpected weak external symbol (may be absent on iOS 15):' >&2
  nm -m "$stage/usr/bin/curl" | grep 'weak external' >&2
  exit 1
fi
sed "s/@VERSION@/$VERSION/g" "$ROOT/packages/curl/control.in" > "$stage/DEBIAN/control"
stage_for_dpkg "$stage" "$ROOT/dist/curl"
