#!/bin/bash
# Apply the series to an unmodified checkout at the pinned commit.
set -euo pipefail
pkg=$(cd "$(dirname "$0")" && pwd)
source "$pkg/versions"
cd "${1:?Usage: prepare.sh NODE_SOURCE}"
test "$(git rev-parse HEAD)" = "$NODE_SHA"
python3 - "$NPM_VERSION" "$NODE_VERSION" <<'PY'
import json
import re
import sys
from pathlib import Path

npm = json.loads(Path("deps/npm/package.json").read_text())["version"]
header = Path("src/node_version.h").read_text()
node = ".".join(re.search(r"#define NODE_" + key + r"_VERSION\s+(\d+)", header)[1]
                for key in ("MAJOR", "MINOR", "PATCH"))
if [npm, node] != sys.argv[1:]:
    sys.exit(f"Version mismatch: found Node.js {node} and npm {npm}")
PY
git apply --check --whitespace=error "$pkg"/patches/*.patch
git apply --whitespace=error "$pkg"/patches/*.patch
