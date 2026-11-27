#!/usr/bin/env node
/**
 * Test runner.
 *
 * Uses a real Luau interpreter when one is available, because the game logic is
 * Luau and testing it with anything else would be lying. Resolution order:
 *
 *   1. `luau` on PATH                      (aftman / rokit / manual install)
 *   2. $LUAU_BIN                           (CI override)
 *   3. tools/luau/luau                     (vendored binary, see tools/README.md)
 *
 * If none is found the suite does NOT silently pass: it explains how to get an
 * interpreter and exits non-zero, because a skipped test suite is worse than a
 * failing one.
 */
import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));

function findLuau() {
	const candidates = [
		process.env.LUAU_BIN,
		join(root, "tools", "luau", "luau"),
		"luau",
	].filter(Boolean);

	for (const candidate of candidates) {
		if (candidate.includes("/") && !existsSync(candidate)) continue;
		const probe = spawnSync(candidate, ["--help"], { encoding: "utf8" });
		if (probe.error === undefined && probe.status === 0) return candidate;
	}
	return null;
}

const luau = findLuau();
if (luau === null) {
	console.error("No Luau interpreter found.");
	console.error("");
	console.error("Install one of:");
	console.error("  rokit add luau-lang/luau        # or: aftman add luau-lang/luau");
	console.error("  brew install luau               # or download from github.com/luau-lang/luau/releases");
	console.error("");
	console.error("Then re-run: npm test");
	process.exit(1);
}

const result = spawnSync(luau, [join(root, "run_tests.lua")], {
	cwd: root,
	stdio: "inherit",
	env: process.env,
});

if (result.error) {
	console.error(`Failed to run ${luau}: ${result.error.message}`);
	process.exit(1);
}
process.exit(result.status ?? 1);
