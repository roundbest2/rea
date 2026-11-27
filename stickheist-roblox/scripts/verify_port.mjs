#!/usr/bin/env node
/**
 * verify_port — proves the browser build behaves like the Luau original.
 *
 * The browser runs converted Lua 5.3 in Fengari; the Roblox build runs the real
 * Luau source. A converter that quietly changes a rule would be invisible
 * until someone played the game, so this replays an identical, deterministic
 * sequence of decisions through both and diffs a canonical transcript:
 *
 *     transcript rows: story metadata, 12 seeded playthroughs (path + ending +
 *     grade + steps + fails), the awards each run unlocks, running totals, every
 *     ending id, save validity, and the pretty-printed run state.
 *
 * Original side: `luau scripts/parity.lua` (needs LUAU_BIN).
 * Port side:     the same decisions replayed through web/bridge.mjs.
 *
 * Exit code is 1 on any difference, and the first differing line is printed
 * with both values, so a converter bug points at itself.
 */
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { createGame } from "../web/bridge.mjs";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");

function luauBinary() {
	const candidates = [process.env.LUAU_BIN, "/tmp/luau-0.748/luau", join(root, "tools", "luau"), "luau"].filter(Boolean);
	for (const candidate of candidates) {
		const probe = spawnSync(candidate, ["--version"], { encoding: "utf8" });
		if (probe.error === undefined) return candidate;
	}
	return null;
}

/** Transcript from the real Luau source. */
function originalTranscript(binary) {
	const result = spawnSync(binary, [join(root, "scripts", "parity.lua")], { cwd: root, encoding: "utf8" });
	if (result.status !== 0) {
		throw new Error(`luau scripts/parity.lua failed:\n${result.stderr || result.stdout}`);
	}
	return result.stdout.trimEnd().split("\n");
}

/** The converted modules, read off disk (no HTTP needed). */
function convertedSources() {
	const dir = join(root, "web", "gen");
	const sources = {};
	for (const name of readdirSync(dir)) {
		if (name.endsWith(".lua")) sources[name] = readFileSync(join(dir, name), "utf8");
	}
	return sources;
}

function pick(rows, turn, seed) {
	const enabled = rows.filter((row) => row.enabled && row.visible !== false);
	if (enabled.length === 0) return null;
	return enabled[((turn + seed) % enabled.length) + 1 - 1] ?? null;
}

function sortedIds(list) {
	return [...list].sort();
}

/** Transcript from the converted modules, replayed through the bridge. */
async function portTranscript() {
	const sources = convertedSources();
	if (Object.keys(sources).length === 0) {
		throw new Error("web/gen is empty — run `node scripts/luaify.mjs` first");
	}
	const bridge = await createGame({ sources });
	const nodes = bridge.call("Story", "allNodes", []);
	let nodeCount = 0;
	for (const _ of Object.keys(nodes)) nodeCount += 1;

	const lines = [];
	const emit = (...parts) => lines.push(parts.map(String).join("\t"));

	emit("story", bridge.read("Story", "start"), bridge.call("Story", "endingList", []).length, nodeCount);
	emit("profile", bridge.read("Save", "VERSION"));

	// The Engine needs a story object with methods; install one Lua-side and pass
	// the key. Closures cannot cross the bridge, which is the whole reason the
	// registry exists. `installStory` also works in the plain-Lua CLI.
	const storyKey = bridge.call("Engine", "installStory", [{
		start: bridge.read("Story", "start"),
		initialItems: bridge.read("Story", "initialItems"),
		nodes,
	}]);
	bridge.call("Engine", "installRegistry", []);

	const awardCount = bridge.call("Achievements", "preview", [{ nodes }]).length;
	let profile = bridge.call("Save", "migrate", [null, 1]);

	for (let seed = 0; seed < 12; seed += 1) {
		const handle = bridge.call("Engine", "hostNewRunKey", [storyKey, { startedAt: 1000 + seed }, false]);
		const path = [bridge.call("Engine", "hostScene", [handle])];
		for (let turn = 1; turn <= 120; turn += 1) {
			const rows = bridge.call("Engine", "hostChoices", [handle]) ?? [];
			const choice = pick(rows, turn, seed);
			if (choice == null) break;
			const result = bridge.call("Engine", "hostChoose", [handle, choice.index]);
			if (result == null) break;
			path.push(bridge.call("Engine", "hostScene", [handle]));
			if (result.ending) break;
			if (result.died) {
				bridge.call("Engine", "hostRetry", [handle]);
				path.push(bridge.call("Engine", "hostScene", [handle]));
			}
		}
		const summary = bridge.call("Engine", "hostSummary", [handle, 2000 + seed]);
		emit("run", seed, path.join(">"), summary.ending, summary.grade, summary.steps, summary.fails);

		// No module argument: the bridge's `require` shim resolves "Achievements"
		// to the loaded global, so the rules still run Lua-side.
		const completion = bridge.call("Save", "completeRun", [profile, summary, { nodes }, 3000 + seed]);
		profile = completion.profile;
		emit("awards", seed, sortedIds(completion.unlocked).join(","));

		// The catalogue cannot cross the bridge, so its length is passed instead.
		const totals = bridge.call("Save", "summary", [profile, { nodes }, awardCount]);
		emit(
			"totals",
			totals.endingsFound,
			totals.endingsTotal,
			totals.achievementsUnlocked,
			totals.achievementsTotal,
			totals.runs,
		);
	}

	for (const node of bridge.call("Story", "endingList", [])) {
		emit("ending", node.ending, node.grade);
	}

	emit("valid", String(bridge.call("Save", "isValid", [profile])));

	const flat = [];
	const pretty = bridge.call("Engine", "hostPretty", [
		bridge.call("Engine", "hostNewRunKey", [storyKey, { startedAt: 1 }, false]),
	]);
	for (const [key, value] of Object.entries(pretty)) {
		// Tables are compared as sorted `k=v` lists. An empty table arrives here
		// as either `[]` or `{}` depending on its Lua list part, which is a
		// representation detail, not a difference in game state — both render
		// as `{}`.
		let shaped = value;
		if (value !== null && typeof value === "object") {
			const entries = Array.isArray(value)
				? value.map((item, index) => [`${index + 1}`, item])
				: Object.entries(value);
			shaped = `{${entries.map(([k, v]) => `${k}=${v}`).sort().join(" ")}}`;
		}
		flat.push(`${key}=${shaped}`);
	}
	flat.sort();
	emit("pretty", flat.join(" "));

	return lines;
}

// ---------------------------------------------------------------------------
const binary = luauBinary();
if (binary === null && !existsSync(join(root, "tools", "luau"))) {
	console.error("verify_port: no Luau interpreter found. Set LUAU_BIN=/path/to/luau.");
	console.error("  The browser side can still be checked: node scripts/smoke_web.mjs");
	process.exit(2);
}

const original = originalTranscript(binary);
const ported = await portTranscript();

let differences = 0;
const rows = Math.max(original.length, ported.length);
for (let index = 0; index < rows; index += 1) {
	if (original[index] !== ported[index]) {
		differences += 1;
		if (differences <= 5) {
			console.error(`✗ line ${index + 1} differs`);
			console.error(`    luau:  ${original[index] ?? "(missing)"}`);
			console.error(`    port:  ${ported[index] ?? "(missing)"}`);
		}
	}
}

if (differences > 0) {
	console.error(`\n${differences} of ${rows} transcript lines differ — the port is not faithful.`);
	process.exit(1);
}

console.log(`verify_port: ${rows} transcript lines identical (${binary} vs Fengari/Lua 5.3)`);
console.log("  checked: 12 seeded playthroughs, endings, grades, steps, fails, awards, totals");
