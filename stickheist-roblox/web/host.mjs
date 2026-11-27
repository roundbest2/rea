/**
 * host.mjs — how the browser build presents a run.
 *
 * The bridge hands JS plain data; the Engine needs its `run` object to be
 * mutable *inside Lua*, so it is held there and addressed by a host-side key.
 * That keeps every rule (requirement checks, fail beats, retries, summaries)
 * running in the real Luau code rather than being reimplemented in JS.
 */
import { createGame } from "./bridge.mjs";

export async function createHost({ basePath = "./gen/", sources = null } = {}) {
	const bridge = await createGame({ basePath, sources });

	const story = {
		start: bridge.read("Story", "start"),
		title: bridge.read("Story", "title"),
		subtitle: bridge.read("Story", "subtitle"),
		nodes: bridge.call("Story", "allNodes", []),
		endingList: bridge.call("Story", "endingList", []),
		initialItems: bridge.read("Story", "initialItems"),
	};

	// Achievements.build and the Engine both need a story object with methods;
	// the browser only has plain data, so install an adapter Lua-side and pass
	// its key across the bridge (closures do not survive serialisation).
	const storyKey = bridge.call("Engine", "installStory", [{
		start: story.start,
		initialItems: story.initialItems,
		nodes: story.nodes,
	}]);

	// Plain metadata rows: the real catalogue holds closures and cannot cross.
	const catalogue = bridge.call("Achievements", "preview", [{ nodes: story.nodes }]);

	// Live runs live in a Lua-side registry. The key is opaque to the UI.
	bridge.call("Engine", "installRegistry", []);

	/** Starts a run and returns its handle. */
	function startRun(profile) {
		const wantsCompletionist = story.endingList
			.filter((node) => node.ending !== "completionist")
			.every((node) => profile.endings?.[node.ending] === true);
		return bridge.call("Engine", "hostNewRunKey", [storyKey, { startedAt: Math.floor(Date.now() / 1000) }, wantsCompletionist]);
	}

	function choices(handle) {
		return bridge.call("Engine", "hostChoices", [handle]) ?? [];
	}

	function choose(handle, index) {
		return bridge.call("Engine", "hostChoose", [handle, index]);
	}

	function retry(handle) {
		return bridge.call("Engine", "hostRetry", [handle]);
	}

	function scene(handle) {
		return bridge.call("Engine", "hostScene", [handle]);
	}

	function summary(handle) {
		return bridge.call("Engine", "hostSummary", [handle, Math.floor(Date.now() / 1000)]);
	}

	// Synthesised effects, rendered once by the same Luau generators the WAV
	// export uses. Handing the raw sample arrays to the browser keeps a single
	// definition of what the game sounds like.
	let effects = null;
	function effectsTable() {
		if (effects === null) effects = bridge.call("Audio", "renderEffects", []);
		return effects;
	}

	return {
		story,
		catalogue,
		effects: effectsTable,
		effectNames: () => bridge.call("Audio", "listEffects", []),
		audioRate: () => bridge.read("Audio", "SAMPLE_RATE"),
		pretty: (handle) => bridge.call("Engine", "hostPretty", [handle]),
		storyKey,
		startRun,
		choices,
		choose,
		retry,
		scene,
		summary,
		migrate: (raw, now) => bridge.call("Save", "migrate", [raw, now]),
		recordRun: (profile, result, now) => bridge.call("Save", "recordRun", [profile, result, now]),
		recordAchievements: (profile, ids, now) =>
			bridge.call("Save", "recordAchievementsProfile", [profile, ids, now]),
		// The catalogue itself cannot cross the bridge (it holds check/progress
		// closures), so the id list is passed and the rules are rebuilt Lua-side
		// from the plain node data. The rules still live in one place.
		completeRun: (profile, result) =>
			bridge.call("Save", "completeRun", [profile, result, { nodes: story.nodes }, Math.floor(Date.now() / 1000)]),
		evaluate: (profile, run) =>
			bridge.call("Achievements", "evaluate", [{ nodes: story.nodes }, profile, run]),
		summaryOf: (profile) =>
			// The catalogue cannot cross the bridge; its length is enough here.
			bridge.call("Save", "summary", [profile, { nodes: story.nodes }, catalogue.length]),
		progressOf: (id, profile) =>
			bridge.call("Achievements", "progressOf", [{ nodes: story.nodes }, id, profile]),
	};
}
