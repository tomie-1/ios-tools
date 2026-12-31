#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
source packages/nodejs/versions
mkdir -p build
fetch() {
  local path=build/$1
  if [ -e "$path" ]; then
    echo "Use a fresh build directory. Existing checkout: $path" >&2
    exit 1
  fi
  git init -q "$path"
  git -C "$path" fetch -q --depth=1 "https://github.com/$2.git" "$3"
  git -C "$path" checkout -q --detach FETCH_HEAD
  test "$(git -C "$path" rev-parse HEAD)" = "$3"
}
fetch roothide roothide/libroothide "$ROOTHIDE_SHA"
clang++ -std=c++11 build/roothide/symredirect.cpp -o build/symredirect
fetch node nodejs/node "$NODE_SHA"
"$root/packages/nodejs/prepare.sh" build/node
cd build/node
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
target="-arch arm64 -isysroot $sdk -miphoneos-version-min=15.0"
export CC="ccache clang $target" CXX="ccache clang++ -std=gnu++20 $target"
export CC_host="ccache clang" CXX_host="ccache clang++ -std=gnu++20"
export LDFLAGS="$target -Wl,-headerpad,0x1000"
export GYP_DEFINES="target_arch=arm64 host_arch=arm64 host_os=mac target_os=ios"
python3 configure --prefix=/usr --dest-os=ios --dest-cpu=arm64 --cross-compiling \
  --with-intl=full-icu --without-node-snapshot --without-node-code-cache \
  --without-corepack --openssl-no-asm
if [ "${PREFLIGHT:-false}" != true ]; then make -j2; fi
