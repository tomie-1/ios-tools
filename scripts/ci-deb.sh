#!/bin/bash
set -euo pipefail
cd "$1"
stage=$(mktemp -d)
tar --no-same-owner -xzf payload.tar.gz -C "$stage"
chmod 0755 "$stage"
field() { sed -n "s/^$1: //p" "$stage/DEBIAN/control"; }
name=$(field Package)
version=$(field Version)
arch=$(field Architecture)
[[ "$name" =~ ^(python3|git|sqlite3)$ && "$arch" == iphoneos-arm64e && "$version" =~ ^[0-9.]+-[0-9]+$ ]]
deb="${name}_${version}_${arch}.deb"
dpkg-deb --root-owner-group -Zxz -b "$stage" "$deb"
dpkg-deb -I "$deb"
dpkg-deb -c "$deb" > files.txt
sha256sum "$deb" > SHA256SUMS
