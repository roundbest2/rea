# The browser build

`web/` runs the real game in a browser. It is not a mockup: the same
`Story`, `Engine`, `Save`, `Achievements` and `Audio` modules from
`src/shared/StickHeist/` run there, compiled to Lua 5.3 bytecode at load time by
[Fengari](https://fengari.io) (Lua 5.3 in WebAssembly). Only the presentation is
duplicated — Roblox `Frame`s vs DOM.

That makes it two things at once: a way to playtest without Studio, and a
portability test that catches Luau-only assumptions.

```
src/shared/StickHeist/*.lua     ← edited by hand, the source of truth
        │  node scripts/luaify.mjs
        ▼
web/gen/*.lua                   ← generated; Luau syntax removed
web/gen/sources.bundle.js       ← generated; the same files as JS strings
        │  node scripts/bundle_web.mjs
        ▼
web/game.bundle.js              ← generated; everything, one ES module
        ▲
        │  web/bridge.mjs  (Fengari + value bridge)
        │  web/host.mjs    (run-oriented API over the modules)
        │  web/game.js     (DOM presentation, no rules)
        │  web/index.html  (structure)
        │  web/style.css   (all art: CSS-only backdrops and the stick figure)
```

## Why a converter exists

Fengari is plain Lua 5.3, not Luau. Four things in the source are Luau-only and
are rewritten mechanically by `scripts/luaify.mjs`:

| Luau | Becomes | Why |
| --- | --- | --- |
| `x: number`, `{ string }`, `any?` | removed | not Lua 5.3 syntax |
| `if a then b else c` (as an expression) | `(function() … end)()` | Lua 5.3 has no if-expressions |
| `x += 1`, `s ..= "a"` | `x = x + 1`, `s = s .. "a"` | Lua 5.3 has no compound assignment |
| `goto` as a field name | renamed in the source to `to` | `goto` is a reserved word in 5.3 |

The converter is deliberately narrow. It tokenises, walks the token stream, and
preserves strings and comments untouched. If it meets syntax it does not
understand it should fail loudly — silently emitting different behaviour is the
one outcome that would make this build worthless.

**Parity is enforced, not assumed.** `npm run parity` replays twelve seeded
playthroughs through both engines and diffs a canonical 60-line transcript:
node paths, endings, grades, step and fail counts, awards unlocked, running
totals, save validity and pretty-printed run state. Identical, or it exits 1.

## The bridge, and its three sharp edges

`web/bridge.mjs` converts values between JS and Lua. Lua values that are plain
data cross freely. Three things do not, and each one caused a real bug:

### 1. Functions do not survive the crossing

A table containing functions arrives in JS as a table of objects, and pushing it
back yields `attempt to call a nil value (field 'endingList')`. So anything with
behaviour stays Lua-side:

- `Engine.installRegistry` / `Engine.hostNewRun*` keep live runs in a Lua table,
  addressed by an opaque string handle.
- `Engine.installStory` keeps a story adapter Lua-side, addressed by key.
- The achievement catalogue is never sent. `Achievements.preview` returns plain
  metadata rows for the gallery; `Achievements.progressOf` runs the meter
  function Lua-side; `Save.summary` accepts a *count* instead of the catalogue.

The rule: **cross the boundary with data, call across it with keys.**

### 2. In-place Lua mutation is lost on the way back

Mutating a profile inside `Save.recordAchievements` and expecting the JS copy to
change does not work — JS received a copy. So persistence is a single round trip:

```js
const { profile, unlocked, added } = host.completeRun(profile, summary);
```

`Save.completeRun` does the run record, the evaluation and the unlocks in one call
and returns the new profile.

### 3. Arrays can have named keys too

A Lua table with both a list part and a map part round-trips as a JS array with
extra properties. A naive encoder writes only the list part, so
`profile.endings` (a map) silently empties. `pushJsValue` now writes both.

Two smaller notes:

- Each loaded module is injected as a **global** before the next chunk loads.
  A Lua-side `__modules` table does not work: every `luaL_loadbuffer` chunk gets
  its own environment.
- Lua 5.3 lacks a few Luau builtins (`math.clamp`, `table.clear`, `table.create`,
  `bit32`). A prelude defines exactly those, and only when missing, so it can
  never shadow real Luau.

## Bundling

`node scripts/bundle_web.mjs` (esbuild) produces `web/game.bundle.js`. Two
problems had to be solved and both are load-bearing:

1. **Fengari's Node-only code paths.** `os.exit`, `io.read` and `debug.debug` pull
   in `fs`, `tmp` and `readline-sync` when `typeof process !== "undefined"`.
   Defining `process` as `undefined` folds the browser branches, and the leftover
   Node builtins are marked external (they are unreachable).
2. **One unguarded `process.env` read.** `fengari/src/luaconf.js` reads
   `process.env.FENGARICONF` at module scope, *before* any guard. A small esbuild
   plugin rewrites exactly that line, and throws if upstream changes it — better a
   loud build failure than a `Cannot read properties of undefined` in a player's
   browser.

The generated module sources are also inlined (`web/gen/sources.bundle.js`), so
`index.html` works when opened straight from disk, where relative `fetch` is
blocked.

## Testing the browser build without a browser

There is no browser in CI here, so two scripts cover it:

- `scripts/smoke_web.mjs` — loads the converted modules, plays a run to an ending,
  records it, and checks that awards unlock, the profile stays valid, `all_endings`
  fires at 100%, `social` fires with all three friendships, and the summary totals
  match the story.
- `scripts/dom_smoke.mjs` — stubs the DOM and fake timers, imports
  `web/game.bundle.js` (the artifact the server actually sends) and drives a full
  run: boot, typewriter narration, choice clicks, ending card, gallery tabs,
  keyboard escape, and a second run. Catches missing element ids and thrown
  handlers. Run it against the unbundled sources with `ENTRY=web/game.js`.

## Serving

```bash
npm run serve   # PORT=4173 HOST=0.0.0.0 by default
```

`scripts/serve_web.mjs` is a minimal static server: it serves only `web/`, only
known extensions, and rejects any path that escapes the root. It is a preview
server, not a file server.

## Browser build limits (by design)

- **Save data is `localStorage`**, key `stickheist.save.v1`, keyed to the origin.
  In Roblox it is a `DataStore` per player; the schema is the same.
- **One player.** The server-authority model is unnecessary here — there is one
  client and it is running the authority.
- **No avatars, no 3D world.** The backdrop is CSS (gradients, pseudo-elements)
  and the stick figure is a small set of absolutely positioned divs with
  `data-pose` states. This keeps the repository free of image assets.
- **Fonts** are the system UI stack; nothing is downloaded.
