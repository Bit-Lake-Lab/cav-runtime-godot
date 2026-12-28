# Changelog

## [0.1.0] - 2026-12-28

The first version, with CAV Runtime 0.10.0, for Godot 4.3 and later.

- `CavRuntime` and `CavTask`: the whole runtime from GDScript, off the main thread. Models are
  downloaded with progress; chat streams; every call can be cancelled.
- `CavChat`, `CavDecision` and `CavModel`: nodes for a character that talks, one that decides,
  and a model loaded ahead of time. `CavAudio` converts between Godot's sounds and WAV files.
- `Cav.cs`: the same calls in C#, typed and awaitable.
- Models shipped inside the game, used with no network (`preinstalled`).
- Libraries for macOS arm64, Windows x86-64, Linux x86-64 and arm64, Android arm64, iOS arm64.
- Decisions (`decide()`, `CavDecision`) with a model made to decide, such as
  `tev1-0.8b`, or with a chat model.
