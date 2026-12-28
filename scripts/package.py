#!/usr/bin/env python3
"""Make the release: dist/cav-runtime-godot-<version>.zip (addons/cav_runtime with every
platform's libraries and the licences), dist/cav-runtime-godot-demo-<version>.zip and SHA256SUMS.

Usage: python3 scripts/package.py [PLATFORM ...]     (default: every one; fewer, for a test)

scripts/fetch-natives.py and scripts/build.py come first; what they did not make is an error.
"""
import hashlib
import json
import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ADDON = ROOT / "addons/cav_runtime"
JUNK = {".DS_Store", "Thumbs.db"}


def add(z, path, name):
    # The same files make the same zip.
    info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = (0o755 if path.suffix in (".so", ".dylib", ".dll") or path.name == "cav_godot" else 0o644) << 16
    z.writestr(info, path.read_bytes(), compresslevel=9)


def main():
    spec = json.loads((ROOT / "natives.json").read_text())
    version = spec["sdk"]
    if f'config/version="{version}"' not in (ROOT / "project.godot").read_text(encoding="utf-8"):
        sys.exit("project.godot and natives.json disagree on the version")
    if f"## [{version}]" not in (ROOT / "CHANGELOG.md").read_text(encoding="utf-8"):
        sys.exit(f"CHANGELOG.md has no {version}")
    platforms = sys.argv[1:] or list(spec["platforms"])
    listed = set(re.findall(r'bin/([\w-]+)/([\w.]+)"', (ADDON / "cav_runtime.gdextension").read_text()))
    for platform, name in sorted(listed):
        if platform in platforms and not (ADDON / "bin" / platform / name).exists():
            sys.exit(f"addons/cav_runtime/bin/{platform}/{name} is missing")

    if not (ADDON / "THIRD-PARTY-NOTICES.txt").exists():
        sys.exit("addons/cav_runtime/THIRD-PARTY-NOTICES.txt is missing: scripts/fetch-natives.py brings it")

    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    addon = dist / f"cav-runtime-godot-{version}.zip"
    with zipfile.ZipFile(addon, "w") as z:
        for name in ("LICENSE", "LICENSE-BINARIES.md", "NOTICE", "README.md", "CHANGELOG.md"):
            add(z, ROOT / name, f"addons/cav_runtime/{name}")
        for path in sorted(ADDON.rglob("*")):
            parts = path.relative_to(ADDON).parts
            if path.is_file() and path.name not in JUNK and (parts[0] != "bin" or parts[1] in platforms):
                add(z, path, path.relative_to(ROOT).as_posix())
    demo = dist / f"cav-runtime-godot-demo-{version}.zip"
    with zipfile.ZipFile(demo, "w") as z:
        for path in [ROOT / "project.godot", ROOT / "icon.svg", ROOT / "icon.svg.import", ROOT / "LICENSE", *sorted((ROOT / "demo").rglob("*"))]:
            if path.is_file() and path.name not in JUNK:
                add(z, path, path.relative_to(ROOT).as_posix())
    sums = "".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n" for p in (addon, demo))
    (dist / "SHA256SUMS").write_text(sums)
    print(sums, end="")
    print(f"{addon.name}: {addon.stat().st_size / 1e6:.0f} MB")


if __name__ == "__main__":
    main()
