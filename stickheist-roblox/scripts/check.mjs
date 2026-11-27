#!/usr/bin/env node
/**
 * Static checks.
 *
 * Two layers:
 *
 *   1. `luau-analyze` on every source file. For the pure modules this is a real
 *      type check. For the Roblox-facing files the analyzer does not know the
 *      Roblox API surface, so its "unknown global/type" diagnostics are
 *      expected and filtered — everything else is a genuine problem, including
 *      syntax errors and unused locals.
 *
 *   2. Project rules the analyzer cannot express:
 *        - `Instance.new("X")` must name a class this project knows about
 *        - `require(script.a.b)` must resolve to a real file
 *        - no `require(game...)` (breaks the Rojo path layout)
 *        - no leftover TODO/FIXME in shipped code
 */
import { spawnSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { dirname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));

function findBinary(name, envVar) {
	const candidates = [
		process.env[envVar],
		join(root, "tools", "luau", name),
		name,
	].filter(Boolean);
	for (const candidate of candidates) {
		if (candidate.includes("/") && !existsSync(candidate)) continue;
		const probe = spawnSync(candidate, ["--help"], { encoding: "utf8" });
		if (probe.error === undefined) return candidate;
	}
	return null;
}

const analyzer = findBinary("luau-analyze", "LUAU_ANALYZE");
if (analyzer === null) {
	console.error("luau-analyze not found. Install the Luau release bundle (see tools/README.md).");
	process.exit(1);
}

function walk(directory, out = []) {
	for (const entry of readdirSync(directory, { withFileTypes: true })) {
		const full = join(directory, entry.name);
		if (entry.isDirectory()) walk(full, out);
		else if (entry.name.endsWith(".lua")) out.push(full);
	}
	return out;
}

const files = walk(join(root, "src")).sort();
if (files.length === 0) {
	console.error("No .lua files found under src/");
	process.exit(1);
}

// Roblox API names that are undefined outside Studio, so their diagnostics are
// expected noise rather than findings.
const EXPECTED_NOISE = [
	"Unknown global 'game'",
	"Unknown global 'script'",
	"Unknown global 'workspace'",
	"Unknown global 'Instance'",
	"Unknown global 'UDim'",
	"Unknown global 'UDim2'",
	"Unknown global 'Enum'",
	"Unknown global 'TweenInfo'",
	"Unknown global 'Color3'",
	"Unknown global 'ColorSequence'",
	"Unknown global 'NumberSequence'",
	"Unknown global 'NumberSequenceKeypoint'",
	"Unknown global 'NumberRange'",
	"Unknown global 'Vector2'",
	"Unknown global 'CFrame'",
	"Unknown global 'task'",
	"Unknown global 'Random'",
	"Unknown global 'warn'",
	"Unknown global 'print'",
	"Unknown type 'Instance'",
	"Unknown type 'Frame'",
	"Unknown type 'TextLabel'",
	"Unknown type 'TextButton'",
	"Unknown type 'Model'",
	"Unknown type 'GuiObject'",
	"Unknown type 'GuiButton'",
	"Unknown type 'UDim'",
	"Unknown type 'UDim2'",
	"Unknown type 'UICorner'",
	"Unknown type 'UIStroke'",
	"Unknown type 'UIPadding'",
	"Unknown type 'Player'",
	"Unknown type 'Folder'",
	"Unknown type 'DataStore'",
	"Unknown type 'Enum'",
	"Unknown type 'RemoteEvent'",
	"Unknown type 'RemoteFunction'",
	"Unknown type 'Sound'",
	"Unknown type 'ScrollingFrame'",
	"Unknown type 'TextButton'",
	"Unknown type 'Model'",
	"Unknown type 'TweenInfo'",
	"Unknown type 'Random'",
	"Unknown type 'Color3'",
	"Unknown type 'ColorSequence'",
	"unknown type 'Font'",
	"unsupported path",
	"Unknown require",
];

const problems = [];
const diagnostics = [];
const analyzeRun = spawnSync(analyzer, files, { encoding: "utf8" });
const output = `${analyzeRun.stdout ?? ""}${analyzeRun.stderr ?? ""}`;
let analyzerReported = 0;
for (const line of output.split("\n")) {
	if (line.trim() === "") continue;
	analyzerReported += 1;
	if (!EXPECTED_NOISE.some((noise) => line.includes(noise))) {
		diagnostics.push(line);
	}
}

const KNOWN_CLASSES = new Set([
	"Frame", "TextLabel", "TextButton", "ImageLabel", "ImageButton",
	"ScrollingFrame", "UICorner", "UIStroke", "UIPadding", "UIListLayout",
	"UIGridLayout", "UIGradient", "UIScale", "UIAspectRatioConstraint",
	"UISizeConstraint", "ScreenGui", "Folder", "RemoteEvent", "RemoteFunction",
	"Sound", "Part", "Model", "Camera", "Attachment", "PointLight", "SpotLight",
	"BillboardGui", "SurfaceGui", "SurfaceAppearance", "Decal", "Texture",
]);

for (const file of files) {
	const relativePath = relative(root, file);
	const text = readFileSync(file, "utf8");
	const lines = text.split("\n");

	lines.forEach((line, index) => {
		const lineNumber = index + 1;

		const classMatch = line.match(/Instance\.new\("([\w_]+)"\)/);
		if (classMatch && !KNOWN_CLASSES.has(classMatch[1])) {
			problems.push(`${relativePath}:${lineNumber}  unknown Roblox class "${classMatch[1]}"`);
		}

		if (line.includes("require(game")) {
			problems.push(`${relativePath}:${lineNumber}  require(game...) breaks the Rojo layout`);
		}

		if (line.includes("TODO") || line.includes("FIXME")) {
			problems.push(`${relativePath}:${lineNumber}  unresolved TODO/FIXME`);
		}

		const requireChain = line.match(/require\(script\.([\w.]+)\)/);
		if (requireChain) {
			const parts = requireChain[1].split(".");
			const baseName = file.split("/").pop() ?? "";
			const isInit = baseName.startsWith("init.");
			// In Rojo, `script` is the module itself. An init script represents
			// the folder, so its children live alongside it.
			let target = dirname(file);
			if (!isInit) {
				if (parts[0] !== "Parent") {
					target = join(dirname(file), baseName.replace(/\.lua$/, ""));
					parts.shift();
				}
			}
			for (const part of parts) {
				if (part === "Parent") {
					target = dirname(target);
					// The first Parent leaves the module and lands in its folder.
					if (!isInit && parts.indexOf(part) === 0) target = dirname(file);
				} else {
					target = join(target, part);
				}
			}
			if (parts[0] === "Parent" && !isInit) target = join(dirname(file), ...parts.slice(1));
			if (parts.length === 1 && parts[0] === "Parent") target = dirname(file);
			// Only chains that stay inside the Rojo project are checkable; the
			// two that reach through StarterPlayerScripts into ReplicatedStorage
			// are resolved by WaitForChild at runtime and are validated by the
			// `ClientRoot` / `Shared` locals instead.
			const isRuntimeLookup = line.includes("ClientRoot") === false && /require\((ClientRoot|Shared)/.test(line);
			if (!isRuntimeLookup && !existsSync(`${target}.lua`) && !existsSync(join(target, "init.lua"))) {
				problems.push(`${relativePath}:${lineNumber}  require(script.${requireChain[1]}) does not resolve`);
			}
		}
	});
}

for (const diagnostic of diagnostics) {
	problems.push(diagnostic);
}

console.log(`static check: ${files.length} files, ${analyzerReported} analyzer diagnostics (${analyzerReported - diagnostics.length} Roblox-API noise filtered)`);

if (problems.length === 0) {
	console.log("0 problems");
	process.exit(0);
}

for (const problem of problems) {
	console.log(`  ${problem}`);
}
console.log(`${problems.length} problem(s)`);
process.exit(1);
