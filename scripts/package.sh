#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
cd "${1:?Usage: package.sh dist/TOOL}"
tool=$(basename "$PWD")
case "$tool" in
  nodejs|git|curl|sqlite3|python3) ;;
  *) echo "Unknown package directory: $tool" >&2; exit 1 ;;
esac
source "$repo/packages/$tool/versions"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
tar --no-same-owner -xzf payload.tar.gz -C "$stage"
field() { sed -n "s/^$1: //p" "$root/DEBIAN/control"; }
if [[ "$tool" == python3 ]]; then
  roots=("$stage/libpython$PYTHON_MINOR" "$stage/python$PYTHON_MINOR" "$stage/python3")
  entries=("$stage"/*)
  [[ ${#entries[@]} == 3 ]]
else
  roots=("$stage")
fi
debs=()
: > files.txt
for root in "${roots[@]}"; do
  chmod 0755 "$root" "$root/DEBIAN"
  name=$(field Package)
  version=$(field Version)
  arch=$(field Architecture)
  expected=$tool
  if [[ "$tool" == python3 ]]; then expected=$(basename "$root"); fi
  if [[ "$name" != "$expected" || "$arch" != iphoneos-arm64e || "$version" != "$VERSION" ]]; then
    echo "Unexpected metadata: $name $version $arch (expected $expected $VERSION iphoneos-arm64e)" >&2
    exit 1
  fi
  deb="${name}_${version}_${arch}.deb"
  dpkg-deb --root-owner-group -Zxz -b "$root" "$deb"
  dpkg-deb -I "$deb"
  printf '=== %s ===\n' "$deb" >> files.txt
  dpkg-deb -c "$deb" >> files.txt
  debs+=("$deb")
done
if command -v sha256sum >/dev/null; then
  sha256sum "${debs[@]}" > SHA256SUMS
else
  shasum -a 256 "${debs[@]}" > SHA256SUMS
fi
