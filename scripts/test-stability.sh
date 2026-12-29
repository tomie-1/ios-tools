#!/bin/sh
# Run on-device with the candidate first on PATH. Fail on the first crash.
set -eu
here=$(dirname "$0")
. "$here/../nodejs/versions"
node -e "require('node:assert/strict').equal(process.config.variables.node_v8_options,'--single-threaded')"
node "$here/test-runtime.cjs"
i=0
while [ "$i" -lt 20 ]; do
  test "$(npm -v)" = "$NPM_VERSION"
  if [ "$i" -lt 10 ]; then
    test "$(npx -v)" = "$NPM_VERSION"
    node "$here/test-parallel.cjs"
  fi
  if [ "$i" -lt 3 ]; then
    sh "$here/test-device.sh"
  fi
  i=$((i+1))
  echo "Passed $i/20"
done
