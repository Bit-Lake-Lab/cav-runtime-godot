#!/usr/bin/env python3
"""Build the addon's own library into addons/cav_runtime/bin/<platform>/, beside the CAV
Runtime's (scripts/fetch-natives.py puts that one there).

Usage: python3 scripts/build.py [PLATFORM ...]     (default: this machine's)

  macos          clang, arm64 and x86_64 in one file (on Intel the runtime is reported missing)
  windows-x64    zig, or a Visual Studio prompt's cl
  linux-x64      zig (glibc 2.28), or $CXX on such a machine
  linux-arm64    zig (glibc 2.28), or $CXX on such a machine
  android-arm64  the Android NDK in $ANDROID_NDK_HOME (or the newest in $ANDROID_HOME/ndk)
  ios            Xcode, and fetch-natives.py's CavRuntimeFFI.xcframework: one framework with
                 the runtime inside
"""
import json
import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BIN = ROOT / "addons/cav_runtime/bin"
BUILD = ROOT / "build"
VERSION = json.loads((ROOT / "natives.json").read_text())["sdk"]
SOURCES = [str(p) for p in sorted((ROOT / "src").glob("*.cpp"))]
FLAGS = ["-std=c++17", "-O2", "-fvisibility=hidden", "-fvisibility-inlines-hidden", "-Wall", "-Wextra",
         "-Wno-missing-field-initializers", "-Wno-cast-function-type",
         f"-I{ROOT}/include", f"-I{ROOT}/thirdparty/godot", f"-I{BUILD}", f'-DCAV_GODOT_VERSION="{VERSION}"']


def run(*cmd):
    print("+", " ".join(str(c) for c in cmd if not str(c).startswith("-I")), flush=True)
    subprocess.run([str(c) for c in cmd], check=True)


def docs():
    """doc_classes/*.xml as a string the editor is given when the extension loads."""
    BUILD.mkdir(exist_ok=True)
    text = "".join(p.read_text(encoding="utf-8") for p in sorted((ROOT / "doc_classes").glob("*.xml")))
    # In pieces: compilers bound the length of one literal.
    pieces = [text[i:i + 4000] for i in range(0, len(text), 4000)] or [""]
    body = "\n".join('R"~~(' + p + ')~~"' for p in pieces)
    (BUILD / "doc_data.gen.h").write_text(f"#pragma once\nstatic const char kDocs[] =\n{body};\n", encoding="utf-8", newline="\n")


def macos():
    out = BIN / "macos/libcav_godot.dylib"
    run("xcrun", "clang++", *FLAGS, "-arch", "arm64", "-arch", "x86_64", "-mmacosx-version-min=11.0", "-dynamiclib",
        "-install_name", "@rpath/libcav_godot.dylib", "-Wl,-dead_strip", "-Wl,-x", *SOURCES, "-o", out)


def windows():
    out = BIN / "windows-x64/cav_godot.dll"
    if shutil.which("cl"):
        flags = [f for f in FLAGS if f.startswith(("-I", "-D"))]
        run("cl", "/nologo", "/std:c++17", "/O2", "/EHsc", "/MT", "/utf-8", "/LD", *flags, *SOURCES, f"/Fo{BUILD}\\", f"/Fe{out}", "/link",
            f"/IMPLIB:{BUILD}\\cav_godot.lib")
    else:
        run("zig", "c++", "-target", "x86_64-windows-gnu", *FLAGS, "-shared", "-s", *SOURCES, "-o", out)
    for extra in out.parent.iterdir():
        if extra.suffix in (".lib", ".pdb", ".exp"):
            extra.unlink()


def linux(arch, folder):
    out = BIN / folder / "libcav_godot.so"
    if shutil.which("zig"):
        cxx = ["zig", "c++", "-target", f"{arch}-linux-gnu.2.28"]
    else:
        cxx = [os.environ.get("CXX", "g++"), "-static-libstdc++", "-static-libgcc"]
    # nodelete: the C++ library linked in may leave exit handlers, which must find it there.
    run(*cxx, *FLAGS, "-fPIC", "-shared", "-s", "-pthread", "-Wl,-z,nodelete", "-Wl,-soname,libcav_godot.so", *SOURCES, "-ldl", "-o", out)


def android():
    ndk = os.environ.get("ANDROID_NDK_HOME")
    if not ndk:
        home = Path(os.environ.get("ANDROID_HOME", Path.home() / "Library/Android/sdk"))
        ndk = max((home / "ndk").iterdir(), key=lambda p: [int(x) for x in p.name.split(".") if x.isdigit()])
    clang = next(Path(ndk).glob("toolchains/llvm/prebuilt/*/bin/aarch64-linux-android24-clang++"))
    # 16 KB pages: Google Play asks for them.
    run(clang, *FLAGS, "-fPIC", "-shared", "-s", "-static-libstdc++", "-Wl,-soname,libcav_godot.so", "-Wl,-z,max-page-size=16384",
        *SOURCES, "-o", BIN / "android-arm64/libcav_godot.so")


INFO_PLIST = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>cav_godot</string>
<key>CFBundleIdentifier</key><string>com.bitlakelab.cav.godot</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>cav_godot</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>{version}</string>
<key>CFBundleVersion</key><string>{version}</string>
<key>CFBundleSupportedPlatforms</key><array><string>{platform}</string></array>
<key>MinimumOSVersion</key><string>15.0</string>
</dict></plist>
"""


def ios():
    xc = ROOT / "natives/ios/CavRuntimeFFI.xcframework"
    frameworks = []
    for slice_, sdk, target, name in (("ios-arm64", "iphoneos", "arm64-apple-ios15.0", "iPhoneOS"),
                                      ("ios-arm64-simulator", "iphonesimulator", "arm64-apple-ios15.0-simulator", "iPhoneSimulator")):
        lib = next((xc / slice_).glob("*.a"))
        symbols = subprocess.run(["xcrun", "nm", "-gUj", lib], capture_output=True, text=True).stdout
        decide = ["-DCAV_RUNTIME_HAS_DECIDE"] if "_cavs_mesh_decide" in symbols else []
        fw = BUILD / "ios" / slice_ / "cav_godot.framework"
        shutil.rmtree(fw, ignore_errors=True)
        fw.mkdir(parents=True)
        # Only the entry point is exported: the runtime's own symbols (compression, TLS...)
        # would clash with Godot's in an app linked statically.
        run("xcrun", "--sdk", sdk, "clang++", "-target", target, *FLAGS, "-DCAV_RUNTIME_LINKED", *decide, "-dynamiclib",
            "-install_name", "@rpath/cav_godot.framework/cav_godot", "-Wl,-exported_symbol,_cav_runtime_init", "-Wl,-dead_strip",
            *SOURCES, lib, "-framework", "Security", "-framework", "Foundation", "-framework", "QuartzCore", "-framework", "Metal",
            "-framework", "CoreGraphics", "-framework", "CoreFoundation", "-liconv", "-lobjc", "-o", fw / "cav_godot")
        run("xcrun", "strip", "-x", fw / "cav_godot")
        (fw / "Info.plist").write_text(INFO_PLIST.format(version=VERSION, platform=name))
        frameworks += ["-framework", fw]
    out = BIN / "ios/cav_godot.xcframework"
    shutil.rmtree(out, ignore_errors=True)
    run("xcodebuild", "-create-xcframework", *frameworks, "-output", out)
    shutil.rmtree(BUILD / "ios")


TARGETS = {"macos": macos, "windows-x64": windows, "linux-x64": lambda: linux("x86_64", "linux-x64"),
           "linux-arm64": lambda: linux("aarch64", "linux-arm64"), "android-arm64": android, "ios": ios}


def host():
    arm = platform.machine().lower() in ("arm64", "aarch64")
    return {"Darwin": "macos", "Windows": "windows-x64"}.get(platform.system(), "linux-arm64" if arm else "linux-x64")


def main():
    names = sys.argv[1:] or [host()]
    if any(n not in TARGETS for n in names):
        sys.exit(__doc__)
    docs()
    for name in names:
        (BIN / name).mkdir(parents=True, exist_ok=True)
        TARGETS[name]()


if __name__ == "__main__":
    main()
