#!/bin/bash
# Run on a host with Python 3 and dpkg-deb. No SDK or network required.
set -euo pipefail
cd "$(dirname "$0")/.."
for file in common/*.sh packages/*/*.sh scripts/*.sh; do
  bash -n "$file"
done
for file in tests/*/*.sh; do
  sh -n "$file"
done
python3 -m compileall -q common packages tests

# Verify all packages/*/SHA256SUMS entries match their versions files and stay consistent across packages.
python3 - <<'PY'
from pathlib import Path
import re

def load_versions(path: Path) -> dict[str, str]:
    return dict(line.split("=", 1) for line in path.read_text().splitlines() if "=" in line)

def load_sha256sums(path: Path) -> dict[str, str]:
    entries: dict[str, str] = {}
    for line in path.read_text().splitlines():
        if not line.strip():
            continue
        m = re.fullmatch(r"([a-f0-9]{64})  (\S+)", line)
        assert m, f"Invalid SHA256SUMS line in {path}: {line!r}"
        digest, name = m.groups()
        assert name not in entries, f"Duplicate entry {name} in {path}"
        entries[name] = digest
    return entries

expected_builders = {
    "curl": lambda v: {
        f"curl-{v['VERSION']}.tar.xz",
        f"openssl-{v['OPENSSL_VERSION']}.tar.gz",
        f"nghttp2-{v['NGHTTP2_VERSION']}.tar.xz",
        f"libssh2-{v['LIBSSH2_VERSION']}.tar.xz",
        f"brotli-{v['BROTLI_VERSION']}.tar.gz",
        f"zstd-{v['ZSTD_VERSION']}.tar.gz",
        f"libidn2-{v['IDN2_VERSION']}.tar.gz",
    },
    "git": lambda v: {
        f"git-{v['VERSION']}.tar.xz",
        f"openssl-{v['OPENSSL_VERSION']}.tar.gz",
        f"curl-{v['CURL_VERSION']}.tar.xz",
        f"pcre2-{v['PCRE2_VERSION']}.tar.bz2",
        f"expat-{v['EXPAT_VERSION']}.tar.xz",
    },
    "python3": lambda v: {
        f"Python-{v['VERSION']}.tar.xz",
        f"openssl-{v['OPENSSL_VERSION']}.tar.gz",
        f"sqlite-autoconf-{v['SQLITE_VERNUM']}.tar.gz",
        f"libffi-{v['LIBFFI_VERSION']}.tar.gz",
        f"xz-{v['XZ_VERSION']}.tar.xz",
        f"bzip2-{v['BZIP2_VERSION']}.tar.gz",
    },
    "sqlite3": lambda v: {
        f"sqlite-autoconf-{v['SQLITE_VERNUM']}.tar.gz",
        f"sqlite-src-{v['SQLITE_VERNUM']}.zip",
    },
}

seen: dict[str, tuple[str, str]] = {}
for tool, builder in expected_builders.items():
    pkg = Path("packages") / tool
    versions = load_versions(pkg / "versions")
    manifest = pkg / "SHA256SUMS"
    assert manifest.is_file(), f"Missing {manifest}"
    sums = load_sha256sums(manifest)
    expected = builder(versions)
    assert set(sums) == expected, f"{manifest} mismatch: got {sorted(sums)}, expected {sorted(expected)}"
    for name, digest in sums.items():
        if name in seen:
            prev_tool, prev_digest = seen[name]
            assert prev_digest == digest, f"SHA256 mismatch for {name}: {tool}={digest} vs {prev_tool}={prev_digest}"
        else:
            seen[name] = (tool, digest)
PY

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for recipe in packages/*; do
  (
    tool=$(basename "$recipe")
    source "$recipe/versions"
    PACKAGE_VERSION="${VERSION}${REVISION:+-$REVISION}"
    test -f "$recipe/build.sh"
    test -f "$recipe/package.sh"
    test -d "tests/$tool"
    dist="$work/$tool"
    stage="$work/stage-$tool"
    mkdir -p "$dist" "$stage/DEBIAN"
    if [[ "$tool" == python3 ]]; then
      usr="$stage/usr"
      mkdir -p "$usr/bin" "$usr/include" "$usr/lib/python$PYTHON_MINOR" \
        "$usr/lib/pkgconfig" "$usr/share/man/man1" "$usr/share/doc/python3"
      printf 'license\n' > "$usr/share/doc/python3/copyright"
      printf 'pass\n' > "$usr/lib/python$PYTHON_MINOR/os.py"
      printf 'Name: Python\n' > "$usr/lib/pkgconfig/python-$PYTHON_MINOR.pc"
      ln -s "python-$PYTHON_MINOR.pc" "$usr/lib/pkgconfig/python3.pc"
      ln -s "python-$PYTHON_MINOR.pc" "$usr/lib/pkgconfig/python3-embed.pc"
      for cmd in python pip pydoc; do
        printf '#!/bin/sh\n' > "$usr/bin/$cmd$PYTHON_MINOR"
        ln -s "$cmd$PYTHON_MINOR" "$usr/bin/${cmd}3"
      done
      ln -s python3 "$usr/bin/python"
      ln -s pip3 "$usr/bin/pip"
      printf '#!/bin/sh\n' > "$usr/bin/python$PYTHON_MINOR-config"
      ln -s "python$PYTHON_MINOR-config" "$usr/bin/python3-config"
      # Also verify split.py accepts revisionless versions and rejects mismatched minor.
      cp -a "$stage" "$work/stage-python3-norev"
      python3 "$recipe/split.py" "$work/stage-python3-norev" "$work/parts-norev" "$VERSION" "$PYTHON_MINOR" 1.0
      cp -a "$stage" "$work/stage-python3-badver"
      if python3 "$recipe/split.py" "$work/stage-python3-badver" "$work/parts-badver" "$VERSION-bad" "$PYTHON_MINOR" 1.0 2>/dev/null; then
        echo "split.py should reject invalid revision" >&2
        exit 1
      fi
      python3 "$recipe/split.py" "$stage" "$work/parts" "$PACKAGE_VERSION" "$PYTHON_MINOR" 1.0
      stage="$work/parts"
    else
      mkdir -p "$stage/usr/bin"
      printf '#!/bin/sh\n' > "$stage/usr/bin/$tool"
      sed -e "s/@VERSION@/$PACKAGE_VERSION/g" -e "s/@NPM_VERSION@/${NPM_VERSION:-}/g" \
        "$recipe/control.in" > "$stage/DEBIAN/control"
    fi
    tar -czf "$dist/payload.tar.gz" -C "$stage" .
    bash scripts/package.sh "$dist" > /dev/null
    (cd "$dist" && sha256sum -c SHA256SUMS)
    for deb in "$dist"/*.deb; do
      sz=$(dpkg-deb -f "$deb" Installed-Size)
      [[ "$sz" =~ ^[0-9]+$ && "$sz" -gt 0 ]]
    done
    if [[ "$tool" == python3 ]]; then
      python3 tests/python3/test-python-packages.py "$dist"
    fi
  )
done
