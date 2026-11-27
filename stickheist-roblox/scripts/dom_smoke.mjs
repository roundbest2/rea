#!/usr/bin/env node
/**
 * Headless smoke test for the browser presentation layer.
 *
 * There is no browser in this environment, so this stubs the handful of DOM
 * APIs `web/game.js` touches and drives a full run through it: boot, advance the
 * narration, pick choices, reach an ending, open the gallery, switch tabs. It
 * catches the class of bug the Lua tests cannot — a missing element id, a lost
 * function across the bridge, an event handler that throws.
 */
import { pathToFileURL, fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");

// --- tiny DOM -------------------------------------------------------------
class ClassList {
	constructor() { this.set = new Set(); }
	add(...names) { names.forEach((n) => this.set.add(n)); }
	remove(...names) { names.forEach((n) => this.set.delete(n)); }
	toggle(name, force) {
		const on = force === undefined ? !this.set.has(name) : force;
		if (on) this.set.add(name);
		else this.set.delete(name);
		return on;
	}
	contains(name) { return this.set.has(name); }
}

class Element {
	constructor(tag = "div", id = "") {
		this.tagName = tag.toUpperCase();
		this.id = id;
		this.children = [];
		this.dataset = {};
		this.style = {};
		this.classList = new ClassList();
		this.className = "";
		this.type = "";
		this.hidden = false;
		this.disabled = false;
		this.parent = null;
		this.text = "";
		this.html = "";
		this.listeners = new Map();
	}

	set textContent(value) { this.text = String(value ?? ""); }
	get textContent() { return this.text; }
	set innerHTML(value) {
		this.html = String(value ?? "");
		if (value === "") this.children = [];
	}
	get innerHTML() { return this.html; }

	appendChild(child) {
		child.parent = this;
		this.children.push(child);
		return child;
	}
	append(...nodes) { nodes.forEach((node) => this.appendChild(node)); }
	remove() {
		if (!this.parent) return;
		const at = this.parent.children.indexOf(this);
		if (at >= 0) this.parent.children.splice(at, 1);
	}
	addEventListener(name, handler) {
		if (!this.listeners.has(name)) this.listeners.set(name, []);
		this.listeners.get(name).push(handler);
	}
	dispatch(name, event = {}) {
		const shaped = { target: this, preventDefault() {}, stopPropagation() {}, ...event };
		for (const handler of this.listeners.get(name) ?? []) handler(shaped);
	}
	click() { this.dispatch("click"); }
	closest(selector) {
		let node = this;
		while (node) {
			if (selector === "button" && node.tagName === "BUTTON") return node;
			node = node.parent;
		}
		return null;
	}
	querySelectorAll(selector) {
		const matches = [];
		const walk = (node) => {
			for (const child of node.children) {
				if (selector === ".choice" && String(child.className).split(/\s+/).includes("choice")) matches.push(child);
				if (selector === "button" && child.tagName === "BUTTON") matches.push(child);
				walk(child);
			}
		};
		walk(this);
		return matches;
	}
	setAttribute() {}
}

const byId = new Map();
const elementFor = (id) => {
	if (!byId.has(id)) byId.set(id, new Element("div", id));
	return byId.get(id);
};

/** Choice buttons in the order game.js drew them, across the whole session. */
const choiceButtons = [];

// #choices needs a hook so buttons are recorded as they are appended.
const choiceHost = elementFor("choices");
const originalAppend = choiceHost.appendChild.bind(choiceHost);
choiceHost.appendChild = (child) => {
	const result = originalAppend(child);
	if (String(child.className).split(/\s+/).includes("choice")) choiceButtons.push(child);
	return result;
};

const document = {
	getElementById: elementFor,
	createElement: (tag) => new Element(tag),
	listeners: new Map(),
	addEventListener(name, handler) {
		if (!document.listeners.has(name)) document.listeners.set(name, []);
		document.listeners.get(name).push(handler);
	},
	dispatch(name, event = {}) {
		for (const handler of document.listeners.get(name) ?? []) {
			handler({ target: null, preventDefault() {}, ...event });
		}
	},
};

const storage = new Map();
const localStorage = {
	getItem: (key) => (storage.has(key) ? storage.get(key) : null),
	setItem: (key, value) => storage.set(key, String(value)),
	removeItem: (key) => storage.delete(key),
};

globalThis.document = document;
globalThis.localStorage = localStorage;
globalThis.window = globalThis;

// --- fake timers ----------------------------------------------------------
// game.js types narration with setInterval and dismisses toasts with
// setTimeout. Real timers would make this test slow and flaky, so they are
// replaced with a clock the test advances by hand.
const timers = new Map();
let timerSeq = 0;
const addTimer = (kind, fn, ms) => {
	timerSeq += 1;
	timers.set(timerSeq, { kind, fn, delay: Math.max(1, Number(ms) || 1) });
	return timerSeq;
};
globalThis.setInterval = (fn, ms) => addTimer("interval", fn, ms);
globalThis.setTimeout = (fn, ms) => addTimer("timeout", fn, ms);
globalThis.clearInterval = (id) => timers.delete(id);
globalThis.clearTimeout = (id) => timers.delete(id);

/** Runs every pending interval callback `rounds` times, like time passing. */
function drainTimers(rounds = 200) {
	for (let round = 0; round < rounds; round += 1) {
		for (const [id, timer] of [...timers]) {
			if (timer.kind === "timeout") {
				timers.delete(id);
				timer.fn();
			} else if (timers.has(id)) {
				timer.fn();
			}
		}
	}
}

// --- run ------------------------------------------------------------------
const results = [];
function check(label, ok, detail) {
	results.push({ label, ok });
	console.log(`  ${ok ? "✓" : "✗"} ${label}${ok || !detail ? "" : ` — ${detail}`}`);
}

// Default to the bundled artifact — that is what the server actually sends, so
// a bundling mistake (a bad external, a dropped import) is caught here too.
// Set ENTRY=web/game.js to exercise the unbundled sources.
const entry = process.env.ENTRY ?? "web/game.bundle.js";
const game = await import(pathToFileURL(join(root, entry)).href);
await game.boot();

drainTimers();
const narration = elementFor("narration");
check("boot renders a scene", narration.textContent.length > 0, JSON.stringify(narration.textContent.slice(0, 40)));
check("choices are rendered", choiceButtons.length > 0, `${choiceButtons.length} buttons`);
check("choice keys are numbers", choiceButtons.every((b) => /^\d+$/.test(b.children[0]?.textContent ?? "")), "first child should be the index");

// Play to an ending: click narration until the choice list stops changing, then
// click the first enabled choice. Repeat, exactly like a player would.
const ending = elementFor("ending");
let guard = 0;
let stale = 0;
while (ending.hidden && guard < 500) {
	guard += 1;
	const button = choiceButtons.find((candidate) => !candidate.disabled && !candidate.used);
	if (button) {
		button.used = true;
		drainTimers(80);
		button.click();
		stale = 0;
	} else {
		const before = choiceButtons.length;
		drainTimers(80);
		elementFor("scene").dispatch("click");
		if (choiceButtons.length === before) stale += 1;
		if (stale > 60) break;
	}
}

check("a run reaches an ending", ending.hidden === false, `after ${guard} steps`);
check("ending card is populated", elementFor("ending-name").textContent.length > 0, elementFor("ending-name").textContent);
check("save was persisted", storage.has("stickheist.save.v1"));

// Gallery
let galleryError = null;
try {
	elementFor("open-gallery").click();
	for (const tab of ["endings", "awards", "stats"]) elementFor(`tab-${tab}`).click();
} catch (error) {
	galleryError = error;
}
check("gallery opens", elementFor("gallery").hidden === false);
check("gallery rows render", galleryError === null && elementFor("gallery-body").children.length > 0, galleryError?.message);

document.dispatch("keydown", { key: "Escape" });
check("escape closes the gallery", elementFor("gallery").hidden === true);

// Reload: the persisted profile must round-trip into a fresh boot.
let reloadError = null;
try {
	storage.set("stickheist.save.v1", storage.get("stickheist.save.v1"));
	elementFor("continue-ending").click();
} catch (error) {
	reloadError = error;
}
check("can start another run after an ending", reloadError === null, reloadError?.message);

const failed = results.filter((row) => !row.ok);
if (failed.length > 0) {
	console.error(`\n${failed.length} DOM smoke check(s) failed`);
	process.exit(1);
}
console.log("\nbrowser DOM smoke test passed");
