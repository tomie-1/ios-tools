#!/bin/bash
# Run on a host with Python 3 and dpkg-deb. No SDK or network required.
set -euo pipefail
cd "$(dirname "$0")/.."
for file in common/*.sh packages/*/*.sh scripts/*.sh tests/*/*.sh; do
  bash -n "$file"
done
python3 -m compileall -q common packages tests
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for recipe in packages/*; do
  (
    tool=$(basename "$recipe")
    source "$recipe/versions"
    test -f "$recipe/build.sh"
    test -f "$recipe/package.sh"
    test -d "tests/$tool"
    dist="$work/$tool"
    stage="$work/stage-$tool"
    mkdir -p "$dist" "$stage/DEBIAN"
    if [[ "$tool" == python3 ]]; then
      usr="$stage/usr"
      mkdir -p "$usr/bin" "$usr/include" "$usr/lib/python$PYTHON_MINOR" \
        "$usr/share/man/man1" "$usr/share/doc/python3"
      touch "$usr/share/doc/python3/copyright" "$usr/lib/python$PYTHON_MINOR/os.py"
      for cmd in python pip pydoc; do
        touch "$usr/bin/$cmd$PYTHON_MINOR"
        ln -s "$cmd$PYTHON_MINOR" "$usr/bin/${cmd}3"
      done
      ln -s python3 "$usr/bin/python"
      ln -s pip3 "$usr/bin/pip"
      touch "$usr/bin/python$PYTHON_MINOR-config"
      ln -s "python$PYTHON_MINOR-config" "$usr/bin/python3-config"
      python3 "$recipe/split.py" "$stage" "$work/parts" "$VERSION" "$PYTHON_MINOR" 1.0
      stage="$work/parts"
    else
      sed -e "s/@VERSION@/$VERSION/g" -e "s/@NPM_VERSION@/${NPM_VERSION:-}/g" \
        "$recipe/control.in" > "$stage/DEBIAN/control"
    fi
    tar -czf "$dist/payload.tar.gz" -C "$stage" .
    bash scripts/package.sh "$dist" > /dev/null
    (cd "$dist" && sha256sum -c SHA256SUMS)
    if [[ "$tool" == python3 ]]; then
      python3 tests/python3/test-python-packages.py "$dist"
    fi
  )
done
