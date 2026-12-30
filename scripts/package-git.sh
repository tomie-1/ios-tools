#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/lib-ios-common.sh"
ios_init
source "$ROOT/git/versions"

mkdir -p "$ROOT/dist/git" "$ROOT/build"
stage=$(mktemp -d "$ROOT/build/pkg-git.XXXXXXXX")
cp -a "$ROOT/build/git-out/usr" "$stage/usr"
test -x "$stage/usr/bin/git"
test -x "$stage/usr/libexec/git-core/git-remote-http"
test -L "$stage/usr/libexec/git-core/git-remote-https"

python3 "$ROOT/common/finalize.py" \
  --symredirect "$SYMREDIRECT" \
  --entitlements "$ENTITLEMENTS" \
  --report-dir "$ROOT/dist/git" \
  --bin "$stage/usr/bin" \
  --bin "$stage/usr/libexec/git-core"

mkdir -p "$stage/DEBIAN" "$stage/usr/share/doc/git"
cp "$ROOT/build/git-src/COPYING" "$stage/usr/share/doc/git/copyright"

cat > "$stage/DEBIAN/postinst" <<'POSTINST'
#!/bin/sh
set -e
if [ ! -e /usr/libexec/git-core/.jbroot ] && [ ! -L /usr/libexec/git-core/.jbroot ]; then
  ln -s ../../../.jbroot /usr/libexec/git-core/.jbroot
fi
exit 0
POSTINST
chmod 0755 "$stage/DEBIAN/postinst"

version="${GIT_VERSION}-${REVISION}"
cat > "$stage/DEBIAN/control" <<CONTROL
Package: git
Name: Git (RootHide)
Version: $version
Architecture: iphoneos-arm64e
Section: Data_Storage
Maintainer: tomie-1 <tomie-1@users.noreply.github.com>
Depends: firmware (>= 15.0), roothide (>= 0.1.0), ca-certificates
Description: Fast, scalable, distributed revision control system (RootHide).
 Native iOS arm64 standalone build with static OpenSSL 3.5, libcurl 8,
 PCRE2, expat, and RootHide path compatibility.
CONTROL

deb="$ROOT/dist/git/git_${version}_iphoneos-arm64e.deb"
stage_for_dpkg "$stage" "$ROOT/dist/git"
COPYFILE_DISABLE=1 dpkg-deb --root-owner-group -Zxz -b "$stage" "$deb"
dpkg-deb -I "$deb"
dpkg-deb -c "$deb" > "$ROOT/dist/git/files.txt"
(cd "$ROOT/dist/git" && shasum -a 256 "$(basename "$deb")" > SHA256SUMS)
