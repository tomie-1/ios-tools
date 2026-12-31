"""Use UTF-8 input on iOS regardless of the shell's locale."""
from pathlib import Path

source = Path("lib/idn.c")
text = source.read_text()
anchor = "#if defined(_WIN32) && defined(UNICODE)\n#define IDN2_LOOKUP"
if text.count(anchor) != 1:
    raise ValueError("Check the upstream libidn2 input conversion")
source.write_text(text.replace(anchor,
    "#if (defined(_WIN32) && defined(UNICODE)) || defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)\n"
    "#define IDN2_LOOKUP"))
