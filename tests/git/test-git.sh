#!/bin/sh
# On-device verification for git (RootHide).
# Usage: sh tests/git/test-git.sh [PREFIX]
set -eu
. "$(dirname "$0")/../../packages/git/versions"
PREFIX="${1:-/usr}"
GIT="$PREFIX/bin/git"
export GIT_EXEC_PATH="$PREFIX/libexec/git-core"

echo "[1] Version"
ver=$("$GIT" --version)
echo "$ver"
test "$ver" = "git version $VERSION"

echo "[2] Local repo workflow (init, add, commit, diff, status, log, PCRE2 grep)"
tmp=$(mktemp -d "/tmp/git test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
"$GIT" -C "$tmp" init -b main
"$GIT" -C "$tmp" config user.name "Test User"
"$GIT" -C "$tmp" config user.email "test@example.com"
printf 'hello ios roothide 2026\n' > "$tmp/a.txt"
"$GIT" -C "$tmp" add a.txt
"$GIT" -C "$tmp" commit -m "initial"
"$GIT" -C "$tmp" status --short
"$GIT" -C "$tmp" log -1 --oneline
"$GIT" -C "$tmp" grep -P '(?<=roothide )\d{4}' | grep -q '2026'

echo "[3] Symlink & /rootfs path compatibility"
ln -s "$tmp" "$tmp-link"
trap 'rm -rf "$tmp" "$tmp-link"' EXIT
"$GIT" -C "$tmp-link" rev-parse --is-inside-work-tree | grep -q '^true$'
real_tmp="/rootfs$(jbroot "$tmp")"
"$GIT" -C "$real_tmp" log -1 --format=%s | grep -q '^initial$'

echo "[4] Local submodule, checkout and recursive clone"
parent="$tmp/parent with spaces"
"$GIT" init -b main "$parent"
"$GIT" -C "$parent" -c protocol.file.allow=always submodule add "$tmp" modules/sub
"$GIT" -C "$parent" -c user.name=Test -c user.email=test@example.invalid commit -am "submodule"
"$GIT" -C "$parent" submodule status | grep -q 'modules/sub'
"$GIT" -c protocol.file.allow=always clone --recurse-submodules "$parent" "$tmp/recursive"
cmp "$tmp/a.txt" "$tmp/recursive/modules/sub/a.txt"

echo "[5] HTTPS remote TLS via static curl + OpenSSL + /etc/ssl/cert.pem"
# Clear GIT_SSL_CAINFO to prove default /etc/ssl/cert.pem works out of the box.
env -u GIT_SSL_CAINFO HOME="$tmp" "$GIT" ls-remote --heads https://github.com/tomie-1/ios-tools.git main | grep -q 'refs/heads/main'

echo "PASS: git verified ($ver)"
