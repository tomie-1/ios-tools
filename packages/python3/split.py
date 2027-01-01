"""Split a signed CPython install tree without modifying its binaries."""
import argparse
from pathlib import Path
import re
import shutil

ARCH = "iphoneos-arm64e"


def split(stage, out, version, minor, pip):
    if not re.fullmatch(re.escape(minor) + r"(?:\.\d+)+(?:-\d+)?", version):
        raise ValueError("Package version and Python minor do not match")
    interpreter = f"python{minor}"
    library = f"lib{interpreter}"
    series = ("python3", interpreter, library)
    if out.exists():
        raise FileExistsError(out)
    for name in series:
        (out / name / "DEBIAN").mkdir(parents=True, mode=0o755)

    usr = stage / "usr"
    for folder in ("lib", "include"):
        (out / library / "usr").mkdir(exist_ok=True)
        (usr / folder).rename(out / library / "usr" / folder)
    # Move generic pkg-config links back to the default selection package.
    for path in (out / library / "usr/lib/pkgconfig").glob("python3*.pc"):
        if not path.is_symlink():
            raise ValueError(f"Expected pkg-config symlink: {path}")
        target = out / "python3/usr/lib/pkgconfig" / path.name
        target.parent.mkdir(parents=True, exist_ok=True)
        path.rename(target)
    for folder in ("bin", "share/man/man1"):
        for src in (usr / folder).iterdir():
            if src.is_dir() or (minor not in src.name and not src.is_symlink()):
                raise ValueError(f"Unexpected entry: {src}")
            owner = interpreter if minor in src.name else "python3"
            dest = out / owner / "usr" / folder / src.name
            dest.parent.mkdir(parents=True, exist_ok=True)
            src.rename(dest)

    license_file = usr / "share/doc/python3/copyright"
    for path in usr.rglob("*"):
        if path != license_file and (path.is_symlink() or not path.is_dir()):
            raise ValueError(f"Unassigned path: {path}")

    # Only the 3.13 monoliths owned these files. The Procursus 3.9 selector
    # must remain installable alongside the versioned 3.13 packages.
    old = ", ".join(f"python3 (= 3.13.9-{n})" for n in (1, 2, 3))
    for name in series:
        root = out / name
        doc = root / "usr/share/doc" / name
        doc.mkdir(parents=True, exist_ok=True)
        shutil.copy2(license_file, doc / "copyright")
        fields = {
            "Package": name,
            "Version": version,
            "Architecture": ARCH,
            "Maintainer": "tomie-1 <tomie-1@users.noreply.github.com>",
            "Section": "Libraries" if name == library else "Scripting",
            "Homepage": "https://www.python.org/",
        }
        if name == "python3":
            fields.update(Name="Python 3", Depends=f"{interpreter} (= {version})",
                          Provides=f"pip3 (= {pip})",
                          Description="Default Python 3 interpreter and pip command links")
        else:
            if minor == "3.13":
                fields.update(Breaks=old, Replaces=old)
            if name == interpreter:
                fields.update(Name=f"Python {minor}",
                              Depends=f"{library} (= {version}), firmware (>= 15.0), roothide (>= 0.1.0), ca-certificates",
                              Description=f"Python {minor} interpreter and versioned command-line tools")
            else:
                fields.update(Name=f"Python {minor} Standard Library",
                              Depends="firmware (>= 15.0), roothide (>= 0.1.0)",
                              Description=f"Python {minor} standard library, pip modules, headers and static library")
        size = sum((p.stat().st_size + 1023) // 1024 for p in (root / "usr").rglob("*")
                   if not p.is_symlink() and p.is_file())
        fields["Installed-Size"] = str(size)
        (root / "DEBIAN/control").write_text("".join(f"{k}: {v}\n" for k, v in fields.items()))
    return series


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", type=Path)
    parser.add_argument("out", type=Path)
    for key in ("version", "minor", "pip"):
        parser.add_argument(key)
    split(**vars(parser.parse_args()))
