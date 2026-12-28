# Choosing a model

What each model needs, measured, and what it is good for. All of them are in the catalog: use the
name in the first column. They run on the processor alone; a graphics card makes them faster.

## By task

| You want | Start with | Why |
|---|---|---|
| To check that everything works | `smollm-135m` | The smallest download. It does not hold a conversation |
| A character that talks, light | `qwen2.5-1.5b` | The smallest that stayed in its role in our game |
| A character with more personality | `qwen3.5-2b`, `granite4.1-3b` or `qwen3-4b-instruct` | Livelier answers, for a machine with 8 GB or more |
| A character that decides | `tev1-0.8b` | Made to decide: a probability for each of your options |
| To talk and decide with one model | `granite4.1-3b` | It answered our three guard questions right, but takes four times as long as `tev1-0.8b` |
| To understand a picture | `qwen3.5-0.8b` or `qwen3.5-2b` | They read images as well as text |
| A voice, in English | `phonon-31m-en` | Small, and several times faster than real time |
| A voice, in another language | `pocket-tts-100m-es`, `-fr`, `-de`, `-it`, `-pt`, `-nl` | One model for each language |
| To understand what the player says aloud | `parakeet-tdt-0.6b-v3` | 25 European languages |

## What they need

| Model | Download | On disk | Memory, at most | Computer's memory | Licence |
|---|---|---|---|---|---|
| `smollm-135m` | 92 MB | 0.3 GB | 0.3 GB | 4 GB | Apache-2.0 |
| `qwen2.5-0.5b` | 398 MB | 1.2 GB | 0.9 GB | 4 GB | Apache-2.0 |
| `qwen3-0.6b` | 523 MB | 1.6 GB | 1.1 GB | 4 GB | Apache-2.0 |
| `gemma3-1b` | 806 MB | 2.4 GB | 1.8 GB | 4 GB | Gemma's terms |
| **`tev1-0.8b`** | 834 MB | 2.5 GB | 1.8 GB | 4 GB | Apache-2.0 |
| **`qwen2.5-1.5b`** | 986 MB | 3.0 GB | 2.2 GB | 4 GB | Apache-2.0 |
| `qwen3.5-0.8b` | 1.0 GB | 3.1 GB | 2.0 GB | 4 GB | Apache-2.0 |
| `qwen3-1.7b` | 1.4 GB | 4.1 GB | 2.5 GB | 4 GB | Apache-2.0 |
| `granite4.1-3b` | 2.1 GB | 6.3 GB | 4.4 GB | 8 GB | Apache-2.0 |
| `qwen3-4b-instruct` | 2.5 GB | 7.5 GB | 5.4 GB | 8 GB | Apache-2.0 |
| `qwen3.5-2b` | 2.7 GB | 8.1 GB | 4.4 GB | 8 GB | Apache-2.0 |
| `phonon-31m-en` (voice) | 104 MB | 0.2 GB | 0.4 GB | 4 GB | Apache-2.0 |
| `pocket-tts-100m-es` (voice) | 232 MB | 0.4 GB | 0.6 GB | 4 GB | CC-BY-4.0 |
| `kokoro-82m` (voice) | 368 MB | 0.9 GB | 0.9 GB | 4 GB | Apache-2.0 |
| `parakeet-tdt-0.6b-v3` (listening) | 2.5 GB | 2.0 GB | 1.4 GB | 4 GB | CC-BY-4.0 |

- **On disk** is what the player's folder takes once the model has been used: about three times the
  download for a chat model.
- **Memory, at most** is the highest we saw on Windows, Linux and macOS. It is all the process took,
  without a game around it. Two models loaded at once add up.
- **Computer's memory** is the minimum the catalog gives. Your game needs its own on top.
- The two in bold are the ones [Night Watch](../examples/night-watch) uses.

## How fast they are

Words arrive at about three quarters of the number of tokens. People read four or five words a
second, so 10 tokens a second is already faster than reading.

| Model | Small PC, no graphics card | Apple M5 Pro, processor | Apple M5 Pro, graphics |
|---|---|---|---|
| `smollm-135m` | 270–360 tokens/s | 500–740 | 610–700 |
| `qwen2.5-0.5b` | 82–105 | 220–240 | 340–360 |
| `qwen3-0.6b` | 71–84 | 200 | 170–280 |
| `gemma3-1b` | 41–46 | 120–130 | 190 |
| `qwen2.5-1.5b` | 29–35 | 99 | 190–200 |
| `qwen3.5-0.8b` | 30–41 | 180 | 220 |
| `qwen3-1.7b` | 32–36 | 90 | 180 |
| `qwen3.5-2b` | 22–23 | 93 | 110 |
| `granite4.1-3b` | 15–17 | 32–53 | 100 |
| `qwen3-4b-instruct` | 11–13 | 41–45 | 78–94 |

The first word of an answer took up to 0.6 s on the small PC with models up to 1.7B, and up
to 1.7 s with the largest.

| A decision with three options | Small PC | M5 Pro, processor | M5 Pro, graphics |
|---|---|---|---|
| `tev1-0.8b` | 0.9–1.0 s | 0.26 s | 0.03 s |
| `qwen2.5-1.5b` | 1.4–1.6 s | 0.5 s | 0.04 s |
| `granite4.1-3b` | 3.7–4.2 s | 1.1 s | 0.08 s |

| A sentence of three to four seconds | Small PC | M5 Pro, processor |
|---|---|---|
| Say it, `phonon-31m-en` | 0.7–0.8 s | 0.3 s |
| Say it, `pocket-tts-100m-es` | 1.5–1.7 s | 0.8 s |
| Say it, `kokoro-82m` | 2.1–2.3 s | 2.0 s |
| Understand it, `parakeet-tdt-0.6b-v3` | 0.5–0.6 s | 0.4 s |

**The small PC** is a virtual machine with 2 cores (4 threads) of an AMD EPYC server processor and
16 GB, with Windows or Linux: the ones GitHub lends for tests. We have not
measured a home computer with Windows or Linux, nor any NVIDIA, AMD or Intel graphics card. All with 4 threads, CAV Runtime 0.10.0, and nothing else running: a game
that uses the processor will slow them down.

## Do small models decide well?

Not the smallest. `smollm-135m`, `qwen2.5-0.5b` and `qwen3-0.6b` chose to let everybody in, whatever
the player said. We asked each model the same three things: a stranger with a believable reason, one
with none, and one who threatens. Only `granite4.1-3b` got the three right. `tev1-0.8b` got two: it
turned away the one with a good reason, with a probability of 0.65. In another trial, with 18
questions, `tev1-0.8b` got 17 right, `qwen3-0.6b` 13 and `smollm-135m` 6. These are small trials: try your own questions, with the options in several orders,
and look at the probability before the game acts on an answer.

## Licences

A model has its publisher's licence, not this addon's. Read it (`CavRuntime.license()`) before you
ship a model or a game that downloads it. The names above are the catalog's; `list_catalog()` has
about three hundred more, and [you can convert your own](converted-models.md).
