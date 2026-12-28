#!/usr/bin/env python3
"""Make the release: dist/cav-runtime-godot-<version>.zip (addons/cav_runtime with every
platform's libraries, the licences and the guides), dist/cav-runtime-godot-example-<version>.zip (the
game of examples/night-watch with the same addon inside) and SHA256SUMS.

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
EXAMPLE = ROOT / "examples/night-watch"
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
    if f'config/version="{version}"' not in (EXAMPLE / "project.godot").read_text(encoding="utf-8"):
        sys.exit("the example's project.godot has another version")
    platforms = sys.argv[1:] or list(spec["platforms"])
    listed = set(re.findall(r'bin/([\w-]+)/([\w.]+)"', (ADDON / "cav_runtime.gdextension").read_text()))
    for platform, name in sorted(listed):
        if platform in platforms and not (ADDON / "bin" / platform / name).exists():
            sys.exit(f"addons/cav_runtime/bin/{platform}/{name} is missing")

    if not (ADDON / "THIRD-PARTY-NOTICES.txt").exists():
        sys.exit("addons/cav_runtime/THIRD-PARTY-NOTICES.txt is missing: scripts/fetch-natives.py brings it")

    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    for old in dist.glob("*"):
        old.unlink()

    def add_addon(z, base):
        for path in (*(ROOT / n for n in ("LICENSE", "LICENSE-BINARIES.md", "NOTICE", "README.md", "CHANGELOG.md")), *sorted((ROOT / "docs").glob("*.md"))):
            add(z, path, f"{base}addons/cav_runtime/{path.relative_to(ROOT).as_posix()}")
        for path in sorted(ADDON.rglob("*")):
            parts = path.relative_to(ADDON).parts
            if path.is_file() and path.name not in JUNK and (parts[0] != "bin" or parts[1] in platforms):
                add(z, path, base + path.relative_to(ROOT).as_posix())

    addon = dist / f"cav-runtime-godot-{version}.zip"
    with zipfile.ZipFile(addon, "w") as z:
        add_addon(z, "")
    example = dist / f"cav-runtime-godot-example-{version}.zip"
    with zipfile.ZipFile(example, "w") as z:
        add_addon(z, "night-watch/")
        add(z, ROOT / "LICENSE", "night-watch/LICENSE")
        for path in sorted(EXAMPLE.rglob("*")):
            parts = path.relative_to(EXAMPLE).parts
            if path.is_file() and path.name not in JUNK and parts[0] not in ("addons", ".godot"):
                add(z, path, "night-watch/" + path.relative_to(EXAMPLE).as_posix())
    sums = "".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n" for p in (addon, example))
    (dist / "SHA256SUMS").write_text(sums)
    print(sums, end="")
    for made in (addon, example):
        print(f"{made.name}: {made.stat().st_size / 1e6:.0f} MB")


if __name__ == "__main__":
    main()
