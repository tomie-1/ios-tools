#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/../../common/ios.sh"
ios_init
source "$ROOT/packages/git/versions"

mkdir -p "$ROOT/dist/git" "$ROOT/build"
stage=$(mktemp -d "$ROOT/build/pkg-git.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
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

cat > "$stage/DEBIAN/postrm" <<'POSTRM'
#!/bin/sh
set -e
case "$1" in
  remove|purge)
    if [ -L /usr/libexec/git-core/.jbroot ]; then
      rm -f /usr/libexec/git-core/.jbroot
    fi
    ;;
esac
exit 0
POSTRM
chmod 0755 "$stage/DEBIAN/postrm"

PACKAGE_VERSION="${VERSION}${REVISION:+-$REVISION}"
sed "s/@VERSION@/$PACKAGE_VERSION/g" "$ROOT/packages/git/control.in" > "$stage/DEBIAN/control"
stage_for_dpkg "$stage" "$ROOT/dist/git"
