#!/usr/bin/env python3
"""Download the CAV Runtime libraries named in natives.json, check them, and put each in
addons/cav_runtime/bin/<platform>/ (the iOS XCFramework in natives/ios/, for build.py).

Usage: python3 scripts/fetch-natives.py [--from DIR] [PLATFORM ...]     (default: every one)

--from takes the archives from a folder instead of downloading them; their SHA-256 is checked
all the same. While the repository is private, the download uses $GH_TOKEN, $GITHUB_TOKEN or the
gh command's login.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import urllib.error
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


def token():
    for name in ("GH_TOKEN", "GITHUB_TOKEN"):
        if os.environ.get(name):
            return os.environ[name]
    if shutil.which("gh"):
        return subprocess.run(["gh", "auth", "token"], capture_output=True, text=True).stdout.strip()
    return ""


def fetch(release, name):
    """The asset of a release: by its public address or, for a private repository, by GitHub's API."""
    try:
        return urllib.request.urlopen(release + name)
    except urllib.error.HTTPError as e:
        if e.code != 404:
            raise
    key = token()
    if not key:
        sys.exit(f"{release}{name}: not found. If the repository is private, set GH_TOKEN")

    def api(url, accept):
        request = urllib.request.Request(url, headers={"Accept": accept})
        # Not to be sent on to the storage that GitHub redirects to.
        request.add_unredirected_header("Authorization", f"Bearer {key}")
        return urllib.request.urlopen(request)

    repo, tag = re.fullmatch(r"https://github\.com/([^/]+/[^/]+)/releases/download/([^/]+)/", release).groups()
    try:
        with api(f"https://api.github.com/repos/{repo}/releases/tags/{tag}", "application/vnd.github+json") as r:
            assets = {a["name"]: a["url"] for a in json.load(r)["assets"]}
    except urllib.error.HTTPError as e:
        sys.exit(f"the release {tag} of {repo}: {e} (does it exist, and may this token read it?)")
    if name not in assets:
        sys.exit(f"{name} is not in the release {tag} of {repo}")
    return api(assets[name], "application/octet-stream")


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
                with fetch(spec["release"], info["archive"]) as r, archive.open("wb") as f:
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
            shutil.copyfile(next(x.rglob("THIRD-PARTY-NOTICES.txt")), ROOT / "addons/cav_runtime/THIRD-PARTY-NOTICES.txt")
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
