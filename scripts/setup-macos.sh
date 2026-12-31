#!/bin/bash
# Install pinned host utilities without building Homebrew packages on Intel.
set -euo pipefail
tools="$RUNNER_TEMP/ios-tools"
mkdir -p "$tools"
cd "$tools"
fetch() {
  curl -fsSL --retry 3 "$1" -o "$2"
  echo "$3  $2" | shasum -a 256 -c -
}
fetch https://github.com/ProcursusTeam/ldid/releases/download/v2.1.5-procursus8/ldid_macosx_x86_64 ldid d15baf446b7908b202210f3d852e8ba794c6fba4d7f83fe55f9db89b2a2ff9f6
chmod +x ldid
fetch https://github.com/ccache/ccache/releases/download/v4.14.4/ccache-4.14.4-darwin.tar.gz ccache.tar.gz de1429cbcd37d761c5b01153aa99f6f7df7b9a6796d0bd6661bea72782954c72
mkdir unpacked
tar -xzf ccache.tar.gz -C unpacked
cp "$(find unpacked -name ccache -type f -print -quit)" ccache
./ccache --version
echo "$tools" >> "$GITHUB_PATH"
