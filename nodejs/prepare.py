"""Apply the iOS 15 SDK adjustments to a fresh, pinned Node checkout."""
from pathlib import Path
import json
import sys

def change(path, old, new):
    file = Path(path)
    data = file.read_text()
    if old not in data:
        raise ValueError(f"Upstream changed in {file}: {old!r}")
    file.write_text(data.replace(old, new))

if json.loads(Path("deps/npm/package.json").read_text())["version"] != sys.argv[1]:
    raise ValueError("Update bundled npm version in nodejs/versions")

# gyp's iOS Make generator emits GNU linker flags for both toolsets.
for flag in ("--start-group", "--end-group"):
    change("tools/gyp/pylib/gyp/generator/make.py", " -Wl," + flag, "")

anchor = """['OS=="mac"', {
        'defines': ['_DARWIN_USE_64_BIT_INODE=1'],"""
change("common.gypi", anchor, """['OS=="ios"', {
        'link_settings': { 'libraries': [
          '-framework CoreFoundation', '-framework Security', '-framework CoreServices',
        ] },
      }],
      """ + anchor)

# Keep bundled roots. SecTrustSettings is a macOS-only API.
change("src/crypto/crypto_context.cc", "#ifdef __APPLE__",
       "#if defined(__APPLE__) && !defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)")
change("deps/cares/config/darwin/ares_config.h", "#define HAVE_SYS_RANDOM_H 1",
       "/* iOS SDK: use arc4random_buf. */")

# libc++ floating-point to_chars is unavailable on iOS 15.
writer = "deps/v8/src/profiler/output-stream-writer.h"
change(writer, "  template <typename T>\n  void AddNumber(T n) {", """  void AddNumber(double value) {
    char text[64];
    int n = std::snprintf(text, sizeof text, "%.17g", value);
    CHECK_GT(n, 0);
    CHECK_LT(n, static_cast<int>(sizeof text));
    AddString(text);
  }
  template <typename T>
  void AddNumber(T n) {""")
change(writer, "#include <charconv>", "#include <charconv>\n#include <cstdio>")
