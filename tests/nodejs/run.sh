#!/bin/sh
set -eu
here=$(dirname "$0")
sh "$here/test-device.sh"
node "$here/test-runtime.cjs"
node "$here/test-parallel.cjs"
