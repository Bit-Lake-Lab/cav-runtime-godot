#!/usr/bin/env python3
"""Export a small game with the addon for macOS or Linux, run the exported game, and check that it
finds the runtime library and the models shipped inside it, with no network.

Usage: python3 tests/export.py --godot GODOT --template FILE --models DIR [--arch universal]

FILE is macos.zip or linux_release.<arch> of Godot's export templates; DIR a data folder with
smollm-135m installed (tools/preinstall.gd makes one). A converted model (tests/data) goes with it.
The game is made in a temporary folder.
"""
import argparse
import platform
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

PROJECT = """config_version=5
[application]
config/name="CavExport"
run/main_scene="res://main.tscn"
[rendering]
renderer/rendering_method="gl_compatibility"
textures/vram_compression/import_etc2_astc=true
"""
SCENE = """[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://main.gd" id="1"]
[node name="Main" type="Node"]
script = ExtResource("1")
"""
SCRIPT = """extends Node

func _ready() -> void:
	print("exported: ", not OS.has_feature("editor"), " in ", OS.get_executable_path())
	var ai := CavRuntime.shared()
	ai.preinstalled = "res://models"
	ai.catalog = "http://127.0.0.1:9/none"
	var chat := CavChat.new()
	add_child(chat)
	chat.max_tokens = 12
	chat.failed.connect(func(code: String, message: String) -> void: print("FAILED ", code, " ", message))
	chat.say("Say hello.")
	var text: String = await chat.replied
	print("runtime ", CavRuntime.get_runtime_version(), " says: ", text)
	chat.stop()
	var own := CavChat.new()
	add_child(own)
	own.model = "tiny-stories@v1"
	own.max_tokens = 12
	own.failed.connect(func(code: String, message: String) -> void: print("FAILED ", code, " ", message))
	own.say("Once upon a time")
	var story: String = await own.replied
	print("the converted model says: ", story)
	await ai.close().finished
	print("OK" if text and story else "NOTHING SAID")
	get_tree().quit()
"""
PRESET = """[preset.0]
name="game"
platform="{platform}"
runnable=true
export_filter="all_resources"
include_filter="models/*"
exclude_filter=""
export_path=""
[preset.0.options]
custom_template/release="{template}"
binary_format/architecture="{arch}"
application/bundle_identifier="com.bitlakelab.cav.exporttest"
codesign/codesign=1
notarization/notarization=0
"""


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--godot", required=True)
    ap.add_argument("--template", type=Path, required=True)
    ap.add_argument("--models", type=Path, required=True)
    mac = platform.system() == "Darwin"
    ap.add_argument("--arch", default="arm64" if mac or platform.machine() == "aarch64" else "x86_64")
    args = ap.parse_args()
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
        tmp = Path(tmp)
        game = tmp / "game"
        shutil.copytree(ROOT / "addons", game / "addons", ignore=shutil.ignore_patterns(*(
            ["windows-*", "linux-*", "android-*", "ios"] if mac else ["windows-*", "macos", "android-*", "ios"])))
        shutil.copytree(args.models, game / "models", ignore=shutil.ignore_patterns("source"))
        shutil.copytree(ROOT / "tests/data/tiny-stories", game / "models/source")
        (game / "project.godot").write_text(PROJECT)
        (game / "main.tscn").write_text(SCENE)
        (game / "main.gd").write_text(SCRIPT)
        (game / "export_presets.cfg").write_text(PRESET.format(platform="macOS" if mac else "Linux", template=args.template.resolve(), arch=args.arch))
        out = tmp / "out" / ("Game.app" if mac else "game")
        out.parent.mkdir()
        # Twice: Godot 4.8 for Linux crashes as it quits from the import that finds a new extension.
        for _ in range(2):
            subprocess.run([args.godot, "--headless", "--path", game, "--import"], capture_output=True)
        made = subprocess.run([args.godot, "--headless", "--path", game, "--export-release", "game", out], capture_output=True, text=True)
        exe = next((out / "Contents/MacOS").iterdir(), None) if mac and out.exists() else out
        if made.returncode or not exe or not exe.exists():
            raise SystemExit(f"the export failed:\n{made.stdout}\n{made.stderr}")
        shutil.rmtree(game)  # nothing of the project may be found there
        for f in sorted(p for p in out.parent.rglob("*") if p.is_file()):
            print(f"{f.stat().st_size:>12} {f.relative_to(out.parent)}")
        if mac:
            subprocess.run(["codesign", "--verify", "--deep", "--strict", "--verbose=1", out], check=True)
        home = tmp / "home"
        home.mkdir()
        ran = subprocess.run([exe, "--headless"], capture_output=True, text=True, timeout=300, cwd="/",
                             env={"HOME": str(home), "XDG_DATA_HOME": str(home / "data"), "PATH": "/usr/bin:/bin"})
        print(ran.stdout, ran.stderr)
        if "\nOK" not in ran.stdout or ran.returncode:
            raise SystemExit("the exported game did not answer")


if __name__ == "__main__":
    main()
