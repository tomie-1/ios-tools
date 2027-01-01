"""Strip, RootHide-redirect, codesign, and audit staged iOS arm64 Mach-O files."""
import argparse
import pathlib
import plistlib
import re
import subprocess
import sys

MACHO_MAGICS = {
    b"\xfe\xed\xfa\xce",
    b"\xce\xfa\xed\xfe",
    b"\xfe\xed\xfa\xcf",
    b"\xcf\xfa\xed\xfe",
    b"\xca\xfe\xba\xbe",
    b"\xbe\xba\xfe\xca",
}

VROOT_LIB = "@loader_path/.jbroot/usr/lib/libvrootapi.dylib"
ALLOWED_PREFIXES = ("/usr/lib/", "/System/Library/")
WEAK_UNDEFINED_RE = re.compile(r"\(undefined\)\s+weak\s+(?:private\s+)?external\b")


def is_macho(path: pathlib.Path) -> bool:
    if path.is_symlink() or not path.is_file():
        return False
    try:
        with path.open("rb") as f:
            return f.read(4) in MACHO_MAGICS
    except OSError:
        return False


def run_out(cmd) -> str:
    return subprocess.check_output(cmd, text=True)


def process_macho(
    path: pathlib.Path,
    symredirect: pathlib.Path,
    entitlements: pathlib.Path | None,
    require_vroot: bool,
    links_log: list[str],
    platform_log: list[str],
) -> None:
    archs = run_out(["lipo", "-archs", str(path)]).strip()
    if archs != "arm64":
        raise ValueError(f"{path}: expected arm64, got {archs!r}")

    platform = run_out(["xcrun", "vtool", "-show-build", str(path)])
    if not re.search(r"platform\s+IOS$", platform, re.M):
        raise ValueError(f"{path}: not an iOS Mach-O:\n{platform}")
    if not re.search(r"minos\s+15\.0(\.0)?$", platform, re.M):
        raise ValueError(f"{path}: unexpected minos:\n{platform}")

    subprocess.run(["strip", "-x", str(path)], check=True)
    subprocess.run([str(symredirect), str(path)], check=True)

    if entitlements is not None:
        subprocess.run(["ldid", f"-S{entitlements}", str(path)], check=True)
        actual = plistlib.loads(subprocess.check_output(["ldid", "-e", str(path)]))
        expected = plistlib.loads(entitlements.read_bytes())
        if actual != expected:
            raise ValueError(f"{path}: entitlements mismatch: {actual!r} != {expected!r}")
    else:
        subprocess.run(["ldid", "-S", str(path)], check=True)

    links = run_out(["otool", "-L", str(path)])
    deps = []
    for line in links.splitlines()[1:]:
        dep = line.strip().split(" ", 1)[0]
        if not dep:
            continue
        deps.append(dep)
        if dep != VROOT_LIB and not dep.startswith(ALLOWED_PREFIXES):
            raise ValueError(f"{path}: disallowed library dependency: {dep}")

    if require_vroot and VROOT_LIB not in deps:
        raise ValueError(f"{path}: missing {VROOT_LIB} in otool -L:\n{links}")

    symbols = run_out(["nm", "-m", str(path)])
    weak_undef = [line.strip() for line in symbols.splitlines() if WEAK_UNDEFINED_RE.search(line)]
    if weak_undef:
        joined = "\n".join(weak_undef)
        raise ValueError(
            f"{path}: unexpected undefined weak external symbol(s) "
            f"(may be absent on iOS 15):\n{joined}"
        )

    links_log.append(f"=== {path} ===\n{links.strip()}\n")
    platform_log.append(f"=== {path} ===\n{platform.strip()}\n")


def collect_targets(paths: list[str]) -> list[pathlib.Path]:
    found: list[pathlib.Path] = []
    for raw in paths:
        p = pathlib.Path(raw)
        if p.is_dir():
            for child in sorted(p.rglob("*")):
                if is_macho(child):
                    found.append(child)
        elif is_macho(p):
            found.append(p)
        else:
            raise ValueError(f"Expected Mach-O file or directory: {p}")
    return found


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--symredirect", required=True)
    parser.add_argument("--entitlements", required=True)
    parser.add_argument("--report-dir", required=True)
    parser.add_argument("--bin", action="append", default=[], dest="bins")
    parser.add_argument("--module", action="append", default=[], dest="modules")
    args = parser.parse_args()

    symredirect = pathlib.Path(args.symredirect)
    entitlements = pathlib.Path(args.entitlements)
    report_dir = pathlib.Path(args.report_dir)
    report_dir.mkdir(parents=True, exist_ok=True)

    bin_files = collect_targets(args.bins)
    mod_files = collect_targets(args.modules)
    if not bin_files:
        raise ValueError("No executable Mach-O binaries found")

    links_log: list[str] = []
    platform_log: list[str] = []

    for b in bin_files:
        process_macho(b, symredirect, entitlements, True, links_log, platform_log)
    for m in mod_files:
        process_macho(m, symredirect, None, False, links_log, platform_log)

    (report_dir / "links.txt").write_text("\n".join(links_log), encoding="utf-8", newline="\n")
    (report_dir / "platform.txt").write_text("\n".join(platform_log), encoding="utf-8", newline="\n")
    print(f"Finalized {len(bin_files)} executable(s) and {len(mod_files)} module(s).")


if __name__ == "__main__":
    main()
