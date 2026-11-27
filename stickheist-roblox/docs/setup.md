# Setup

Two ways to run the game: in Roblox Studio (the real target), or in a browser
(fast iteration and code review). Both run the same rules from
`src/shared/StickHeist/`.

## Requirements

| Tool | Version | Needed for |
| --- | --- | --- |
| [Roblox Studio](https://create.roblox.com/studio) | current | playing/building the game |
| [Rojo](https://rojo.space) | 7.x | syncing `src/` into Studio, building `.rbxlx` |
| [Node.js](https://nodejs.org) | ≥ 20 | tests, conversion, browser build |
| [Luau CLI](https://github.com/luau-lang/luau/releases) | ≥ 0.6 | unit tests, parity check (optional but recommended) |

Rojo and Luau can both be installed with [Rokit](https://github.com/rojo-rbx/rokit)
or [Aftman](https://github.com/LPGhatguy/aftman):

```bash
rokit add rojo-rbx/rojo
rokit add luau-lang/luau
```

## Install

```bash
git clone <this repo> stick-heist
cd stick-heist
npm install
```

## Verify the checkout

```bash
npm run verify
```

That runs six independent checks and stops at the first failure:

1. **Static check** — `luau-analyze` over every file, with Roblox API noise
   filtered out so only the project's own type errors are reported.
2. **Unit tests** — 55 specs covering the story graph, achievement rules, save
   migration and the engine's choice legality.
3. **Palette coverage** — every `Palette.theme.*` / `Palette.grade.*` /
   `Palette.character.*` reference across the art and UI modules resolves to a key
   that exists. Aliases like `local T = Palette.theme` are resolved too.
4. **Browser bridge smoke test** — the converted modules load in Lua 5.3 and a
   playthrough unlocks awards, completes a save and reports correct totals.
5. **Headless DOM test** — `web/game.js` is driven through a full run, ending
   card, gallery and a second run against a stubbed DOM.
6. **Port parity** — twelve seeded playthroughs, replayed through both the Luau
   source and the converted modules, produce byte-identical transcripts.

If no Luau binary is found, steps 1–2 and 6 report that they were skipped rather
than passing silently.

## Play in Studio

1. Open Roblox Studio, create a new **Baseplate** place.
2. Start the Rojo server from the project root:

   ```bash
   rojo serve
   ```

3. In Studio: **Plugins → Rojo → Connect**. The plugin reads
   `default.project.json` and syncs:

   | Project path | Studio location |
   | --- | --- |
   | `src/shared/StickHeist` | `ReplicatedStorage.StickHeist` |
   | `src/server` | `ServerScriptService.StickHeistServer` |
   | `src/client` | `StarterPlayer.StarterPlayerScripts.StickHeistClient` |

4. Press **Play**. `Players.CharacterAutoLoads` is `false` — the game is UI-only,
   there is no avatar to spawn, and the server drives the ScreenGui directly.

Alternatively build a place file without Studio:

```bash
npm run build        # -> build/StickHeist.rbxlx
```

Open the `.rbxlx` in Studio and press Play.

### What to expect on first run

- Night lighting, no skybox. The client builds its own backdrop from
  `SetBuilder`.
- A title card, then the first scene. Click or press **space** to advance the
  narration; **1–6** or click to pick a choice; **tab** opens the gallery.
- A failed choice is not a game over: you are sent back to the checkpoint with a
  toast explaining what went wrong.

## Play in the browser

```bash
npm run web      # Luau -> Lua 5.3, then bundle
npm run serve    # http://localhost:4173
```

The server binds `0.0.0.0` and reads `PORT`/`HOST`, so it also works behind a
proxy or container port mapping. It serves only `web/` and only known file
extensions.

`web/index.html` also works when opened directly from disk: the generated modules
are inlined into the bundle, so there is no `fetch` to fail.

### Refreshing the browser build

`web/gen/*.lua` and `web/gen/sources.bundle.js` are **generated**. After editing
anything in `src/shared/StickHeist/`:

```bash
npm run web
```

If you added a new module, add it to the `SOURCES` list in `web/bridge.mjs` — the
loader is deliberately explicit rather than globbing, so a misnamed file fails
loudly.

## DataStore

The server persists one profile per player. It works out of the box in Studio
with **API Services** enabled for the place:

**Game Settings → Security → Enable Studio Access to API Services**.

With API services disabled the server logs a warning and keeps the profile in
memory for the session — useful for testing, never for production. Profiles are
versioned (`Save.VERSION`) and migrated on load, so an older save is never
discarded.

## Where to change things

| I want to… | Edit |
| --- | --- |
| add or reword a scene | `src/shared/StickHeist/Story.lua` |
| add a choice or a requirement | `src/shared/StickHeist/Story.lua` (nodes) — the Engine validates it |
| add an ending | `Story.lua`, then `Achievements.lua` picks up the ending award automatically |
| add an award | `src/shared/StickHeist/Achievements.lua` |
| change colours | `src/shared/StickHeist/Palette.lua` (the browser mirrors it in `web/style.css`) |
| change the layout | `src/client/screens/*.lua`, `src/shared/StickHeist/UIKit`-driven helpers |
| change what the backdrop looks like | `src/shared/StickHeist/SetBuilder.lua` |

After any story edit, run:

```bash
npm test             # story graph validity + rules
node scripts/luaify.mjs && node scripts/verify_port.mjs
```

`Story.validate()` (called by the server at boot and by the test suite) rejects
dangling choice targets, unreachable nodes, duplicate ending ids and missing
checkpoints, so most story mistakes are caught before they can soft-lock a
player.

## Troubleshooting

| Symptom | Cause |
| --- | --- |
| `Story graph is invalid; refusing to start` in the output | `Story.validate()` failed — the error above it names the node and the problem. |
| Studio syncs but nothing appears | The Rojo project name must be `StickHeist`; check the mapping table above. |
| `npm run check` says no analyzer | Set `LUAU_ANALYZE=/path/to/luau-analyze`. |
| Browser page is blank | Open the console. `boot()` reports its error into `#narration` as well, e.g. `Could not start: …`. |
| No sound in the browser | Expected until your first click — browsers block audio before a gesture. |
| No sound in Studio | `Audio.FALLBACK_IDS` is zeros until you upload the generated WAVs. See [`audio.md`](audio.md). |
