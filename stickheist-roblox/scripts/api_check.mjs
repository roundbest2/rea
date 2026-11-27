#!/usr/bin/env node
/**
 * api_check — every method the game calls on its own objects actually exists.
 *
 * This catches the failure mode that static analysis cannot: Luau happily lets
 * you call `figure:animateTo(...)` on a table whose metatable has no such
 * method, and the error only appears at runtime — in Studio, on the first
 * narration panel, after the place is already published.
 *
 * It is a text scan over the project's own modules, so it understands the two
 * conventions the codebase uses:
 *
 *   function Module.method(...)        -- module-style
 *   function Class:method(...)         -- metatable-style
 *
 * Call sites are found as `localName:method(...)` / `localName.method(...)`
 * where `localName` was bound from one of the project's own modules
 * (`local figure = StickFigure.new(...)`, `local UIKit = require(...)`).
 *
 * Roblox API calls are ignored: only receivers bound to project modules are
 * checked, so `gui:Destroy()` never trips it.
 */
import { readFileSync, readdirSync, statSync } from "node:fs";
import { basename, dirname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");

function luaFiles(dir, out = []) {
	for (const name of readdirSync(dir)) {
		if (name.startsWith(".")) continue;
		const full = join(dir, name);
		if (statSync(full).isDirectory()) luaFiles(full, out);
		else if (name.endsWith(".lua")) out.push(full);
	}
	return out;
}

const files = luaFiles(join(root, "src"));

/** Methods defined on each module: module name -> Set of method names. */
const defined = new Map();
/** Fields assigned but not functions (constants, sub-tables) — also callable targets. */
const assigned = new Map();

for (const file of files) {
	const moduleName = basename(file, ".lua").replace(/^init\.(server|client)$/, "init");
	const source = readFileSync(file, "utf8");
	const methods = new Set();
	const fields = new Set();

	for (const match of source.matchAll(/^function\s+(\w+)[.:](\w+)\s*\(/gm)) {
		const [, receiver, method] = match;
		// Only record receivers that look like this file's own module/class.
		methods.add(`${receiver}.${method}`);
		fields.add(method);
	}
	for (const match of source.matchAll(/^(\w+)\.(\w+)\s*=\s*(?!function)/gm)) {
		fields.add(match[2]);
	}

	if (methods.size > 0 || fields.size > 0) {
		defined.set(moduleName, { methods, fields, file });
		assigned.set(moduleName, fields);
	}
}

// ---------------------------------------------------------------------------
// Call sites
// ---------------------------------------------------------------------------

const problems = [];

/**
 * Module bindings inside one file.
 *
 * Receivers take several shapes in this codebase, so bindings are tracked as
 * full access paths rather than bare local names:
 *
 *   local UIKit = require(...)               -> "UIKit"
 *   local figure = StickFigure.new(...)      -> "figure"
 *   self.figure = StickFigure.new(...)       -> "self.figure"
 *
 * Missing the third form is exactly how the first version of this script failed
 * to notice that StoryScreen called `self.figure:animateTo(...)` on a table with
 * no such method.
 */
function analyse(file) {
	const source = readFileSync(file, "utf8");
	const relativePath = relative(root, file);

	/** access path -> module whose methods it exposes */
	const bindings = new Map();

	// local X = require(...)  —  the module is the last name in the argument.
	for (const match of source.matchAll(/local\s+(\w+)\s*=\s*require\s*\(([^)\n]*(?:\([^)\n]*\))?[^)\n]*)\)/g)) {
		const [, variable, argument] = match;
		const quoted = [...argument.matchAll(/"([A-Za-z]\w*)"/g)].map((m) => m[1]).at(-1);
		const dotted = [...argument.matchAll(/\.([A-Za-z]\w*)/g)].map((m) => m[1]).at(-1);
		const target = quoted ?? dotted;
		if (target && assigned.has(target)) bindings.set(variable, target);
	}

	// <path> = Module.new(...)  —  any lvalue, including self.x.
	for (const match of source.matchAll(/([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)\s*=\s*(\w+)[.:]new\s*\(/g)) {
		const [, path, moduleName] = match;
		if (assigned.has(moduleName)) bindings.set(path, moduleName);
	}

	// <path> = require(...) assigned to a field, e.g. self.ui = require(...)
	for (const match of source.matchAll(/([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)\s*=\s*require\s*\(([^)\n]*(?:\([^)\n]*\))?[^)\n]*)\)/g)) {
		const [, path, argument] = match;
		const quoted = [...argument.matchAll(/"([A-Za-z]\w*)"/g)].map((m) => m[1]).at(-1);
		const dotted = [...argument.matchAll(/\.([A-Za-z]\w*)/g)].map((m) => m[1]).at(-1);
		const target = quoted ?? dotted;
		if (target && assigned.has(target)) bindings.set(path, target);
	}

	const ROBLOX_METHODS = new Set([
		"Destroy", "Clone", "GetChildren", "FindFirstChild", "IsA", "WaitForChild",
		"FindFirstChildOfClass", "GetDescendants", "ClearAllChildren",
	]);

	for (const [path, moduleName] of bindings) {
		const known = assigned.get(moduleName);
		if (!known) continue;

		// Allow nested field access after the bound path (self.story.nodes etc. are
		// not method calls on the module, so only one hop is inspected).
		const escaped = path.replaceAll(".", "\\.");
		const callPattern = new RegExp(`\\b${escaped}([.:])(\\w+)\\s*\\(`, "g");
		for (const match of source.matchAll(callPattern)) {
			const method = match[2];
			if (ROBLOX_METHODS.has(method)) continue;
			// `X.new(...)` is the constructor and is defined implicitly.
			if (method === "new" && match[1] === ".") continue;
			if (!known.has(method)) {
				const line = source.slice(0, match.index).split("\n").length;
				problems.push(`${relativePath}:${line} calls ${path}${match[1]}${method}() but ${moduleName} does not define it`);
			}
		}
	}
}

for (const file of files) analyse(file);

// ---------------------------------------------------------------------------
if (problems.length > 0) {
	console.error(`api_check: ${problems.length} call(s) to methods that do not exist`);
	for (const problem of [...new Set(problems)]) console.error(`  ✗ ${problem}`);
	process.exit(1);
}

const total = [...assigned.values()].reduce((sum, set) => sum + set.size, 0);
console.log(`api_check: ${files.length} files, ${total} module/class fields, 0 unknown calls`);
