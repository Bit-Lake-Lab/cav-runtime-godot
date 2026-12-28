#!/usr/bin/env python3
"""Put the addon into examples/night-watch, so that Godot can open that project.

It is a copy of this repository's addon if its libraries are here (scripts/fetch-natives.py and
scripts/build.py), or else the released one, downloaded from GitHub and checked.
"""
import hashlib
import io
import json
import shutil
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ADDON = ROOT / "addons/cav_runtime"
TO = ROOT / "examples/night-watch/addons/cav_runtime"


def main():
    shutil.rmtree(TO, ignore_errors=True)
    if any((ADDON / "bin").glob("*/*cav_godot*")):
        shutil.copytree(ADDON, TO)
        print("copied addons/cav_runtime")
    else:
        version = json.loads((ROOT / "natives.json").read_text())["sdk"]
        name = f"cav-runtime-godot-{version}.zip"
        base = f"https://github.com/Bit-Lake-Lab/cav-runtime-godot/releases/download/v{version}/"
        print("downloading", name, flush=True)
        data = urllib.request.urlopen(base + name).read()
        sums = dict(reversed(line.split()) for line in urllib.request.urlopen(base + "SHA256SUMS").read().decode().splitlines())
        if hashlib.sha256(data).hexdigest() != sums[name]:
            raise SystemExit(f"{name}: its SHA-256 is not the published one")
        zipfile.ZipFile(io.BytesIO(data)).extractall(TO.parent.parent)
    print("open examples/night-watch/project.godot with Godot 4.3 or later")


if __name__ == "__main__":
    main()
