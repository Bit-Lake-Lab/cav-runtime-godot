# Changelog

## [Unreleased]

## [0.1.2] - 2026-12-30

- CAV Runtime 0.13.0, from 0.10.0:
  - Several characters can think and answer at once: calls to one model are answered together, up to sixteen of them.
    Before, the second waited for the first to end. Together they usually finish sooner, and each one is slower than
    alone.
  - A long prompt no longer stops the answers already under way.
  - Removing a model gives back all of its disk space.
  - A data folder closed and opened again at once is no longer refused as in use.
- Models installed by earlier versions stay installed.
- Opening a data folder with other settings while another `CavRuntime` was closing it could leave the
  task, and later ones on that folder, waiting for ever, or fail. Now it waits for the closing one.

## [0.1.1] - 2026-12-28

- The repository is now `cav-runtime-godot`. The addon's folder, classes and nodes keep their names.
- [Night Watch](https://github.com/Bit-Lake-Lab/cav-runtime-godot/tree/main/examples/night-watch), a small game with a guard who judges and answers what you
  type, takes the place of the demo.
- Models converted with CavChat can be shipped inside a game: `preinstall.gd --converted`. The
  [guide](docs/converted-models.md) goes from the converter to the exported game.
- `preinstalled` also brings converted models, and does so for players who already have models of
  the catalog.
- The licence of the CAV Runtime libraries is final.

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
