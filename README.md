# CAV Runtime for Godot

AI models inside your game, on the player's machine: characters that talk, characters that
decide, embeddings, speech to text and text to speech. The runtime downloads a model once (or
finds it inside your game), and computes on the player's processor or graphics card. Nothing is
sent to a server to compute an answer.

For Godot 4.3 and later, from GDScript and C#.

## Install

1. Download `cav-runtime-godot-<version>.zip` from the
   [releases](https://github.com/Bit-Lake-Lab/cav-runtime-godot/releases) and unzip it into your project,
   so that you have `addons/cav_runtime/`.
2. Open the project. If the editor was already open, or is Godot 4.3, restart it once.

A clone of this repository has no libraries: see [Building](#building).

## A character that talks

Add a `CavChat` node to a scene:

```gdscript
@onready var smith: CavChat = $Smith

func _ready():
    smith.model = "qwen2.5-0.5b"
    smith.system_prompt = "You are Bruna, a blacksmith. Answer in one or two sentences."
    smith.loading.connect(func(phase, done, total): print(phase, " ", done, "/", total))
    smith.text_received.connect(func(piece): $Bubble.text += piece)
    smith.say("Can you mend my sword?")
```

It keeps the conversation, stops when the player interrupts (`say()` again, or `stop()`), and
calls your functions (`tools`, `tool_called`).

## A character that decides

`CavDecision` answers typed questions about a situation, with a probability for every option and
no text to parse. Use a model made to decide, such as `tev1-0.8b` (830 MB,
Apache-2.0). Any chat model answers too, but the smallest ones choose badly: in a trial with three
lines said to a guard, `tev1-0.8b` chose right each time, and `qwen2.5-0.5b` always the same option.

```gdscript
brain.model = "tev1-0.8b"
brain.questions = {
    "action": CavDecision.choice("What does the guard do?", {
        "attack": "the player is a threat", "talk": "the player is friendly", "flee": null}),
    "alarmed": CavDecision.yes_no("Is the guard alarmed?"),
}
brain.decide({"player": "draws a sword", "distance": 3})
var answers: Dictionary = await brain.decided
if answers and answers.action.choice == "attack":
    attack()
```

## An example game

[Night Watch](https://github.com/Bit-Lake-Lab/cav-runtime-godot/tree/main/examples/night-watch) is a small stealth game that uses both. You steal three moon
shards and talk a guard into opening the gate: a decision model judges what you type, its
probabilities move the game, and a chat model says the answer.

![The guard answers, and the bars show how he judged it](https://raw.githubusercontent.com/Bit-Lake-Lab/cav-runtime-godot/main/store/screenshot-3.png)

Download `cav-runtime-godot-example-<version>.zip` from the
[releases](https://github.com/Bit-Lake-Lab/cav-runtime-godot/releases), open it with Godot and press
F5. It has the addon inside, and downloads 1.8 GB of models if you ask it to.

## Everything else

`CavRuntime` has the whole runtime. Every call returns a `CavTask` at once and computes on
another thread; signals arrive on the main one.

```gdscript
var ai := CavRuntime.shared()
var task := ai.ensure("smollm-135m", {"threads": 4})
task.progress.connect(func(event): print(event))
await task.finished
if not task.is_ok():
    print(task.error_code, ": ", task.error_message)

task = ai.chat("smollm-135m", "Name a dragon.", {"max_tokens": 20})
await task.finished
print(task.text)          # task.result is the whole answer, task.json as it was written

task = ai.speak(voice_model, "Halt!")
await task.finished
$Voice.stream = CavAudio.from_wav(task.audio)
```

The class reference is in the editor: press F1 and look for `CavRuntime`.

In C#, `addons/cav_runtime/csharp/Cav.cs` has the same calls, typed; a `CavTask` can be awaited:

```csharp
using BitLakeLab.Cav;

var ai = CavRuntime.Shared;
await ai.Ensure("smollm-135m");
var reply = await ai.Chat("smollm-135m", "Hello!").OnText(piece => label.Text += piece);
```

## Models

By default a model is named by its id in Bit Lake Lab's catalog, and downloaded from its
publisher (Ollama or Hugging Face) the first time. `list_catalog()` lists them with their size,
licence and abilities. **A model's licence is its publisher's**: read it (`license()`) before you
ship a game that uses it. The catalog has chat, vision and speech models; embeddings and image
segmentation need a `source` of your own.

To use any other model, convert it with CavChat: **[Your own models](docs/converted-models.md)**
explains it step by step.

**[Choosing a model](docs/choosing-a-model.md)** says which one suits each task, what it takes of
disk and memory, and how fast it is on a small PC and on a Mac.

Models are kept in `user://cav_runtime`.

### Shipping a model inside the game

```sh
godot --headless --path . -s res://addons/cav_runtime/tools/preinstall.gd -- res://models smollm-135m
```

Add `models/*` to the export preset's filter of non-resource files, and before the first call:

```gdscript
CavRuntime.shared().preinstalled = "res://models"
```

Models converted with CavChat go in with `--converted <folder>`: see
[the guide](docs/converted-models.md#3-ship-it-inside-the-game).

The first run copies the folder to `user://` and needs no network. So the model takes its space
twice, and more than its download: smollm-135m is a 92 MB download and a 267 MB folder. The copy
is made only when the player has no models yet: to ship different ones in an update, also change
`data_dir`.

## Platforms

| | Shipped | Tested |
|---|---|---|
| macOS arm64 (13 or later) | yes | test suite and exported games, Godot 4.8; test suite, Godot 4.3 |
| Linux arm64 (glibc 2.28 or later) | yes | test suite and an exported game, Godot 4.8 |
| Linux x86-64 (glibc 2.28 or later) | yes | test suite, Godot 4.8 |
| Windows x86-64 | yes | test suite, Godot 4.8 |
| Android arm64 (7.0 or later) | yes | an exported game on an emulator, Android 15, with the addon 0.1.0 |
| iOS arm64 (15 or later) | yes | an exported game builds and links for devices; not run |

There is no runtime for Intel Macs, 32-bit systems, Windows on Arm, consoles or the web. On an
Intel Mac the addon loads and `CavRuntime.is_available()` is false; on the others its classes do
not exist.

- **Android**: turn on the `Internet` permission in the export preset, unless the models are
  inside the game.
- **iOS**: Godot's own export templates have no arm64 simulator, so test on a device.

## Things to know

- The library adds 35 to 85 MB to a game, before compression, on each platform.
- A model competes with the game for the machine. Give it fewer `threads`, or
  `{"device": "gpu"}`, and load it behind a loading screen (`CavModel`, `load_on_ready`).
- Small models are quick and often wrong: never put a secret in a prompt that the player must not
  read, and check what a model asks your game to do.
- `cancel()` stops a chat at its next piece of text and `ensure()` at its next step. Other calls
  run to their end in the background, unheard.
- `remove()` leaves part of a model on the disk with runtime 0.10.0: of smollm-135m, which takes
  276 MB, it frees 92. To free everything, close the runtime and delete its folder.
- When the game quits, calls are cancelled and waited for, five seconds at most.
- Importing a project for the first time with `godot --headless --import` can crash Godot 4.8
  as it quits, with any extension that has a class. The import is done by then: run it again.

## Building

The addon's own library is C++17 on the GDExtension C API, with no dependencies.

```sh
python3 scripts/fetch-natives.py macos      # the CAV Runtime, checked against natives.json
python3 scripts/build.py macos              # this addon's library; see --help for the others
godot --headless --path . --import
godot --headless --path . -s res://tests/run.gd
python3 scripts/package.py                  # dist/, with every platform fetched and built
```

`CAV_RUNTIME_LIBRARY` loads another copy of the runtime. A new runtime version is a new
`natives.json`.

## Licences

The addon's code is under the [Apache License 2.0](LICENSE). The CAV Runtime libraries it ships
are proprietary software of Bit Lake Lab, in binary form only: see
[LICENSE-BINARIES.md](LICENSE-BINARIES.md).
The third-party software inside the libraries is listed in `THIRD-PARTY-NOTICES.txt`, which the
released addon carries: ship it with your game too. In short: you may use the libraries, and
redistribute them unmodified inside the games you make with this addon, free of charge.
