"""Adjust Git's Darwin build configuration for iOS 15 arm64 (no FSEvents/CoreServices)."""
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


# iPhoneOS SDK lacks macOS FSEvents/CoreServices headers; disable Darwin fsmonitor
# daemon and do not force -framework CoreServices in config.mak.uname.
change(
    "config.mak.uname",
    """        ifndef NO_PTHREADS
        ifndef NO_UNIX_SOCKETS
\tFSMONITOR_DAEMON_BACKEND = darwin
\tFSMONITOR_OS_SETTINGS = unix
        endif
        endif

\tBASIC_LDFLAGS += -framework CoreServices""",
    """\t# iOS 15 SDK does not provide macOS FSEvents/CoreServices.""",
)

# The iOS SDK does not expose macOS libproc process ancestry helpers.
change(
    "config.mak.uname",
    "\tHAVE_PLATFORM_PROCINFO = YesPlease\n\tCOMPAT_OBJS += compat/darwin/procinfo.o",
    "\t# No Darwin process ancestry support on iOS",
)
