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

# Keep the POSIX command-line build. CPython's apple-ios target is for
# embedding, and the stock configure whitelist lacks Darwin cross hosts.
for setting in ("ac_sys_system=iOS", "_host_os=`echo $host | cut -d '-' -f3`"):
    anchor = "\t*-apple-ios*)\n\t\t" + setting
    value = "ac_sys_system=Darwin" if setting.startswith("ac_") else "_host_ident=arm64"
    change("configure", anchor, "\taarch64-apple-darwin*)\n\t\t" + value + "\n\t\t;;\n" + anchor)

# _scproxy is disabled through py_cv_module__scproxy=n/a at configure time.

# This is a shell interpreter. Preserve stdout and stderr, including pipes.
change("Python/pylifecycle.c", "#    define USE_APPLE_SYSTEM_LOG 1",
       "#    define USE_APPLE_SYSTEM_LOG 0")

# The CLI uses the Darwin ABI, but iOS has no macOS SystemConfiguration
# extension. Let urllib select its normal environment proxy implementation.
change(
    "Lib/urllib/request.py",
    "if sys.platform == 'darwin':\n    from _scproxy import",
    "if sys.platform == 'darwin' and '_scproxy' in sys.builtin_module_names:\n    from _scproxy import",
)

# Darwin can return ENOENT for this optional sysconf limit. Let the actual
# Semaphore allocation decide availability; do not swallow unrelated failures.
change(
    "Lib/concurrent/futures/process.py",
    'nsems_max = os.sysconf("SC_SEM_NSEMS_MAX")\n    except (AttributeError, ValueError):',
    'nsems_max = os.sysconf("SC_SEM_NSEMS_MAX")\n    except (AttributeError, ValueError, FileNotFoundError):',
)

# Keep the POSIX sys.platform used by subprocess/multiprocessing. Report the
# device and deployment target separately, as required by iOS wheel tags.
change(
    "Lib/platform.py",
    '    if sys.platform == "ios":\n        import _ios_support',
    '''    if getattr(sys.implementation, "_multiarch", "") == "arm64-iphoneos":
        import plistlib
        try:
            with open("/rootfs/System/Library/CoreServices/SystemVersion.plist", "rb") as fp:
                version = plistlib.load(fp)["ProductVersion"]
        except (OSError, KeyError, ValueError):
            version = "15.0"
        return IOSVersionInfo("iOS", version, os.uname().machine, False)
    if sys.platform == "ios":
        import _ios_support''',
)
change(
    "Lib/platform.py",
    "    if sys.platform == 'ios':\n        system, release, _, _ = ios_ver()",
    """    if sys.platform == 'ios' or getattr(sys.implementation, '_multiarch', '') == 'arm64-iphoneos':
        system, release, _, _ = ios_ver()""",
)
change(
    "Lib/sysconfig/__init__.py",
    '    elif osname[:6] == "darwin":\n        if sys.platform == "ios":',
    '''    elif osname[:6] == "darwin":
        if getattr(sys.implementation, "_multiarch", "") == "arm64-iphoneos":
            return "ios-15.0-arm64-iphoneos"
        if sys.platform == "ios":''',
)
