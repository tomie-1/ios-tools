#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/lib-ios-common.sh"
ios_init
source "$ROOT/python3/versions"

mkdir -p "$ROOT/dist/python3" "$ROOT/build"
stage=$(mktemp -d "$ROOT/build/pkg-python3.XXXXXXXX")
cp -a "$ROOT/build/python3-out/usr" "$stage/usr"

pybin="$stage/usr/bin/python${PYTHON_MINOR}"
libpy="$stage/usr/lib/python${PYTHON_MINOR}"
dynload="$libpy/lib-dynload"
test -x "$pybin"
mkdir -p "$dynload"

# Assert critical C extensions built cleanly (fail fast instead of shipping broken stdlib).
nm -gU "$pybin" > "$ROOT/build/python-symbols.txt"
for mod in _ssl _hashlib _sqlite3 _ctypes _lzma _bz2 pyexpat zlib _json _asyncio _multiprocessing _posixsubprocess; do
  if ! grep -q "PyInit_${mod}$" "$ROOT/build/python-symbols.txt"; then
    echo "ERROR: Required Python extension module missing: $mod" >&2
    ls -la "$dynload" >&2
    exit 1
  fi
done

# Unpack CPython's bundled pip wheel into site-packages so pip3 works out of the box
# (and keep Lib/ensurepip/_bundled intact so `python3 -m venv` works natively).
pip_whl=$(compgen -G "$libpy/ensurepip/_bundled/pip-*.whl" | head -n 1)
test -f "$pip_whl"
PIP_VERSION=$(python3 - "$pip_whl" "$libpy/site-packages" "$stage/usr/bin/pip${PYTHON_MINOR}" "$PYTHON_MINOR" <<'PY'
import pathlib, re, sys, zipfile

whl = pathlib.Path(sys.argv[1])
site = pathlib.Path(sys.argv[2])
pip_script = pathlib.Path(sys.argv[3])
py_minor = sys.argv[4]

site.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(whl) as zf:
    zf.extractall(site)

m = re.search(r"pip-([0-9][^-]+)-", whl.name)
if not m:
    raise ValueError(f"Cannot parse pip version from {whl.name}")
ver = m.group(1)

pip_script.write_text(
    f"#!/usr/bin/python{py_minor}\n"
    "import re, sys\n"
    "from pip._internal.cli.main import main\n"
    "if __name__ == '__main__':\n"
    "    sys.argv[0] = re.sub(r'(-script\\.pyw|\\.exe)?$', '', sys.argv[0])\n"
    "    sys.exit(main())\n",
    encoding="utf-8",
    newline="\n",
)
pip_script.chmod(0o755)
print(ver)
PY
)

# Standard CLI symlinks (leaves existing python3.9 / libpython3.9 intact as fallback).
ln -sf "python${PYTHON_MINOR}" "$stage/usr/bin/python3"
ln -sf "python3" "$stage/usr/bin/python"
ln -sf "pydoc${PYTHON_MINOR}" "$stage/usr/bin/pydoc3"
ln -sf "python${PYTHON_MINOR}-config" "$stage/usr/bin/python3-config"
ln -sf "pip${PYTHON_MINOR}" "$stage/usr/bin/pip3"
ln -sf "pip3" "$stage/usr/bin/pip"

# Remove large static libpython archive from config dir if unneeded for runtime?
# Keep headers and config for C extension builds, but sanitize build-host paths.
python3 - "$libpy" "$ROOT" "$SDK" <<'PY'
import pathlib, re, sys

libpy = pathlib.Path(sys.argv[1])
root = sys.argv[2]
sdk = sys.argv[3]

for p in list(libpy.glob("_sysconfigdata__*.py")) + list(libpy.glob("config-*/Makefile")):
    text = p.read_text(encoding="utf-8", errors="replace")
    text = text.replace(sdk, "/usr")
    text = text.replace(f"{root}/build/deps-python3", "/usr")
    text = text.replace(f"{root}/common/sdk-shim", "/usr/include")
    text = text.replace(root, ".")
    text = re.sub(r"ccache\s+", "", text)
    p.write_text(text, encoding="utf-8", newline="\n")
PY

# sem_open's fourth argument is the initial count. The generic RootHide
# path wrapper loses that argument and expands names past Darwin's limit.
python3 "$ROOT/python3/sem-redirect.py" "$ROOT/build/roothide/symredirect.cpp" > "$ROOT/build/python-redirect.cpp"
clang++ -std=c++11 -I"$ROOT/build/roothide" "$ROOT/build/python-redirect.cpp" -o "$ROOT/build/python-redirect"

python3 "$ROOT/common/finalize.py" \
  --symredirect "$ROOT/build/python-redirect" \
  --entitlements "$ENTITLEMENTS" \
  --report-dir "$ROOT/dist/python3" \
  --bin "$pybin" \
  --module "$dynload"

mkdir -p "$stage/DEBIAN" "$stage/usr/share/doc/python3"
cp "$ROOT/build/python-src/LICENSE" "$stage/usr/share/doc/python3/copyright"

version="${PYTHON_VERSION}-${REVISION}"
cat > "$stage/DEBIAN/control" <<CONTROL
Package: python3
Name: Python 3 (RootHide)
Version: $version
Architecture: iphoneos-arm64e
Section: Scripting
Maintainer: tomie-1 <tomie-1@users.noreply.github.com>
Depends: firmware (>= 15.0), roothide (>= 0.1.0), ca-certificates
Provides: python${PYTHON_MINOR} (= ${PYTHON_VERSION}), pip3 (= ${PIP_VERSION})
Description: Python ${PYTHON_VERSION} interpreter for RootHide with pip3 and venv.
 Native iOS arm64 standalone build with static OpenSSL 3.5, SQLite 3.55,
 libffi, xz/lzma, bzip2, expat, and RootHide path compatibility.
CONTROL

deb="$ROOT/dist/python3/python3_${version}_iphoneos-arm64e.deb"
stage_for_dpkg "$stage" "$ROOT/dist/python3"
COPYFILE_DISABLE=1 dpkg-deb --root-owner-group -Zxz -b "$stage" "$deb"
dpkg-deb -I "$deb"
dpkg-deb -c "$deb" > "$ROOT/dist/python3/files.txt"
(cd "$ROOT/dist/python3" && shasum -a 256 "$(basename "$deb")" > SHA256SUMS)
