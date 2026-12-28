# Night Watch

A small stealth game. Steal three moon shards from a castle courtyard, then talk Osric, the guard,
into opening the gate. He judges and answers whatever you type.

- **His judgement** is `tev1-0.8b`, a model made to decide (834 MB, Apache-2.0). It answers two
  typed questions about what you said: is it an explanation or an evasion, and is it an insult. The
  probabilities are the game's rules: they move the suspicion, stretch his lantern's reach, and
  pick whether he lets you go, watches you or runs after you. You see them as bars.
- **His voice** is `qwen2.5-1.5b`, a chat model (986 MB, Apache-2.0). It is told what he decided and
  says it in his words, streamed. The plot never depends on what it happens to write.

All there is of AI is in [`minds.gd`](minds.gd), with the two nodes in `game.tscn`.

## Play

From the released `cav-runtime-godot-example-<version>.zip`: open `night-watch/project.godot` with
Godot 4.3 or later and press F5. From a clone of the repository, first run
`python3 scripts/example.py`, which puts the addon in this folder.

The title offers to download the two models: 1.8 GB, once. You can play meanwhile, or without them:
Osric then follows a few simple rules. After that, no network is needed.

Move with the arrows or WASD, press E next to Osric to talk to him. Keep out of his light; when he
stops you, explain yourself. You lose if the suspicion fills up or if he catches you in a chase.

## Tests

```sh
godot --headless --fixed-fps 60 --path . -s res://tests/run.gd     # the rules, with made-up models
godot --path . -- --bot --wait                                     # it plays by itself, with the real ones
godot --path . -- --bot --wait --lose
```

Everything drawn is code in this folder.
