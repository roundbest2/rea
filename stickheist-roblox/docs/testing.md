# Testing

Six checks, each answering a different question. `npm run verify` runs all of
them in order and stops at the first failure.

| Command | Question it answers | Needs |
| --- | --- | --- |
| `npm run check` | Does every file type-check? | `luau-analyze` |
| `npm test` | Do the rules behave correctly? | `luau` |
| `npm run palette` | Does every colour reference resolve? | Node |
| `npm run smoke:web` | Does the browser build play, and does the page actually work? | Node |
| `npm run parity` | Do the Luau and browser builds behave *identically*? | `luau` |
| `npm run build` | Does it build, and if not, exactly what is missing? | Rojo (optional) |

Set the binaries once:

```bash
export LUAU_BIN=/path/to/luau
export LUAU_ANALYZE=/path/to/luau-analyze
```

Without them, the Luau steps report that they were skipped and explain what to
install. They never pass silently.

## 1. Static check

`scripts/check.mjs` runs `luau-analyze` over all 16 source files and filters
out diagnostics from Roblox's API surface, which is not fully inferable outside
Studio (604 of 604 baseline diagnostics are that noise). Anything left is a real
problem in this project's own code.

`--!strict` is used on the pure modules (`Story`, `Engine`, `Save`,
`Achievements`); Roblox-facing files are `--!nonstrict` on purpose. Tightening
those produces hundreds of unhelpful errors without catching real bugs.

## 2. Unit tests

`luau run_tests.lua` — 55 specs, no Roblox runtime required, because the pure
modules import nothing from Roblox.

| Spec | Covers |
| --- | --- |
| `tests/Story.spec.lua` | graph validity, reachability, ending ids, requirement syntax |
| `tests/Engine.spec.lua` | choice legality, requirement gating, fail/retry, checkpoint restore, summaries |
| `tests/Save.spec.lua` | migration from older versions, clamping, merges, damaged-save recovery |
| `tests/Achievements.spec.lua` | per-ending awards, challenge awards, meta awards, no double-unlock |

The Luau CLI has no `os.exit`, so failures are raised with `error("test suite failed", 0)`
to produce a non-zero exit code.

## 3. Palette coverage

`scripts/palette_check.mjs` parses `Palette.lua` for the keys it defines, then
scans every module that consumes it for `Palette.<group>.<key>`,
`Palette.<group>["<key>"]`, and aliased forms (`local T = Palette.theme`, then
`T.gold`). A typo in a colour name is otherwise invisible: `Color3` lookups fall
back to `nil` and the part renders wrong rather than erroring.

It also cross-checks that every `grade` used in the story has a palette entry and
that the three leads have character colours. 179 references, 0 problems.

Two categories are reported but not failed:

- theme keys nothing references yet (only the browser stylesheet uses them),
- character inks referenced only at runtime from story speaker names.

## 4. Browser smoke tests

`scripts/smoke_web.mjs` — loads the converted modules in Fengari, plays a run to
an ending, records it and checks:

- a run reaches an ending, and the choice view hides locked secrets,
- the run and the ending are recorded in the profile,
- awards unlock, and the profile stays valid after a round trip,
- `all_endings` unlocks at 100%, `social` unlocks with all three friendships,
- the summary totals match the story (20 endings, 35 awards).

`scripts/dom_smoke.mjs` — stubs the DOM and timers, imports
`web/game.bundle.js` (the artifact the server actually sends) and drives boot,
narration typing, choices, the ending card, gallery tabs, escape-to-close and a
second run. Use `ENTRY=web/game.js` to test the unbundled sources instead.

## 5. Port parity

The most valuable check, and the one that found the bridge bugs.

`scripts/parity.lua` plays twelve seeded playthroughs with a deterministic choice
rule (no randomness — `(turn + seed) % enabled`). It emits a canonical transcript
of story metadata, each run's node path, ending, grade, steps and fails, the
awards each run unlocks, running save totals, every ending id, save validity and
pretty-printed run state.

`scripts/verify_port.mjs` generates that transcript twice — once with the Luau
CLI against `src/shared/StickHeist/`, once through `web/bridge.mjs` against
`web/gen/` — and diffs them line by line. 60 lines, identical, or it fails and
prints the first five differences with both values.

This is what proves the Luau→Lua 5.3 conversion is behaviour-preserving rather
than merely "it loads".

## 6. Build

`scripts/build.mjs` verifies everything, then builds the place file with Rojo if
it is installed. If Rojo is missing it prints the two install commands and exits
0 — a verified source tree is a legitimate deliverable, a half-built place file is
not.

## Adding tests

- Rules: add a spec under `tests/` and register it in the loader list in
  `run_tests.lua` (the CLI needs static `require` paths).
- Bridge/port behaviour: extend `scripts/parity.lua` **and**
  `scripts/verify_port.mjs` with the same new rows, then confirm they still match.
- UI behaviour: extend `scripts/dom_smoke.mjs`. If you need a DOM API it does not
  stub, add it to the toy DOM at the top of that file rather than mocking at the
  call site.
