# Godot Asset Store: what to put in each field

The form is at <https://store.godotengine.org/asset/new/>. Rules read on 2026-12-28:
[guidelines](https://store.godotengine.org/guidelines/), [help](https://store.godotengine.org/help/),
[terms](https://store.godotengine.org/terms/),
[how to submit](https://docs.godotengine.org/en/stable/community/asset_store/submitting_to_asset_store.html).

## Before

- This repository is public, and the release `v0.1.1` has the two zips.
- An account on the store. The terms of service are to be accepted by whoever publishes.

## Upload Asset

| Field | Value |
|---|---|
| Publisher name | Bit Lake Lab |
| Publisher URL slug | `bit-lake-lab` |
| Asset name | CAV Runtime |
| Asset URL slug | `cav-runtime` |

## Settings

**Summary**

> Run AI models inside your game, on the player's computer: characters that talk, characters that decide, speech and embeddings. From GDScript and C#.

**Description**

> CAV Runtime runs AI models inside your game, on the player's own computer. No server computes the answers, there is no cost per use, and what the player types stays on their machine.
>
> **Nodes**
>
> - `CavChat` is a character that talks. It streams its answer, keeps the conversation, stops when interrupted and can call your functions.
> - `CavDecision` is a character that decides. It answers typed questions about a situation with a probability for every option, so there is no text to parse.
> - `CavModel` loads a model ahead of time, with progress for your loading screen.
>
> `CavRuntime` has everything else: a catalog of models, images for the models that see, text to speech, speech to text, embeddings, and progress and cancellation for every download. Calls run on their own threads, so the game does not wait. The classes are documented in the editor, and there is a typed C# wrapper with `await`.
>
> **Models**
>
> Models are downloaded the first time they are used, or shipped inside your game to work with no network. You can also convert your own with the free CavChat application. Each model has the licence of its publisher: read it before you ship a game with it.
>
> **Example**
>
> Night Watch, a small stealth game in the repository's releases. You steal three moon shards and talk a guard into opening the gate. One model judges what you type, and its probabilities move the game; another says the answer.
>
> **Platforms**
>
> macOS (Apple silicon), Windows x86-64, Linux x86-64 and arm64, Android arm64 and iOS arm64. The test suite runs on the desktop ones. Android was tried on an emulator, and iOS builds for devices but has not been run. There is no version for the web, consoles or Intel Macs.
>
> **Licence**
>
> The add-on's source code is under the Apache License 2.0. It includes the CAV Runtime libraries, which are proprietary software of Bit Lake Lab in binary form. You may use them, and redistribute them unmodified inside the games and applications you build with this add-on, free of charge. The terms are in `LICENSE-BINARIES.md`, and the notices of third-party software in `THIRD-PARTY-NOTICES.txt`, both inside the add-on.

| Field | Value |
|---|---|
| Asset type | Addon |
| Tags (10 at most) | `ai`, `llm`, `npc`, `dialogue`, `gdextension`, `gdscript`, `csharp`, `offline`, `speech` |
| License | Apache-2.0. If the form has a field for more licences or notes: *CAV Runtime libraries: proprietary, free to use and redistribute unmodified inside games (LICENSE-BINARIES.md)* |
| Link to source code | <https://github.com/Bit-Lake-Lab/cav-runtime-godot> |

Use the form's suggestions for tags: if it has `npcs` and not `npc`, take the one it has. A tag must
not be the asset's name.

About the licence: the guidelines ask that the listing's licence match the one in the download, and
do not say anything about proprietary libraries next to open source. The description explains both;
the reviewer may ask.

**AI usage disclosure** (mandatory when AI was used)

> AI tools were used as an aid in developing this add-on: in writing its source code, tests and documentation, the example game (whose graphics are drawn by its code) and this listing. The result was tested with automated tests on macOS, Windows and Linux. The add-on's purpose is also to run AI models inside games; it does not include any model.

## Media

| Field | File |
|---|---|
| Thumbnail (16:9, required) | `thumbnail.png`, 1280×720: a piece of the example game, with the add-on's icon |
| Screenshots, 1920×1080 | `screenshot-1.png` the courtyard; `screenshot-2.png` the guard asks; `screenshot-3.png` his answer, and how he judged; `screenshot-4.png` the chase; `screenshot-5.png` the class reference in the editor |
| Video | The store takes a YouTube or PeerTube link. Upload `night-watch.mp4` (49 s, 1920×1080, no sound) and paste its address. It is a real game with both models, at real speed, played by `tests/bot.gd` on an Apple M5 Pro |

## Versions

| Field | Value |
|---|---|
| File | `cav-runtime-godot-0.1.1.zip` (133 MB; the limit is 1 GB) |
| Version | 0.1.1 |
| Minimum Godot version | 4.3 |
| Maximum Godot version | empty (tested with 4.3 and 4.8) |

**Changelog**

> First version on the store, with CAV Runtime 0.10.0.
>
> - Chat, decision and model nodes, for GDScript and C#.
> - Models from the catalog, or your own converted with CavChat, downloaded or shipped inside the game.
> - Libraries for macOS, Windows, Linux, Android and iOS.

**Additional information**

> Unzip it into your project. If the editor is open, or is Godot 4.3, restart it once. The example game is in the repository's releases.

## Pricing

Free. No donation link. Leave the reviews on.

## Then

**Overview › Submit.** The asset goes into the review queue, and the store says why if it is rejected.
