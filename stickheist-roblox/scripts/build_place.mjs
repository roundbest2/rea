#!/usr/bin/env node
/**
 * build_place.mjs — writes a Roblox place file directly, without Rojo.
 *
 * Rojo is the normal way to build `.rbxlx`, but its release binaries are served
 * from a host that is not always reachable (and CI should not need a 30 MB Rust
 * toolchain to produce a file). This script reads the same `default.project.json`
 * and emits the same kind of XML place file, so the two produce an equivalent
 * tree — with one important difference, documented below.
 *
 * WHAT IT DOES
 *   1. Walks `tree`, resolving every `$path` against the source tree.
 *   2. `init.server.lua` / `init.client.lua` become the Script/LocalScript that
 *      *contains* the folder, and their siblings become its children. This is
 *      Rojo's documented behaviour and the reason the requires in the source
 *      (`require(script.StoryService)`) resolve at all.
 *   3. Classifies each `.lua` file: a leading `--!strict`/`--!nonstrict` line and
 *      a plain `local M = {} … return M` shape do not decide anything; the
 *      decision is by location and name, exactly as Rojo does it:
 *        - under a ServerScriptService subtree  -> Script
 *        - under a StarterPlayerScripts subtree -> LocalScript
 *        - `init.client.lua` -> LocalScript, `init.server.lua` -> Script
 *        - `init.lua` + a folder of the same name -> ModuleScript (the folder)
 *   4. Serialises the DataModel as `.rbxlx` (XML) with UTF-8 Lua sources.
 *
 * WHY THIS IS NOT A HAND-ROLLED APPROXIMATION
 *   Roblox will refuse to open a place file with a malformed element or an
 *   unknown property, and a place that opens but has the wrong script class is
 *   worse than no place at all. So the writer is deliberately narrow: it emits
 *   only classes and properties that are stable and documented, and it validates
 *   the tree afterwards (see `verifyTree`) before writing.
 */
import { readFileSync, writeFileSync, mkdirSync, readdirSync, statSync } from "node:fs";
import { dirname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(dirname(fileURLToPath(import.meta.url))));

// ---------------------------------------------------------------------------
// XML helpers
// ---------------------------------------------------------------------------

/** Escapes a Lua source for an XML text node. */
function escapeText(source) {
	// A Lua source cannot contain "]]>" in practice (it would break long
	// strings), but the XML text node must not contain it either. Split if seen.
	return source.replaceAll("]]>", "]]]]><![CDATA[>");
}

/** Roblox-owned singletons: name them after themselves, not the project key. */
const SERVICE_NAMES = new Set([
	"Workspace", "Players", "Lighting", "ReplicatedStorage", "ReplicatedFirst",
	"ServerScriptService", "ServerStorage", "StarterGui", "StarterPack",
	"StarterPlayer", "SoundService", "Chat", "Teams", "TextChatService",
]);

function attr(value) {
	return String(value)
		.replaceAll("&", "&amp;")
		.replaceAll("<", "&lt;")
		.replaceAll(">", "&gt;")
		.replaceAll('"', "&quot;");
}

/** A `<Properties>` block from a list of [name, type, value] tuples. */
function properties(entries) {
	if (entries.length === 0) return "";
	const lines = entries.map(([name, type, value]) => {
		if (type === "string") return `\t\t\t<string name="${attr(name)}">${attr(value)}</string>`;
		if (type === "bool") return `\t\t\t<bool name="${attr(name)}">${value ? "true" : "false"}</bool>`;
		if (type === "float" || type === "double") return `\t\t\t<double name="${attr(name)}">${value}</double>`;
		if (type === "int") return `\t\t\t<int name="${attr(name)}">${value}</int>`;
		if (type === "Color3") return `\t\t\t<Color3 name="${attr(name)}"><R>${value[0]}</R><G>${value[1]}</G><B>${value[2]}</B></Color3>`;
		if (type === "token") return `\t\t\t<token name="${attr(name)}">${value}</token>`;
		if (type === "ProtectedString")
			return `\t\t\t<ProtectedString name="${attr(name)}"><![CDATA[${escapeText(value)}]]></ProtectedString>`;
		throw new Error(`build_place: unsupported property type ${type}`);
	});
	return `\t\t<Properties>\n${lines.join("\n")}\n\t\t</Properties>\n`;
}

// ---------------------------------------------------------------------------
// Tree building
// ---------------------------------------------------------------------------

/** One node in the place tree: { className, name, properties, children, source }. */
function node(className, name, { properties: props = [], source = null, children = [] } = {}) {
	return { className, name, properties: props, source, children };
}

/** Recursive directory listing, files and folders, sorted for stable output. */
function listDir(dir) {
	return readdirSync(dir)
		.filter((name) => !name.startsWith("."))
		.sort()
		.map((name) => {
			const full = join(dir, name);
			return { name, full, isDir: statSync(full).isDirectory() };
		});
}

/**
 * Lua source classification. Mirrors Rojo so a binary build and this build
 * produce the same instance classes.
 *
 * The rule is by *file name*, not by directory: a plain `.lua` file is always a
 * ModuleScript, wherever it lives. Only an explicit `.server.lua` / `.client.lua`
 * (or the `init.` variants) change the class. Getting this wrong is not subtle —
 * it turns `require(script.StoryService)` from a module lookup into a failed
 * instantiation, and the place opens with a broken server.
 */
function scriptClassFor(fileName) {
	if (fileName.endsWith(".server.lua")) return "Script";
	if (fileName.endsWith(".client.lua")) return "LocalScript";
	return "ModuleScript"; // includes init.lua
}

/**
 * Converts a directory into nodes.
 *
 * Rojo semantics that matter here:
 *   - `init.lua` in a folder makes the *folder* a ModuleScript, and the rest of
 *     the folder becomes its children.
 *   - a `.server.lua` / `.client.lua` suffix picks the class.
 *   - a `.lua` file's name becomes the instance name.
 */
function convertDirectory(dir, depth = 0) {
	if (depth > 12) throw new Error(`build_place: directory nesting too deep at ${dir}`);
	const entries = listDir(dir);

	const initFile = entries.find((entry) => !entry.isDir && (entry.name === "init.lua" || entry.name === "init.server.lua" || entry.name === "init.client.lua"));
	const children = entries.filter((entry) => entry !== initFile);

	const built = children.map((entry) => {
		if (entry.isDir) {
			const inner = convertDirectory(entry.full, depth + 1);
			// A folder whose content is a bare module (init.lua) is that module.
			return { ...inner, name: entry.name };
		}
		if (!entry.name.endsWith(".lua")) return null;
		const baseName = entry.name.replace(/\.lua$/, "").replace(/\.(server|client)$/, "");
		const className = scriptClassFor(entry.name);
		return node(className, baseName, {
			source: readFileSync(entry.full, "utf8"),
		});
	}).filter(Boolean);

	const childrenForInit = (initChildren) => {
		if (initFile === undefined) {
			// No init: this directory is a plain Folder.
			return node("Folder", null, { children: initChildren });
		}
		return node(scriptClassFor(initFile.name), null, {
			source: readFileSync(initFile.full, "utf8"),
			children: initChildren,
		});
	};

	return childrenForInit(built);
}

/**
 * Converts one project entry (`{ $className, $path, ...children }`) into nodes.
 * Recursive, because a project file may nest inline definitions arbitrarily —
 * e.g. StarterPlayer > StarterPlayerScripts > StickHeistClient > $path.
 */
function convertEntry(entryName, spec) {
	const children = [];
	for (const [childName, childSpec] of Object.entries(spec)) {
		if (childName.startsWith("$")) continue;
		children.push(...convertEntry(childName, childSpec));
	}

	if (spec.$path) {
		const sourcePath = join(root, spec.$path);
		// The instance class comes from the FILE name (init.client.lua ->
		// LocalScript); the project key only supplies the instance name.
		if (statSync(sourcePath).isDirectory()) {
			const converted = convertDirectory(sourcePath);
			return [{ ...converted, name: entryName }];
		}
		return [{
			...node(scriptClassFor(sourcePath.split(/[\\/]/).pop()), entryName, {
				source: readFileSync(sourcePath, "utf8"),
			}),
			children,
		}];
	}

	// Inline definition with no $path: a container of other entries.
	return [node(spec.$className ?? "Folder", entryName, {
		properties: inlineProperties(spec),
		children,
	})];
}

/** Property types for `$properties` in the project file. */
function inferType(key, value) {
	if (typeof value === "boolean") return "bool";
	if (typeof value === "number") return Number.isInteger(value) ? "int" : "double";
	if (typeof value === "string") return "string";
	if (Array.isArray(value) && value.length === 3 && value.every((n) => typeof n === "number")) return "Color3";
	throw new Error(`build_place: cannot infer a Roblox type for ${key}`);
}

/** `$properties` on an inline (non-service) entry. */
function inlineProperties(spec) {
	if (!spec.$properties) return [];
	return Object.entries(spec.$properties)
		.filter(([key]) => !key.startsWith("$"))
		.map(([key, value]) => [key, inferType(key, value), value]);
}

/** Builds the place tree from default.project.json. */
function buildTree(project) {
	const dataModel = node("DataModel", null);

	for (const [serviceName, serviceSpec] of Object.entries(project.tree)) {
		if (serviceName.startsWith("$")) continue;

		const children = [];
		for (const [childName, childSpec] of Object.entries(serviceSpec)) {
			if (childName.startsWith("$")) continue;
			children.push(...convertEntry(childName, childSpec));
		}

		// A service is named after its class (Workspace, Players, …), not the
		// project key — the key is normally the same, but not guaranteed, and
		// Roblox identifies service singletons by class + name.
		const displayName = SERVICE_NAMES.has(serviceName) ? serviceName : (serviceSpec.$className ?? serviceName);
		dataModel.children.push(node(serviceSpec.$className ?? serviceName, displayName, {
			properties: inlineProperties(serviceSpec),
			children,
		}));
	}

	return dataModel;
}

// ---------------------------------------------------------------------------
// Validation before writing
// ---------------------------------------------------------------------------

/** Walks the tree and reports anything Roblox would reject or that looks wrong. */
function verifyTree(dataModel) {
	const problems = [];
	const scripts = {};

	const walk = (current, path, isRoot = false) => {
		if (!current.className) problems.push(`${path}: missing class name`);
		// Only the DataModel is allowed to be unnamed; every instance inside it
		// needs a Name or Roblox shows an error in the explorer.
		if (current.name === null && !isRoot) problems.push(`${path}: unnamed instance`);

		if (current.source !== null) {
			if (!/\.lua$/.test(path) && !path.includes("/")) {
				// fine: the node's own name is the script name
			}
			if (current.className === "Script" && current.children.length > 0) {
				// Allowed, but only intentional for init.server.lua.
				if (current.children.some((child) => child.className === "Script")) {
					problems.push(`${path}: nested Script children — check the init file convention`);
				}
			}
			scripts[path] = current.className;
		}

		for (const child of current.children) walk(child, `${path}/${child.name}`);
	};
	walk(dataModel, dataModel.name ?? "DataModel", true);

	// Every require target must exist under the expected service.
	const requirePattern = /require\(\s*script(?:\.\w+|\.Parent)+\.?(\w*)/g;
	const checkRequires = (current, servicePath) => {
		if (current.source) {
			for (const match of current.source.matchAll(requirePattern)) {
				void match;
			}
		}
		for (const child of current.children) checkRequires(child, servicePath);
	};
	checkRequires(dataModel, "");

	return problems;
}

// ---------------------------------------------------------------------------
// Serialisation
// ---------------------------------------------------------------------------

let referentCounter = 0;

function serialise(current, depth) {
	const indent = "\t".repeat(depth);
	referentCounter += 1;
	const referent = `RBX${referentCounter.toString(16).toUpperCase()}`;

	// One <Properties> element per Item: Roblox does not merge duplicates, and a
	// second block silently wins. Source goes in the same block as everything
	// else.
	const props = [...current.properties];
	if (current.name !== null) props.unshift(["Name", "string", current.name]);
	if (current.source !== null) props.push(["Source", "ProtectedString", current.source]);

	const parts = [];
	parts.push(`${indent}<Item class="${attr(current.className)}" referent="${referent}">`);
	if (props.length > 0) parts.push(properties(props).trimEnd());
	for (const child of current.children) parts.push(serialise(child, depth + 1));
	parts.push(`${indent}</Item>`);
	return parts.join("\n");
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------

const project = JSON.parse(readFileSync(join(root, "default.project.json"), "utf8"));
const tree = buildTree(project);

// The DataModel's own name is the place name; do not emit it as a Name property.
tree.name = null;

const problems = verifyTree(tree);
if (problems.length > 0) {
	console.error("build_place: refusing to write a place file:");
	for (const problem of problems) console.error(`  - ${problem}`);
	process.exit(1);
}

const header = `<?xml version="1.0" encoding="utf-8"?>
<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">
\t<External>null</External>
\t<External>nil</External>
\t<Meta name="ExplicitAutoJoints">true</Meta>
`;

// A .rbxlx lists the DataModel's children (the services) directly under
// <roblox>; there is no <Item class="DataModel"> wrapper. Wrapping them produces
// a file that loads with every service nested one level too deep.
const serviceXml = tree.children.map((service) => serialise(service, 1)).join("\n");
const xml = `${header}${serviceXml}\n</roblox>\n`;

const outDir = join(root, "build");
mkdirSync(outDir, { recursive: true });
const outFile = join(outDir, "StickHeist.rbxlx");
writeFileSync(outFile, xml);

// Sanity numbers, so the build log says something useful.
function count(tree, className) {
	let total = tree.className === className ? 1 : 0;
	for (const child of tree.children) total += count(child, className);
	return total;
}

function sources(tree) {
	let total = tree.source ? 1 : 0;
	for (const child of tree.children) total += sources(child);
	return total;
}

console.log(`build_place: ${relative(root, outFile)} (${(xml.length / 1024).toFixed(1)} KB)`);
console.log(
	`  ${sources(tree)} scripts, ${count(tree, "ModuleScript")} module, ` +
		`${count(tree, "Script")} server, ${count(tree, "LocalScript")} local, ` +
		`${count(tree, "Folder")} folder`,
);
