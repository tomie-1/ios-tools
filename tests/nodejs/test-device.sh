#!/bin/sh
set -eu
. "$(dirname "$0")/../../packages/nodejs/versions"
bindir=${NODE_TEST_BINDIR:-/usr/bin}
for tool in node npm npx; do
  test "$(command -v "$tool")" = "$bindir/$tool"
done
test "$(node -v)" = "v$NODE_VERSION"
test "$(npm -v)" = "$NPM_VERSION"
test "$(npx -v)" = "$NPM_VERSION"
node <<'JS'
const {execFileSync: run} = require('node:child_process');
const assert = require('node:assert/strict');
assert.equal(process.platform, 'ios');
assert.equal(process.arch, 'arm64');
for (const [program, args] of [
  ['node', ['-v']], ['/usr/bin/env', ['node', '-v']], ['/bin/sh', ['-c', 'node -v']]
]) assert.equal(run(program, args).toString().trim(), process.version);
const { DatabaseSync } = require('node:sqlite');
const db = new DatabaseSync(':memory:');
assert.equal(db.prepare('SELECT 42 AS n').get().n, 42);
db.close();
JS
tmp=$(mktemp -d /var/mobile/node-test.XXXXXXXX)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export npm_config_prefix="$tmp/global" npm_config_cache="$tmp/cache"
export npm_config_offline=true npm_config_audit=false npm_config_fund=false
mkdir test-cli
printf '%s\n' '{"name":"check-node-ios","version":"1.0.0","bin":"test.js"}' > test-cli/package.json
printf '%s\n' '#!/usr/bin/env node' 'console.log("ios-ok")' > test-cli/test.js
chmod +x test-cli/test.js
printf '%s\n' '{"private":true,"scripts":{"check":"check-node-ios"}}' > package.json
npm install ./test-cli
result=$(npm run --silent check)
test "$result" = ios-ok
test "$(npx --offline check-node-ios)" = ios-ok
npm install -g ./test-cli
test "$("$tmp/global/bin/check-node-ios")" = ios-ok
echo 'Node, npm, npx and subprocess checks passed'
