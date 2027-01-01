#!/bin/sh
# On-device verification for python3 (RootHide).
# Usage: sh tests/python3/test-python3.sh [PREFIX]
set -eu
. "$(dirname "$0")/../../packages/python3/versions"
PREFIX="${1:-/usr}"
if [ -z "${PY:-}" ]; then
  if [ -x "$PREFIX/bin/python3" ] && [ "$("$PREFIX/bin/python3" --version 2>/dev/null || true)" = "Python $VERSION" ]; then
    PY="$PREFIX/bin/python3"
  elif [ -x "$PREFIX/bin/python$PYTHON_MINOR" ]; then
    PY="$PREFIX/bin/python$PYTHON_MINOR"
  else
    PY="$PREFIX/bin/python3"
  fi
fi
if [ -z "${PIP:-}" ]; then
  if [ "$PY" = "$PREFIX/bin/python3" ] && [ -x "$PREFIX/bin/pip3" ]; then
    PIP="$PREFIX/bin/pip3"
  elif [ -x "$PREFIX/bin/pip$PYTHON_MINOR" ]; then
    PIP="$PREFIX/bin/pip$PYTHON_MINOR"
  else
    PIP="$PREFIX/bin/pip3"
  fi
fi
export PYTHONHOME="$PREFIX"

echo "[1] Version & pip ($PY)"
ver=$("$PY" --version)
echo "$ver"
test "$ver" = "Python $VERSION"
pip_ver=$("$PY" -m pip --version)
echo "$pip_ver"
test -x "$PIP"

test "$("$PY" -c 'print(42)')" = 42
echo "[2] Stdlib C extensions, OpenSSL $OPENSSL_VERSION, SQLite $SQLITE_VERSION, ctypes, compression, XML"
"$PY" - "$OPENSSL_VERSION" "$SQLITE_VERSION" <<'PY'
import asyncio, bz2, ctypes, hashlib, json, lzma, multiprocessing, os, plistlib
import sqlite3, ssl, subprocess, sys, tempfile, urllib.request, xml.etree.ElementTree as ET, zlib

expected_openssl, expected_sqlite = sys.argv[1], sys.argv[2]
print("platform:", sys.platform, "prefix:", sys.prefix)
print("openssl:", ssl.OPENSSL_VERSION)
print("sqlite:", sqlite3.sqlite_version)
assert expected_openssl in ssl.OPENSSL_VERSION, (ssl.OPENSSL_VERSION, expected_openssl)
assert sqlite3.sqlite_version == expected_sqlite, (sqlite3.sqlite_version, expected_sqlite)

# SQLite FTS5 + Math + JSON
con = sqlite3.connect(":memory:")
assert con.execute("SELECT round(sqrt(81), 1)").fetchone()[0] == 9.0
assert con.execute("SELECT json_extract('{\"k\":42}', '$.k')").fetchone()[0] == 42
con.execute("CREATE VIRTUAL TABLE f USING fts5(x)")
con.execute("INSERT INTO f VALUES ('roothide python')")
assert con.execute("SELECT x FROM f WHERE f MATCH 'roothide'").fetchone()[0] == "roothide python"

# Compression & XML & hashlib & ctypes
raw = b"roothide-ios-python3-test" * 100
assert zlib.decompress(zlib.compress(raw)) == raw
assert bz2.decompress(bz2.compress(raw)) == raw
assert lzma.decompress(lzma.compress(raw)) == raw
assert ET.fromstring("<r><a v='1'/></r>").find("a").attrib["v"] == "1"
assert len(hashlib.sha256(raw).hexdigest()) == 64
libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
assert libc.getpid() == os.getpid()

# Asyncio
async def ping():
    await asyncio.sleep(0.01)
    return "ok"
assert asyncio.run(ping()) == "ok"

# Subprocess with cwd on virtual path, spaces, symlink, /rootfs, and ENOENT
with tempfile.TemporaryDirectory(prefix="py test ") as td:
    out = subprocess.check_output(["/usr/bin/pwd"], cwd=td, text=True).strip()
    assert os.path.realpath(out) == os.path.realpath(td), (out, td)
    sym = td + "-link"
    os.symlink(td, sym)
    try:
        out2 = subprocess.check_output(["/usr/bin/pwd"], cwd=sym, text=True).strip()
        assert os.path.realpath(out2) == os.path.realpath(td), (out2, td)
    finally:
        os.unlink(sym)
    try:
        subprocess.run(["/usr/bin/pwd"], cwd=td + "/does-not-exist", check=True)
        raise AssertionError("Expected FileNotFoundError")
    except FileNotFoundError:
        pass

# HTTPS TLS using default /etc/ssl/cert.pem (no custom SSL_CERT_FILE)
ctx = ssl.create_default_context()
with urllib.request.urlopen("https://api.github.com/zen", context=ctx, timeout=15) as r:
    assert r.status == 200
    print("https zen:", r.read().decode().strip()[:60])

print("CORE_OK")
PY

unset PYTHONHOME
echo "[3] venv creation & execution"
vdir=$(mktemp -d /tmp/py-venv.XXXXXX)
trap 'rm -rf "$vdir"' EXIT
"$PY" -m venv "$vdir/env"
"$vdir/env/bin/python" -c "import sys; print('venv:', sys.prefix)"
"$vdir/env/bin/pip" --version


echo "[4] Process pool and wheel tags"
cat > "$vdir/check_pool.py" <<'PY'
from concurrent.futures import ProcessPoolExecutor
from pip._vendor.packaging.tags import sys_tags
import platform, sysconfig
assert platform.system() == "iOS"
assert sysconfig.get_platform().startswith("ios-")
tags = list(sys_tags())
assert any(t.platform.endswith("_arm64_iphoneos") for t in tags)
assert not any(t.platform.startswith("macosx") for t in tags)
assert any(t.platform == "any" for t in tags)
print(tags[0])
if __name__ == '__main__':
    with ProcessPoolExecutor(2) as pool:
        assert list(pool.map(abs, [-2, 1, -4], timeout=20)) == [2, 1, 4]
PY
"$vdir/env/bin/python" "$vdir/check_pool.py"

echo "PASS: python3 verified ($ver)"
