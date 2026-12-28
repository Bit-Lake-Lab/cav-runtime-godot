#!/usr/bin/env python3
"""Download the CAV Runtime libraries named in natives.json, check them, and put each in
addons/cav_runtime/bin/<platform>/ (the iOS XCFramework in natives/ios/, for build.py).

Usage: python3 scripts/fetch-natives.py [--from DIR] [PLATFORM ...]     (default: every one)

--from takes the archives from a folder instead of downloading them; their SHA-256 is checked
all the same.
"""
import argparse
import hashlib
import json
import shutil
import sys
import tarfile
import tempfile
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def sha256(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def main():
    spec = json.loads((ROOT / "natives.json").read_text())
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--from", dest="source", type=Path)
    ap.add_argument("platforms", nargs="*", metavar="PLATFORM", help=", ".join(spec["platforms"]))
    args = ap.parse_args()
    for name in args.platforms or spec["platforms"]:
        if name not in spec["platforms"]:
            sys.exit(f"unknown platform {name}: one of {', '.join(spec['platforms'])}")
        info = spec["platforms"][name]
        out = ROOT / ("natives/ios" if name == "ios" else f"addons/cav_runtime/bin/{name}")
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            archive = (args.source or tmp) / info["archive"]
            if not args.source:
                print("downloading", info["archive"], flush=True)
                with urllib.request.urlopen(info.get("url") or spec["release"] + info["archive"]) as r, archive.open("wb") as f:
                    shutil.copyfileobj(r, f)
            if sha256(archive) != info["sha256"]:
                sys.exit(f"{archive.name}: its SHA-256 is not the one in natives.json")
            x = tmp / "x"
            if archive.suffix == ".zip":
                with zipfile.ZipFile(archive) as z:
                    z.extractall(x)
            else:
                with tarfile.open(archive) as t:
                    t.extractall(x, filter="data")
            for stamp in x.rglob("BUILT_FROM"):
                if stamp.read_text().strip() != spec["built_from"]:
                    sys.exit(f"{archive.name} is built from {stamp.read_text().strip()}, natives.json says {spec['built_from']}")
            wanted = info.get("member", info["lib"])
            lib = next(p for p in x.rglob(info["lib"]) if p.as_posix().endswith(wanted))
            out.mkdir(parents=True, exist_ok=True)
            to = out / info["lib"]
            if to.is_dir():
                shutil.rmtree(to)
            shutil.move(lib, to)
        print(f"{name}: {to.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
