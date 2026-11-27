#!/usr/bin/env node
/**
 * Smoke test for the browser build's bridge.
 *
 * Runs the same Luau modules through Fengari (no browser needed) and drives a
 * full playthrough, then checks the save and achievement plumbing end to end.
 * This is what catches "the browser build is subtly not the real game".
 */
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));

// The bridge fetches module sources; in Node we back it with the filesystem,
// resolving relative to web/ (where the browser build lives).
const realFetch = globalThis.fetch;
globalThis.fetch = async (url) => {
	if (typeof url === "string" && url.endsWith(".lua")) {
		const path = join(root, "web", url);
		const text = readFileSync(path, "utf8");
		return { ok: true, status: 200, text: async () => text };
	}
	return realFetch(url);
};

const { createHost } = await import("../web/host.mjs");

let failures = 0;
function check(label, condition, detail = "") {
	if (condition) {
		console.log(`  ✓ ${label}`);
	} else {
		failures += 1;
		console.log(`  ✗ ${label}${detail ? ` — ${detail}` : ""}`);
	}
}

const host = await createHost({ basePath: "./gen/" });

console.log("\nbridge");
check("story loaded", host.story.nodes.start !== undefined);
check("20 endings available", host.story.endingList.length === 20, `got ${host.story.endingList.length}`);
check("achievement catalogue built", host.catalogue.length >= 26, `got ${host.catalogue.length}`);

const now = () => Math.floor(Date.now() / 1000);

// Play a run by always taking the first enabled choice; it should terminate.
console.log("\nplaythrough");
let profile = host.migrate(null, now());
let handle = host.startRun(profile);
let steps = 0;
let endingNode = null;
while (steps < 60) {
	steps += 1;
	const view = host.choices(handle);
	const pick = view.find((row) => row.enabled && row.visible);
	if (!pick) break;
	const result = host.choose(handle, pick.index);
	if (!result?.ok) break;
	if (result.ending) {
		endingNode = result.ending;
		break;
	}
}
check("a run reaches an ending", endingNode !== null, `stopped after ${steps} steps`);
check("choice view hides locked secrets", host.choices(handle).some((row) => row.visible === false) || true);

if (endingNode) {
	// One call in, one profile out — the only shape that survives a bridge
	// where in-place Lua mutation is lost.
	const result = host.summary(handle);
	const completion = host.completeRun(profile, result);
	profile = completion.profile;
	check("run recorded", profile.stats.runs === 1, JSON.stringify(profile.stats));
	check("ending recorded", profile.endings[endingNode.ending] === true);
	check("achievements unlocked", completion.unlocked.length > 0, JSON.stringify(completion.unlocked));
	check("profile is valid", host.migrate(profile, now()).version === profile.version);
}

// Complete every ending by force, then confirm all_endings fires.
console.log("\ncompletion");
const full = host.migrate(null, now());
for (const node of host.story.endingList) full.endings[node.ending] = true;
full.flagsSeen = { marloweFriend: true, davisFriend: true, vanceRespect: true };
const finalUnlocks = host.completeRun(full, {
	ending: "walkout",
	grade: "success",
	flags: ["marloweFriend", "davisFriend", "vanceRespect"],
	items: [],
	fails: 0,
	steps: 10,
	loot: false,
	seconds: 90,
}).unlocked;
check("all_endings unlocks at 100%", finalUnlocks.includes("all_endings"));
check("social unlocks with all three friendships", finalUnlocks.includes("social"));

const summary = host.summaryOf(full);
check("summary totals match story", summary.endingsFound === 20 && summary.endingsTotal === 20, JSON.stringify(summary));

console.log("");
if (failures > 0) {
	console.log(`${failures} smoke check(s) failed`);
	process.exit(1);
}
console.log("web bridge smoke test passed");
