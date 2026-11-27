# Stick Heist

An original branching stick-figure heist game for **Roblox**, in the spirit of the
fail-and-retry comedy heist genre: you pick a ridiculous plan, you watch it fall
apart in a specific way, you immediately try something else, and you keep going
until you have found all twenty endings and all thirty-five awards.

Everything here is first-party: hand-written story, procedural stick-figure art,
synthesised audio, original characters and endings. No sprites, audio, text or
animations from any existing game are used or reproduced.

---

## What you get

| Part | Where | What it is |
| --- | --- | --- |
| Roblox game | `src/` + `default.project.json` | Luau modules, server-authoritative story state, client UI. Build a place file with Rojo. |
| Browser build | `web/` | The *same* story/engine/save rules running under Lua 5.3 in WebAssembly, wrapped in a thin HTML UI. For quick playtesting and for reviewers who do not want to open Studio. |
| Tests | `tests/`, `scripts/` | 55 Luau unit tests, a static analysis pass, palette coverage, a browser bridge test, a headless DOM test, and a Luau-vs-browser parity diff. |
| Audio | `build/audio/` | Six synthesised SFX as WAV, plus a manifest to fill in once uploaded. |

### Play it right now (browser build)

```bash
npm install
npm run web      # convert + bundle
npm run serve    # http://localhost:4173
```

### Build the Roblox place

```bash
npm install
npm run build    # verifies everything, then builds build/StickHeist.rbxlx if Rojo is installed
```

If Rojo is not installed, `npm run build` still runs the full verification pass
and then prints the two commands needed to install it. It deliberately does not
emit a half-built place file.

---

## The game

You are **Rook**. The score is a lockbox of uncut bonds in the Fable Street
Trust, twenty-two floors up. **Juno** drives and complains. **Pike** is a cat.
**Vance Alderman** owns the building, the bank, and — according to the paperwork
you are absolutely not supposed to have — the police.

- **92 story nodes, 20 endings** across four grades: `success`, `fail`, `secret`, `joke`.
- **35 awards**: one per ending, nine for doing something specific, and five meta
  awards for coverage (all fails, all secrets, all endings, and so on).
- A **fail is progress**, never a dead end: you are returned to the last
  checkpoint with your inventory intact, and the game remembers how many close
  calls you have had.
- **Unlock tracking** for endings and awards, plus a gallery split into
  Endings / Awards / Stats.
- Hidden endings and hidden awards are redacted until reached.

Full list: [`docs/endings-and-achievements.md`](docs/endings-and-achievements.md).

---

## Architecture

The single most important rule in this repository:

> **Game rules live in `src/shared/StickHeist/` exactly once.**

`Story`, `Engine`, `Save` and `Achievements` are pure Luau: no `Instance`, no
`game`, no `DataStore`. That is why the same files can be:

1. required by the Roblox server (authoritative),
2. required by the Luau CLI (`luau run_tests.lua`),
3. mechanically converted to Lua 5.3 (`scripts/luaify.mjs`) and run in the
   browser through Fengari.

```
src/shared/StickHeist/     pure rules — the source of truth
        │
        ├── (Roblox) src/server/StoryService.lua   validates, owns state, persists
        │            src/client/…                  presents state, sends intent
        │
        └── (browser) scripts/luaify.mjs   Luau → Lua 5.3
                      web/gen/*.lua        generated, do not edit
                      web/bridge.mjs       Fengari + JS↔Lua value bridge
                      web/host.mjs         turns rules into a run-oriented API
                      web/game.js          DOM presentation only
```

### Server authority

The client never decides anything. It renders a state payload and sends intent:

| Remote | Direction | Payload |
| --- | --- | --- |
| `RequestState` | client → server (invoke) | — returns the current state |
| `StartRun` | client → server | — |
| `Choose` | client → server | `index` |
| `Retry` | client → server | — |
| `SettingChanged` | client → server | `name`, `value` (validated server-side) |
| `StateChanged` | server → client | full state, including `run.choices` and `endingCard` |
| `Toast` | server → client | `kind`, `title`, `body` |

`Choose` is re-validated against `Engine.choices` on the server, so a modified
client cannot skip a requirement, invent an item, or jump to an ending.

### Why the browser build exists

It is a portability test with a UI attached. If a rule only works under Luau —
or only under Lua 5.3 — the parity check catches it. See
[`docs/browser-build.md`](docs/browser-build.md) for the bridge's constraints;
they are non-obvious and several of them are load-bearing.

---

## Documentation

- [`docs/setup.md`](docs/setup.md) — install, Rojo sync, Studio, DataStore, troubleshooting
- [`docs/testing.md`](docs/testing.md) — the six checks and what each one catches
- [`docs/audio.md`](docs/audio.md) — generate the WAVs, upload them, wire the ids
- [`docs/browser-build.md`](docs/browser-build.md) — the converter, the bridge, and why
- [`docs/endings-and-achievements.md`](docs/endings-and-achievements.md) — every ending and award (spoilers)

## Verification

```bash
npm run check      # static analysis (needs luau-analyze)
npm test           # 55 unit tests (needs luau)
npm run palette    # every Palette key referenced by the art/UI modules exists
npm run smoke:web  # convert, bundle, bridge test, headless DOM test
npm run parity     # Luau vs browser: identical transcripts
npm run verify     # all of the above
npm run build      # verify, then Rojo build if available
```

`npm run parity` is the interesting one. It replays twelve seeded playthroughs
through both engines and diffs a canonical transcript of node paths, endings,
grades, step and fail counts, awards unlocked, running totals, save validity and
pretty-printed run state. Sixty transcript lines, byte-identical, or it fails.

```bash
LUAU_BIN=/path/to/luau LUAU_ANALYZE=/path/to/luau-analyze npm run verify
```

Without a Luau binary the Luau-dependent steps are skipped with an explanation
rather than silently passing.

---

## Audio

All six effects are synthesised by `scripts/export_audio.lua` (deterministic — a
`bit32` xorshift, so re-running produces byte-identical files) and written as
mono 22 050 Hz 16-bit WAV:

```bash
LUAU_BIN=/path/to/luau npm run audio    # -> build/audio/*.wav + manifest.json
```

Roblox cannot play a WAV from disk: you upload each file as an audio asset, then
paste the resulting asset ids into `Audio.FALLBACK_IDS`. The manifest has a slot
for each id. See [`docs/audio.md`](docs/audio.md).

The browser build does not ship these files. It asks the same Luau generators for
their sample buffers and plays them through the Web Audio API, so the two builds
sound identical and there is no audio to host.

---

## Repository layout

```
default.project.json          Rojo mapping
src/shared/StickHeist/        pure rules + art/audio helpers (the game)
src/server/                   StoryService: state, validation, DataStore
src/client/                   ScreenGui, story screen, ending card, gallery
tests/                        55 Luau specs
scripts/                      convert, bundle, smoke tests, parity, audio, build
web/                          browser build (generated + presentation)
build/audio/                  generated WAVs (not committed as binaries)
docs/                         setup, testing, audio, browser notes, content list
```

### Editing rules

- Change a rule in `src/shared/StickHeist/`. Both builds follow.
- Never edit `web/gen/*` — it is generated by `npm run luaify`.
- If you add Luau syntax the converter has not seen, add it to `scripts/luaify.mjs`
  and re-run `npm run parity`. The converter currently handles type annotations,
  if-expressions and compound assignment; it is not a general Luau→Lua
  translator, and it should fail loudly rather than emit something subtly wrong.
- Keep `--!strict` on the pure modules. Roblox-facing files are `--!nonstrict`
  because Studio's API surface is not fully inferable.

---

## Licences and credits

MIT. The story, characters, art direction and audio in this repository are
original work created for this project.
