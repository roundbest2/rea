#!/usr/bin/env node
/**
 * Build.
 *
 * Preferred path: build a place file with Rojo (the project is a normal
 * default.project.json tree):
 *
 *     rojo build default.project.json --output build/StickHeist.rbxlx
 *
 * If Rojo is not installed, this script does not pretend to succeed: it runs a
 * full verification pass (static check + tests + audio render) and then prints
 * exactly what to install. A half-built place file helps nobody, and the
 * verified source tree is what you actually want in version control.
 */
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const outDir = join(root, "build");
const placeFile = join(outDir, "StickHeist.rbxlx");

function which(binary) {
	const probe = spawnSync(binary, ["--version"], { encoding: "utf8" });
	return probe.error === undefined;
}

function run(command, args, label) {
	console.log(`\n▸ ${label}`);
	const result = spawnSync(command, args, { cwd: root, stdio: "inherit", env: process.env });
	if ((result.status ?? 1) !== 0) {
		console.error(`\n✗ ${label} failed`);
		process.exit(result.status ?? 1);
	}
	return result;
}

mkdirSync(outDir, { recursive: true });

// Always verify before building: a place file built from broken source is a
// trap for whoever opens it next.
run(process.execPath, [join(root, "scripts", "check.mjs")], "static check");
run(process.execPath, [join(root, "scripts", "run_tests.mjs")], "unit tests");
run(process.execPath, [join(root, "scripts", "palette_check.mjs")], "palette key coverage");
run(process.execPath, [join(root, "scripts", "api_check.mjs")], "client API surface");

// The browser build is generated from the same Luau source, so it is verified
// here too: a converter or bridge regression must not reach the preview.
run(process.execPath, [join(root, "scripts", "luaify.mjs")], "convert modules for the browser");
run(process.execPath, [join(root, "scripts", "bundle_web.mjs")], "bundle browser client");
run(process.execPath, [join(root, "scripts", "smoke_web.mjs")], "browser bridge smoke test");
run(process.execPath, [join(root, "scripts", "dom_smoke.mjs")], "browser DOM smoke test");

// Parity is skipped (not failed) when no Luau binary is present: the point is to
// compare two engines, and there is nothing to compare against.
const parity = spawnSync(process.execPath, [join(root, "scripts", "verify_port.mjs")], {
	cwd: root,
	stdio: "inherit",
	env: process.env,
});
if (parity.status === 2) {
	console.log("\n▸ port parity\n  skipped: no Luau binary (set LUAU_BIN to enable)");
} else if ((parity.status ?? 1) !== 0) {
	console.error("\n✗ port parity failed");
	process.exit(parity.status ?? 1);
} else {
	console.log("\n▸ port parity\n  ok");
}

const rojo = which("rojo") ? "rojo" : existsSync(join(root, "tools", "rojo")) ? join(root, "tools", "rojo") : null;

if (rojo === null) {
	// No Rojo: write the place file ourselves from the same project manifest.
	// `npm run build:place` does exactly this on its own if you only want the file.
	console.log("\n▸ Rojo not found — building the place file directly");
	run(process.execPath, [join(root, "scripts", "build_place.mjs")], "write place file");
	run(process.execPath, [join(root, "scripts", "place_check.mjs")], "validate place file");
	console.log(`\n✓ built ${placeFile}`);
	console.log("  Open it in Roblox Studio and press Play. For live sync instead, install Rojo:");
	console.log("    rokit add rojo-rbx/rojo        # or: aftman add rojo-rbx/rojo");
	console.log("    rojo serve                     # then connect from the Studio plugin");
	process.exit(0);
}

run(rojo, ["build", join(root, "default.project.json"), "--output", placeFile], "rojo build");
console.log(`\n✓ built ${placeFile}`);
