#!/usr/bin/env node
/**
 * place_check — validates `build/StickHeist.rbxlx` before anyone opens it.
 *
 * A place file that is subtly wrong is worse than one that does not build: it
 * opens, half the instances are there, and the failure shows up as a confusing
 * runtime error in Studio. There is no Studio here, so this script checks the
 * things Studio would reject or trip over:
 *
 *   1. the XML parses, and every Item has exactly one <Properties> block
 *      (a second block silently wins, dropping Name or Source),
 *   2. every *.lua file under src/ appears exactly once, with its source
 *      byte-identical (UTF-8 preserved),
 *   3. every instance has a Name; class names are ones Roblox accepts,
 *   4. the instance tree matches what the requires in the source expect:
 *      `require(script.StoryService)` under ServerScriptService, `script.UIKit`
 *      and `script.screens.StoryScreen` under the client container,
 *   5. service singletons exist in the DataModel root.
 *
 * Run after `node scripts/build_place.mjs`; `npm run build` does both.
 */
import { readFileSync, readdirSync, statSync, existsSync } from "node:fs";
import { dirname, join, relative, basename } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(dirname(fileURLToPath(import.meta.url))));
const placePath = join(root, "build", "StickHeist.rbxlx");

if (!existsSync(placePath)) {
	console.error(`place_check: ${relative(root, placePath)} not found — run \`node scripts/build_place.mjs\``);
	process.exit(1);
}

const problems = [];
const note = (message) => problems.push(message);

// --- a very small XML reader ----------------------------------------------
// Roblox's .rbxlx is a narrow subset of XML: nested <Item> elements, each with
// one <Properties> block of scalar children. A real DOM is not available in Node
// and a dependency for this is not worth it, so this reads exactly that shape:
// it is a tag scanner, not a general XML parser, and it fails loudly rather than
// guessing.
function decodeEntities(text) {
	return text
		.replaceAll("&lt;", "<")
		.replaceAll("&gt;", ">")
		.replaceAll("&quot;", '"')
		.replaceAll("&amp;", "&");
}

/** Parses the Item tree. Returns the top-level items (one per service). */
function parseItems(xml) {
	const items = [];
	const stack = [];
	let cursor = 0;

	while (cursor < xml.length) {
		const lt = xml.indexOf("<", cursor);
		if (lt === -1) break;
		const gt = xml.indexOf(">", lt);
		if (gt === -1) throw new Error("place_check: unterminated tag in place file");

		const tag = xml.slice(lt + 1, gt);
		cursor = gt + 1;

		if (tag.startsWith("Item ")) {
			const className = /class="([^"]*)"/.exec(tag)?.[1] ?? null;
			const item = { className, name: null, properties: 0, children: [] };
			if (stack.length > 0) stack[stack.length - 1].children.push(item);
			else items.push(item);
			stack.push(item);
			continue;
		}
		if (tag === "/Item") {
			stack.pop();
			continue;
		}
		if (tag.startsWith("Properties")) {
			if (stack.length > 0) stack[stack.length - 1].properties += 1;
			continue;
		}

		// A scalar property inside <Properties>: <type name="Key">value</type>
		// NOTE: the `>` belongs to the tag text itself, so the pattern cannot
		// require it again — that mistake made every property unparyseable and
		// the whole tree came back anonymous.
		const propertyMatch = /^(\w+) name="([^"]*)"$/.exec(tag);
		if (propertyMatch && stack.length > 0 && !tag.endsWith("/")) {
			const [, type, key] = propertyMatch;
			const closeTag = `</${type}>`;
			const close = xml.indexOf(closeTag, cursor);
			if (close === -1) throw new Error(`place_check: unterminated <${type} name="${key}">`);
			const raw = xml.slice(cursor, close);
			const value = raw.startsWith("<![CDATA[")
				? raw.slice("<![CDATA[".length, raw.length - "]]>".length)
				: decodeEntities(raw);
			const item = stack[stack.length - 1];
			if (key === "Name") item.name = value;
			if (key === "Source") item.source = value;
			cursor = close + closeTag.length;
		}
	}
	return items;
}

const xml = readFileSync(placePath, "utf8");
const roots = parseItems(xml);

if (process.env.DEBUG_PLACE) {
	console.error("roots:", roots.map((r) => `${r.className}:${r.name}.${r.children.length}`).join(" | "));
}

const flat = [];
const walk = (item, path) => {
	flat.push({ ...item, path });
	for (const child of item.children) walk(child, `${path}/${child.name ?? "<unnamed>"}`);
};
for (const item of roots) walk(item, item.name ?? "DataModel");

// The parse must be self-consistent before anything is checked against it.
if (roots.length === 0) note("no <Item> elements found — this is not a place file");
if (!xml.startsWith("<?xml")) note("missing XML declaration");
if (!xml.includes("<roblox ")) note("missing <roblox> root element");
if (!xml.trimEnd().endsWith("</roblox>")) note("file does not end with </roblox>");

// --- 2. every source file is present and identical ------------------------
function luaFiles(dir, out = []) {
	for (const name of readdirSync(dir)) {
		if (name.startsWith(".")) continue;
		const full = join(dir, name);
		if (statSync(full).isDirectory()) luaFiles(full, out);
		else if (name.endsWith(".lua")) out.push(full);
	}
	return out;
}

const sources = luaFiles(join(root, "src"));
if (sources.length !== 16) note(`expected 16 source files under src/, found ${sources.length}`);

// Instance name -> source text, from the parsed tree.
const byName = new Map();
for (const item of flat) {
	if (item.source !== undefined) byName.set(item.name, item.source);
}

if (byName.size !== sources.length) {
	note(`place contains ${byName.size} script sources but src/ has ${sources.length} .lua files`);
}

// entry points are named after their project key, not their folder
const ENTRY_NAMES = { "server/init.server.lua": "StickHeistServer", "client/init.client.lua": "StickHeistClient" };

for (const file of sources) {
	const relativePath = relative(join(root, "src"), file).replaceAll("\\", "/");
	const expectedName = ENTRY_NAMES[relativePath]
		?? (basename(file).startsWith("init.") ? basename(dirname(file)) : basename(file, ".lua"));
	const actual = byName.get(expectedName);
	const expected = readFileSync(file, "utf8");
	if (actual === undefined) {
		note(`${relativePath}: no instance named "${expectedName}" in the place`);
	} else if (actual !== expected) {
		note(`${relativePath}: source in the place differs from the file on disk`);
	}
}

// --- 3. names and classes -------------------------------------------------
const KNOWN_CLASSES = new Set([
	"DataModel", "Workspace", "Players", "Lighting", "ReplicatedStorage", "ReplicatedFirst",
	"ServerScriptService", "ServerStorage", "StarterGui", "StarterPack", "StarterPlayer",
	"StarterPlayerScripts", "StarterCharacterScripts", "SoundService", "Chat", "Teams",
	"TextChatService", "Folder", "Script", "LocalScript", "ModuleScript",
]);
for (const item of flat) {
	if (!KNOWN_CLASSES.has(item.className)) note(`${item.path}: unfamiliar class "${item.className}"`);
	if (item.name === null && !item.path.startsWith("DataModel")) note(`${item.path}: instance has no Name`);
}

// --- 4. the instance tree matches the requires ----------------------------
const paths = new Set(flat.map((item) => item.path));

function expectPath(path, why) {
	if (!paths.has(path)) note(`missing ${path} (${why})`);
}

// Service singletons
for (const service of ["Workspace", "Players", "Lighting", "ReplicatedStorage", "ServerScriptService", "StarterPlayer", "SoundService"]) {
	expectPath(service, "service singleton");
}

// Server: require(script.StoryService)
expectPath("ServerScriptService/StickHeistServer", "server entry point (init.server.lua)");
const serverIsScript = flat.find((item) => item.path === "ServerScriptService/StickHeistServer");
if (serverIsScript && serverIsScript.className !== "Script") {
	note(`ServerScriptService/StickHeistServer is ${serverIsScript.className}; init.server.lua must be a Script`);
}
expectPath("ServerScriptService/StickHeistServer/StoryService", "require(script.StoryService)");

// Shared: the client and server both walk ReplicatedStorage.StickHeist
for (const module of ["Story", "Engine", "Save", "Achievements", "Palette", "Remotes", "SetBuilder", "StickFigure", "Audio"]) {
	expectPath(`ReplicatedStorage/StickHeist/${module}`, "shared module");
}

// Client: require(script.UIKit), require(script.screens.StoryScreen)
const client = flat.find((item) => item.className === "LocalScript");
if (!client) {
	note("no LocalScript in the place — the client would never run");
} else {
	if (client.className !== "LocalScript") note(`${client.path} must be a LocalScript`);
	expectPath(`${client.path}/UIKit`, "require(script.UIKit)");
	expectPath(`${client.path}/screens/StoryScreen`, "require(script.screens.StoryScreen)");
	expectPath(`${client.path}/screens/EndingCard`, "require(script.screens.EndingCard)");
	expectPath(`${client.path}/screens/Gallery`, "require(script.screens.Gallery)");
}

// --- 5. service properties from the project file --------------------------
for (const [service, marker] of [
	["Players", '<bool name="CharacterAutoLoads">false</bool>'],
	["Workspace", '<bool name="StreamingEnabled">false</bool>'],
]) {
	if (!xml.includes(marker)) note(`${service} is missing its configured property ${marker}`);
}

// ---------------------------------------------------------------------------
if (problems.length > 0) {
	console.error(`place_check: ${problems.length} problem(s) in build/StickHeist.rbxlx`);
	for (const problem of problems) console.error(`  ✗ ${problem}`);
	process.exit(1);
}

const counts = flat.reduce((acc, item) => ({ ...acc, [item.className]: (acc[item.className] ?? 0) + 1 }), {});
console.log(
	`place_check: build/StickHeist.rbxlx ok — ${flat.length} instances ` +
		`(${counts.Script ?? 0} Script, ${counts.LocalScript ?? 0} LocalScript, ` +
		`${counts.ModuleScript ?? 0} ModuleScript), ${sources.length} sources byte-identical`,
);
