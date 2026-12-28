# CAV Runtime binaries

> **DRAFT — terms to be confirmed by Bit Lake Lab (legal review).** Nothing in this file is
> final. Until it is, ask Bit Lake Lab before you redistribute the binaries in any way not
> described below.

The source code in this repository is licensed under the Apache License 2.0 ([LICENSE](LICENSE)).
That licence does **not** cover the prebuilt CAV Runtime binaries in the released addon:

| file | platform |
|---|---|
| `bin/macos/libmesh_ffi.dylib` | macOS arm64 |
| `bin/windows-x64/mesh_ffi.dll` | Windows x86-64 |
| `bin/linux-x64/libmesh_ffi.so`, `bin/linux-arm64/libmesh_ffi.so` | Linux x86-64 and arm64 |
| `bin/android-arm64/libmesh_ffi.so` | Android arm64 |
| the runtime linked into `bin/ios/cav_godot.xcframework` | iOS arm64, device and simulator |

The runtime is proprietary software of Bit Lake Lab. It is distributed in binary form only; its
source code is not published.

You may use the binaries, and redistribute them unmodified inside the games and applications you
build with this addon.

The libraries include third-party software under its own licences: `THIRD-PARTY-NOTICES.txt`, in the
released addon, lists it. A game that ships the libraries should carry that file, or its text in
the credits.

The full terms will be written after that review.
