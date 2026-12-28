# Your own models: convert them with CavChat

The catalog has a few hundred models ready to use. For any other, such as one you fine-tuned,
[CavChat](https://github.com/Bit-Lake-Lab/cavchat/releases) for the desktop converts it to the CAV
format, and your game loads it from a folder. This guide was checked with CavChat 0.1.3 and CAV
Runtime 0.10.0.

**The licence comes with the model.** Converting does not change it: before you ship a model in a
game, read the licence of the original and do what it asks (credit, notices, limits of use).

## 1. Convert

1. Install CavChat for macOS, Windows or Linux from its
   [releases](https://github.com/Bit-Lake-Lab/cavchat/releases) and open it.
2. Go to **Tools › Model converter**.
3. Choose the model. The converter reads:
   - a Hugging Face or MLX folder (`config.json` and `*.safetensors`),
   - a GGUF file,
   - a folder with a PyTorch checkpoint,
   - a nanoGPT `ckpt.pt`,
   - a llama2.c `.bin`.
4. Give it a **name**. It is what your game will ask for: short, in lower case, without spaces, such
   as `village-elder`.
5. Choose the **precision**. *Same as the original* changes nothing. *4-bit (Q4_K_M)* is about a
   quarter of a 16-bit model's size and suits most games; *8-bit (Q8_0)* is about half, and closer
   to the original.
6. Choose where to **save**: by default, `Documents/CavChat/Converted`. If you choose a folder that
   has other files, the models go to `CAVS DB models` inside it.

The result is a folder with `superblock.json`, `metadata.sqlite`, `store` and a few more: a CAVS DB
repository. Keep it whole. Every model you save to the same place goes into the same folder, and a
model converted again under the same name becomes its next version: `village-elder@v2`.

## 2. Try it from the folder

While you develop, give the runtime that folder as its `source`, before the first call:

```gdscript
var ai := CavRuntime.shared()
ai.source = "/Users/me/Documents/CavChat/Converted"

elder.model = "village-elder"   # a CavChat node
elder.say("Who built this village?")
```

The catalog's models go on working next to yours. If a model of yours has the same name
as one of the catalog, the catalog's is loaded, so choose another.

The folder must exist and be writable, also after the model has been loaded once. So `source`
cannot point into `res://` in an exported game. Do this instead:

## 3. Ship it inside the game

```sh
godot --headless --path . -s res://addons/cav_runtime/tools/preinstall.gd -- \
    res://models --converted /Users/me/Documents/CavChat/Converted
```

It copies the folder to `res://models/source` and prints the name to load each model by, such as
`village-elder@v1`. Models of the catalog can go along: add their ids at the end of the command.
All the models of the converted folder are copied, so convert into a folder of its own what you
want to ship.

Then:

1. Add `models/*` to the export preset, in **Resources › Filters to export non-resource
   files/folders**.
2. Leave `source` empty, and before the first call:

   ```gdscript
   CavRuntime.shared().preinstalled = "res://models"
   ```

3. Name the model **with its version**:

   ```gdscript
   elder.model = "village-elder@v1"
   ```

   The plain name is looked up in the catalog first, and that fails on a computer with no network.
   With the version, or with `CavRuntime.shared().catalog = ""`, the game needs none.

The first run copies the models from the game to `user://cav_runtime`, with progress in the
`loading` signal (phase `preinstall`). Count on about three times the size of the model on the
player's disk: a model of 86 MB took 86 MB in the game and 175 more once it had been loaded, besides
the game's own copy.

To ship another version later, convert it again, make `res://models` anew and change `data_dir`,
for instance to `user://cav_runtime_2`: a player who has converted models already keeps the old
ones otherwise.

## What to expect

- **Chat** models of the usual architectures work. A model without a chat template only continues
  the text it is given.
- **Decisions** (`CavDecision`, `decide()`) work with converted chat models, as well or as badly as
  the model decides. The converter in CavChat 0.1.3 is older than the support for the new families
  of decision models (Clef, GLiClass, GLiNER2, NanoJev), so it cannot convert those yet. Use
  `tev1-0.8b`, from the catalog.
- CavChat 0.1.3 converts models but does not chat with the ones you converted: try them in your
  project, from the folder (step 2), before you ship them.

## If it fails

| Error | Why |
|---|---|
| `MESH-E-NOT-FOUND` | The name is not in the folder, or the folder does not exist. |
| *attempt to write a readonly database*, or *is not in this cache* | The folder is read-only. Copy it somewhere else, or ship it as in step 3. |
| `MESH-E-UNAVAILABLE`, *no catalog* | No network, and the model was named without its version. |
