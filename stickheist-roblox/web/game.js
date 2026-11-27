/**
 * game.js — the browser build's presentation layer.
 *
 * Deliberately thin: it shows what the Luau modules decide and sends the
 * player's intent back into them. There is no game rule in this file. Change a
 * rule in src/shared/StickHeist/*.lua and both the Roblox build and this one
 * change together.
 */
import { createHost } from "./host.mjs";
// The converted modules, inlined at build time. Fetching them relative to the
// page fails when index.html is opened from disk, so the bundle carries a copy.
import { SOURCES } from "./gen/sources.bundle.js";

const STORAGE_KEY = "stickheist.save.v1";
const now = () => Math.floor(Date.now() / 1000);

const $ = (id) => document.getElementById(id);
const els = {
	scene: $("scene"),
	title: $("scene-title"),
	meta: $("scene-meta"),
	narration: $("narration"),
	speaker: $("speaker"),
	choices: $("choices"),
	backdrop: $("backdrop"),
	figure: $("figure"),
	hint: $("hint"),
	stats: $("stats"),
	gallery: $("gallery"),
	galleryBody: $("gallery-body"),
	ending: $("ending"),
	endingName: $("ending-name"),
	endingGrade: $("ending-grade"),
	endingText: $("ending-text"),
	endingNew: $("ending-new"),
	toasts: $("toasts"),
	retry: $("retry"),
};

let host;
let profile;
let handle;
let panelIndex = 0;
let typingComplete = true;
let typeTimer = null;

// ---------------------------------------------------------------------------
// Boot and persistence
// ---------------------------------------------------------------------------

async function boot() {
	host = await createHost({ sources: SOURCES });

	let raw = null;
	try {
		raw = JSON.parse(localStorage.getItem(STORAGE_KEY) ?? "null");
	} catch {
		raw = null;
	}
	profile = host.migrate(raw, now());

	$("open-gallery").addEventListener("click", () => {
		els.gallery.hidden = false;
		renderGallery("endings");
	});
	$("close-gallery").addEventListener("click", () => {
		els.gallery.hidden = true;
	});
	for (const tab of ["endings", "awards", "stats"]) {
		$(`tab-${tab}`).addEventListener("click", () => renderGallery(tab));
	}
	$("continue-ending").addEventListener("click", () => {
		els.ending.hidden = true;
		startRun();
	});
	els.retry.addEventListener("click", () => {
		host.retry(handle);
		els.retry.hidden = true;
		renderScene();
	});

	startRun();
}

function persist() {
	localStorage.setItem(STORAGE_KEY, JSON.stringify(profile));
}

// ---------------------------------------------------------------------------
// Audio
// ---------------------------------------------------------------------------
// The same Luau generators that produce the uploadable WAVs also hand their
// sample buffers to this file, so the browser version sounds like the Roblox
// version without shipping any audio files. Browsers refuse to start an
// AudioContext before a gesture, so it is created lazily on first use.
let audioContext = null;
let audioBuffers = null;

function ensureAudio() {
	if (audioContext) return audioContext;
	const Ctor = globalThis.AudioContext ?? globalThis.webkitAudioContext;
	if (!Ctor) return null;
	audioContext = new Ctor();
	return audioContext;
}

function bufferFor(name) {
	const context = ensureAudio();
	if (!context) return null;
	if (audioBuffers === null) audioBuffers = new Map();
	if (audioBuffers.has(name)) return audioBuffers.get(name);

	const table = host.effects();
	const samples = table?.[name];
	if (!Array.isArray(samples) || samples.length === 0) return null;

	const buffer = context.createBuffer(1, samples.length, host.audioRate());
	buffer.getChannelData(0).set(samples);
	audioBuffers.set(name, buffer);
	return buffer;
}

function sfx(name) {
	if (profile?.settings?.muted) return;
	try {
		const buffer = bufferFor(name);
		if (!buffer) return;
		const source = audioContext.createBufferSource();
		source.buffer = buffer;
		source.connect(audioContext.destination);
		source.start();
	} catch {
		// Audio is a nicety; never let it break a run.
	}
}

// ---------------------------------------------------------------------------
// Runs
// ---------------------------------------------------------------------------

function startRun() {
	handle = host.startRun(profile);
	els.ending.hidden = true;
	els.retry.hidden = true;
	renderScene();
}

function renderScene() {
	const nodeId = host.scene(handle);
	const node = host.story.nodes[nodeId];
	if (!node) return;
	if (node.kind === "ending") {
		finish(node);
		return;
	}

	panelIndex = 0;
	els.title.textContent = node.title ?? "";
	els.meta.textContent = `${(node.location ?? "").toUpperCase()} / ${(node.art ?? []).join(" + ")}`;
	els.speaker.textContent = node.speaker ?? "";
	els.speaker.hidden = !node.speaker;
	els.backdrop.dataset.location = node.location ?? "plaza";
	els.backdrop.dataset.art = (node.art ?? []).join(" ");
	els.figure.dataset.pose = poseFor(nodeId);
	renderChoices(node);
	typePanel(node);
}

function poseFor(id) {
	if (id.includes("vault")) return "crouch";
	if (id.includes("escape") || id.includes("stairs")) return "run";
	if (id.includes("lift") || id.includes("shaft")) return "reach";
	if (id.includes("tea") || id.includes("shrug")) return "shrug";
	return "idle";
}

function typePanel(node) {
	const panels = node.text ?? ["..."];
	const text = panels[panelIndex] ?? panels.at(-1) ?? "";
	els.narration.textContent = "";
	typingComplete = false;
	els.hint.textContent = panelIndex < panels.length - 1 ? "click to continue" : "choose";
	clearInterval(typeTimer);

	const charsPerTick = 2;
	const interval = Math.max(8, 26 * (profile.settings?.textSpeed ?? 1));
	let index = 0;
	typeTimer = setInterval(() => {
		index = Math.min(text.length, index + charsPerTick);
		els.narration.textContent = text.slice(0, index);
		if (index >= text.length) {
			clearInterval(typeTimer);
			typingComplete = true;
		}
	}, 1000 / interval);
}

function advance() {
	const node = host.story.nodes[host.scene(handle)];
	if (!node) return;
	const panels = node.text ?? [];

	if (!typingComplete) {
		clearInterval(typeTimer);
		typingComplete = true;
		els.narration.textContent = panels[panelIndex] ?? "";
		return;
	}
	if (panelIndex < panels.length - 1) {
		panelIndex += 1;
		typePanel(node);
	}
}

function renderChoices(node) {
	els.choices.innerHTML = "";
	const view = host.choices(handle);

	for (const row of view) {
		if (!row.visible) continue;
		const button = document.createElement("button");
		button.type = "button";
		button.className = "choice";
		button.disabled = !row.enabled;
		if (row.secret) button.classList.add("secret");

		const key = document.createElement("span");
		key.className = "key";
		// `row.index` is the authoritative choice number the Engine expects.
	key.textContent = String(row.index ?? "");

		const label = document.createElement("span");
		label.className = "label";
		label.textContent = row.label ?? "???";

		button.append(key, label);
		if (!row.enabled && row.note) {
			const note = document.createElement("span");
			note.className = "note";
			note.textContent = row.note;
			button.appendChild(note);
		}
		button.addEventListener("click", () => choose(row.index));
		els.choices.appendChild(button);
	}
}

function choose(index) {
	if (!typingComplete) {
		advance();
		return;
	}
	const result = host.choose(handle, index);
	if (!result?.ok) return;
	sfx("click");

	if (result.died) {
		sfx("fail");
		toast("fail", "That didn't work", result.failText ?? "");
		els.retry.hidden = false;
		return;
	}
	if (result.ending) {
		finish(result.ending);
		return;
	}
	renderScene();
}

function finish(node) {
	const result = host.summary(handle);
	const wasKnown = profile.endings?.[node.ending] === true;

	// One call in, one profile out: a profile mutated in place inside Lua would
	// be discarded on the way back across the bridge.
	const completion = host.completeRun(profile, result);
	profile = completion.profile;
	const unlocked = completion.unlocked;
	persist();

	els.ending.hidden = false;
	els.endingName.textContent = node.name;
	els.endingGrade.textContent = gradeLabel(node.grade);
	els.endingGrade.dataset.grade = node.grade;
	els.endingText.textContent = (node.text ?? []).join(" ");
	els.endingNew.hidden = wasKnown;

	sfx(node.grade === "fail" ? "fail" : "ending");
	if (!wasKnown) toast("ending", "New ending", node.name);
	for (const id of unlocked) {
		const entry = host.catalogue.find((award) => award.id === id);
		if (entry) {
			sfx("unlock");
			toast("achievement", entry.name, entry.desc);
		}
	}
	renderStats();
}

function gradeLabel(grade) {
	return { success: "A WAY OUT", fail: "CAUGHT", secret: "SECRET", joke: "SOMETHING ELSE" }[grade] ?? "ENDING";
}

// ---------------------------------------------------------------------------
// Gallery
// ---------------------------------------------------------------------------

function renderGallery(tab) {
	for (const id of ["endings", "awards", "stats"]) {
		$(`tab-${id}`).classList.toggle("active", id === tab);
	}
	els.galleryBody.innerHTML = "";

	if (tab === "endings") {
		for (const node of host.story.endingList) {
			const reached = profile.endings?.[node.ending] === true;
			const hidden = node.grade === "secret" && !reached;
			els.galleryBody.appendChild(
				galleryRow({
					title: hidden ? "???" : node.name,
					meta: node.grade.toUpperCase(),
					accent: node.grade,
					text: reached ? (node.text ?? []).join(" ") : hidden ? "Secret ending. Not yet reached." : "Not yet reached.",
					done: reached,
					doneLabel: "REACHED",
				})
			);
		}
		return;
	}

	if (tab === "awards") {
		for (const entry of host.catalogue) {
			const unlocked = profile.achievements?.[entry.id] !== undefined;
			const hidden = entry.hidden && !unlocked;
			const percent = !unlocked && entry.hasProgress ? host.progressOf(entry.id, profile) : null;
			els.galleryBody.appendChild(
				galleryRow({
					title: hidden ? "???" : entry.name,
					meta: entry.tier.toUpperCase(),
					accent: entry.tier,
					text: hidden ? "Hidden award." : unlocked ? entry.desc : entry.hint ?? entry.desc,
					done: unlocked,
					doneLabel: "EARNED",
					percent,
				})
			);
		}
		return;
	}

	const summary = host.summaryOf(profile);
	const rows = [
		["Runs finished", summary.runs],
		["Failures", summary.deaths],
		["Endings found", `${summary.endingsFound} / ${summary.endingsTotal}`],
		["Achievements", `${summary.achievementsUnlocked} / ${summary.achievementsTotal}`],
	];
	for (const [label, value] of rows) {
		els.galleryBody.appendChild(galleryRow({ title: label, meta: "", text: String(value), done: false }));
	}
}

function galleryRow({ title, meta, accent, text, done, doneLabel, percent }) {
	const element = document.createElement("div");
	element.className = `gallery-row${done ? " done" : ""}`;

	const main = document.createElement("div");
	main.className = "gallery-main";
	const titleEl = document.createElement("div");
	titleEl.className = "gallery-title";
	titleEl.textContent = title;
	const metaEl = document.createElement("div");
	metaEl.className = "gallery-meta";
	metaEl.textContent = meta ?? "";
	metaEl.dataset.accent = accent ?? "fail";
	main.append(titleEl, metaEl);

	const textEl = document.createElement("div");
	textEl.className = "gallery-text";
	textEl.textContent = text ?? "";

	element.append(main, textEl);

	if (percent !== null && percent !== undefined) {
		const meter = document.createElement("div");
		meter.className = "meter";
		const fill = document.createElement("span");
		fill.style.width = `${Math.round(percent * 100)}%`;
		meter.appendChild(fill);
		element.appendChild(meter);
	}
	if (done) {
		const badge = document.createElement("div");
		badge.className = "gallery-done";
		badge.textContent = doneLabel ?? "";
		element.appendChild(badge);
	}
	return element;
}

// ---------------------------------------------------------------------------
// Chrome
// ---------------------------------------------------------------------------

function renderStats() {
	const summary = host.summaryOf(profile);
	els.stats.textContent = `${summary.endingsFound}/${summary.endingsTotal} endings · ${summary.achievementsUnlocked}/${summary.achievementsTotal} awards`;
}

function toast(kind, title, body) {
	const element = document.createElement("div");
	element.className = `toast ${kind}`;
	const strong = document.createElement("strong");
	strong.textContent = title;
	const span = document.createElement("span");
	span.textContent = body;
	element.append(strong, span);
	els.toasts.appendChild(element);
	setTimeout(() => element.classList.add("out"), 3200);
	setTimeout(() => element.remove(), 3900);
}

els.scene.addEventListener("click", (event) => {
	if (event.target.closest("button")) return;
	if (!els.gallery.hidden || !els.ending.hidden) return;
	advance();
});

document.addEventListener("keydown", (event) => {
	if (!els.gallery.hidden) {
		if (event.key === "Escape") els.gallery.hidden = true;
		return;
	}
	if (!els.ending.hidden) {
		if (event.key === "Enter" || event.key === " ") {
			els.ending.hidden = true;
			startRun();
		}
		return;
	}
	if (event.key === " " || event.key === "Enter") {
		event.preventDefault();
		advance();
		return;
	}
	const digit = Number(event.key);
	if (Number.isInteger(digit) && digit >= 1 && digit <= 9) {
		const button = els.choices.querySelectorAll(".choice")[digit - 1];
		if (button && !button.disabled) button.click();
	}
});

boot().catch((error) => {
	console.error(error);
	els.narration.textContent = `Could not start: ${error.message}`;
	// Surface it for the DOM smoke test, which has no console to read.
	globalThis.__bootError = error;
});

export { boot };
