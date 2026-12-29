"""Apply minimal iOS 15 CLI adjustments to a pinned CPython 3.13 source tree."""
from pathlib import Path


def change(path: str, old: str, new: str, count: int = 1) -> None:
    file = Path(path)
    data = file.read_text(encoding="utf-8")
    found = data.count(old)
    if found == 0:
        raise ValueError(f"Upstream changed in {file}: {old!r}")
    if count is not None and found != count:
        raise ValueError(f"Expected {count} match(es) in {file}, found {found}: {old!r}")
    file.write_text(
        data.replace(old, new) if count is None else data.replace(old, new, count),
        encoding="utf-8",
        newline="\n",
    )


# 1. Do not export MACOSX_DEPLOYMENT_TARGET into clang's environment when
# cross-compiling with -miphoneos-version-min=15.0 (Apple clang rejects both).
# Keep a plain shell value (15.0) only for configure's Darwin>=10.3 checks.
change(
    "configure",
    """        MACOSX_DEPLOYMENT_TARGET="$CONFIGURE_MACOSX_DEPLOYMENT_TARGET"
        export MACOSX_DEPLOYMENT_TARGET
        EXPORT_MACOSX_DEPLOYMENT_TARGET=''""",
    """        MACOSX_DEPLOYMENT_TARGET="15.0"
        EXPORT_MACOSX_DEPLOYMENT_TARGET='#'""",
)

# 2. Disable macOS-only _scproxy (SystemConfiguration dynamic store is absent
# from iPhoneOS SDK).
change(
    "configure",
    """  Darwin) :
    py_cv_module__scproxy=yes""",
    """  Darwin) :
    py_cv_module__scproxy=n/a""",
)
