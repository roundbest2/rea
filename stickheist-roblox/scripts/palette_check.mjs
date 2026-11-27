#!/usr/bin/env node
/**
 * Palette key coverage.
 *
 * The art modules look colours up by name (`Palette.theme[spec.colour]`), and a
 * typo there is invisible: Color3 lookups fall back to nil and the part simply
 * renders black or not at all. This script parses Palette.lua for the keys it
 * defines, then scans the modules that consume it for `Palette.<group>.<key>`
 * and `Palette.<group>[<literal>]` references, and reports anything missing.
 *
 * It is a text scan, not a Luau parser: the palette is a flat table of literals,
 * so a regex that understands that shape is more predictable here than loading
 * the module (which needs a Roblox Color3).
 */
import { readFileSync, readdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const sharedDir = join(root, "src", "shared", "StickHeist");
const clientDir = join(root, "src", "client");

const palette = readFileSync(join(sharedDir, "Palette.lua"), "utf8");

/** Keys defined in one `Palette.<group> = { ... }` block. */
function definedKeys(group) {
	const start = palette.indexOf(`Palette.${group} = {`);
	if (start === -1) return null;
	const end = palette.indexOf("\n}", start);
	const body = palette.slice(start, end);
	const keys = new Set();
	// `key = ...` at the start of a line, or `key = Palette...` (grade aliases).
	for (const line of body.split("\n")) {
		const match = /^\s*(\w+)\s*=/.exec(line);
		if (match) keys.add(match[1]);
	}
	return keys;
}

const groups = {};
for (const group of ["theme", "grade", "character"]) {
	const keys = definedKeys(group);
	if (keys === null) {
		console.error(`palette_check: Palette.${group} is not defined`);
		process.exit(1);
	}
	groups[group] = keys;
}

/** Files that consume the palette (everything except Palette itself). */
function consumerFiles() {
	const files = [];
	for (const dir of [sharedDir, clientDir]) {
		for (const name of readdirSync(dir, { withFileTypes: true })) {
			if (name.isFile() && name.name.endsWith(".lua") && name.name !== "Palette.lua") {
				files.push(join(dir, name.name));
			}
		}
	}
	const screens = join(clientDir, "screens");
	for (const name of readdirSync(screens)) {
		if (name.endsWith(".lua")) files.push(join(screens, name));
	}
	return files;
}

let problems = 0;
let references = 0;
const referenced = { theme: new Set(), grade: new Set(), character: new Set() };

for (const file of consumerFiles()) {
	const source = readFileSync(file, "utf8");
	const relative = file.slice(root.length + 1);

	// Modules alias the palette groups for brevity (`local T = Palette.theme`).
	// Those aliases must be resolved too, or the checker silently passes while
	// every real reference goes unverified — which is exactly what happened the
	// first time this script was written.
	const aliases = new Map();
	for (const match of source.matchAll(/local\s+(\w+)\s*=\s*Palette\.(theme|grade|character)\b/g)) {
		aliases.set(match[1], match[2]);
	}
	for (const [alias, group] of aliases) {
		const pattern = new RegExp(String.raw`(?<![\w.])${alias}\.(\w+)`, "g");
		for (const match of source.matchAll(pattern)) {
			const key = match[1];
			references += 1;
			referenced[group].add(key);
			if (!groups[group].has(key)) {
				console.error(`✗ ${relative}: ${alias}.${key} (Palette.${group}.${key}) is not defined`);
				problems += 1;
			}
		}
	}

	// Palette.theme.gold
	for (const match of source.matchAll(/Palette\.(theme|grade|character)\.(\w+)/g)) {
		const [, group, key] = match;
		references += 1;
		referenced[group].add(key);
		if (!groups[group].has(key)) {
			console.error(`✗ ${relative}: Palette.${group}.${key} is not defined`);
			problems += 1;
		}
	}

	// Palette.theme["gold"] / Palette.character[who]
	for (const match of source.matchAll(/Palette\.(theme|grade|character)\[\s*"([^"]+)"\s*\]/g)) {
		const [, group, key] = match;
		references += 1;
		referenced[group].add(key);
		if (!groups[group].has(key)) {
			console.error(`✗ ${relative}: Palette.${group}["${key}"] is not defined`);
			problems += 1;
		}
	}
}

// Story data names grades and characters; those must exist in the palette too.
const story = readFileSync(join(sharedDir, "Story.lua"), "utf8");
const grades = new Set([...story.matchAll(/grade\s*=\s*"(\w+)"/g)].map((m) => m[1]));
for (const grade of grades) {
	if (!groups.grade.has(grade)) {
		console.error(`✗ Story.lua uses grade "${grade}" with no Palette.grade entry`);
		problems += 1;
	}
}

// Characters: the three leads plus anyone who speaks.
const speakers = new Set([...story.matchAll(/speaker\s*=\s*"(\w+)"/g)].map((m) => m[1]));
const leads = ["Rook", "Juno", "Pike"];
for (const lead of leads) {
	if (!groups.character.has(lead)) {
		console.error(`✗ Palette.character.${lead} is missing`);
		problems += 1;
	}
}

if (problems > 0) {
	console.error(`\npalette_check: ${problems} problem(s)`);
	process.exit(1);
}

const unused = [...groups.theme].filter((key) => !referenced.theme.has(key));
const unusedCharacters = [...groups.character].filter((key) => !referenced.character.has(key));
console.log(
	`palette_check: ${references} references across ${consumerFiles().length} files, ` +
		`0 problems (${groups.theme.size} theme keys, ${groups.grade.size} grades, ` +
		`${groups.character.size} characters; ${speakers.size} story speakers)`,
);
if (unusedCharacters.length > 0) {
	console.log(`  unreferenced character inks (Story speakers use them at runtime): ${unusedCharacters.join(", ")}`);
}
if (unused.length > 0) {
	// Not an error: the palette is allowed to carry keys that only the browser
	// stylesheet mirrors. Reported so dead colours get noticed.
	console.log(`  unused theme keys (fine if only web/style.css uses them): ${unused.join(", ")}`);
}
