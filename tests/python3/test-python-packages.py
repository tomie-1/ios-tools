"""Verify the three debs independently, then check their combined symlinks."""
from pathlib import Path
import os
import subprocess
import sys
import tempfile

manifest = Path(__file__).resolve().parents[2] / "packages/python3/versions"
config = dict(line.split("=", 1) for line in manifest.read_text().splitlines() if "=" in line)
minor = config["PYTHON_MINOR"]
interpreter = f"python{minor}"
library = f"lib{interpreter}"
dist = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as tmp:
    combined = Path(tmp)
    packages = {}
    owners = {}
    links = {}
    for deb in sorted(dist.glob("*.deb")):
        def field(key):
            return subprocess.check_output(["dpkg-deb", "-f", deb, key], text=True).strip()

        name = field("Package")
        assert name not in packages
        packages[name] = (field("Version"), field("Depends"))
        with tempfile.TemporaryDirectory() as isolated:
            subprocess.run(["dpkg-deb", "-x", deb, isolated], check=True)
            for f in Path(isolated).rglob("*"):
                if f.is_dir() and not f.is_symlink():
                    continue
                path = "/" + str(f.relative_to(isolated))
                assert path not in owners, path
                owners[path] = name
                if f.is_symlink():
                    links[path] = os.readlink(f)
                if name == "python3":
                    assert path in links or path == "/usr/share/doc/python3/copyright", path
                else:
                    assert minor in path, path
        subprocess.run(["dpkg-deb", "-x", deb, combined], check=True)
    assert set(packages) == {library, interpreter, "python3"}
    expected_version = f"{config['VERSION']}-{config['REVISION']}" if config.get("REVISION") else config["VERSION"]
    version, depends = packages["python3"]
    assert version == expected_version
    assert depends == f"{interpreter} (= {version})"
    assert packages[interpreter][1].startswith(f"{library} (= {version}),")
    assert packages[library][1] == "firmware (>= 15.0), roothide (>= 0.1.0)"
    assert all(v == version for v, _ in packages.values())
    for key in ("python", "python3", "pip", "pip3", "pydoc3", "python3-config"):
        assert owners[f"/usr/bin/{key}"] == "python3"
    if "/usr/lib/pkgconfig/python3.pc" in owners:
        assert owners["/usr/lib/pkgconfig/python3.pc"] == "python3"
    for key in (interpreter, f"pip{minor}"):
        assert owners[f"/usr/bin/{key}"] == interpreter
    assert owners[f"/usr/lib/{interpreter}/os.py"] == library
    for link, target in links.items():
        assert not os.path.isabs(target), link
        dest = (combined / link[1:]).resolve(strict=True)
        dest.relative_to(combined.resolve())
    print(f"Verified {len(owners)} paths, {len(links)} links and exact dependencies")
