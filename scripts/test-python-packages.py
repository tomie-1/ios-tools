"""Verify the three debs independently, then check their combined symlinks."""
from pathlib import Path
import os
import subprocess
import sys
import tempfile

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
                    assert "3.13" in path, path
        subprocess.run(["dpkg-deb", "-x", deb, combined], check=True)
    assert set(packages) == {"libpython3.13", "python3.13", "python3"}
    version, depends = packages["python3"]
    assert depends == f"python3.13 (= {version})"
    assert packages["python3.13"][1].startswith(f"libpython3.13 (= {version}),")
    assert all(v == version for v, _ in packages.values())
    for key in ("python", "python3", "pip", "pip3", "pydoc3", "python3-config"):
        assert owners[f"/usr/bin/{key}"] == "python3"
    for key in ("python3.13", "pip3.13"):
        assert owners[f"/usr/bin/{key}"] == "python3.13"
    assert owners["/usr/lib/python3.13/os.py"] == "libpython3.13"
    for link, target in links.items():
        assert not os.path.isabs(target), link
        dest = (combined / link[1:]).resolve(strict=True)
        dest.relative_to(combined.resolve())
    print(f"Verified {len(owners)} paths, {len(links)} links and exact dependencies")
