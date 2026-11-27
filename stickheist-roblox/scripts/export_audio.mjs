#!/usr/bin/env node
/**
 * Audio export driver.
 *
 * Runs scripts/export_audio.lua, decodes the hex record stream it prints, and
 * writes real .wav files. The audio is synthesised from the waveforms in
 * src/shared/StickHeist/Audio.lua — nothing is sampled from another game, so
 * the output is safe to upload as your own Roblox audio asset.
 *
 * Output:
 *   build/audio/<name>.wav
 *   build/audio/manifest.json   (name -> seconds/bytes, plus a SoundId worksheet)
 */
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const outDir = join(root, "build", "audio");

const candidates = [process.env.LUAU_BIN, join(root, "tools", "luau", "luau"), "luau"].filter(Boolean);
let luau = null;
for (const candidate of candidates) {
	if (candidate.includes("/") && !existsSync(candidate)) continue;
	const probe = spawnSync(candidate, ["--help"], { encoding: "utf8" });
	if (probe.error === undefined) {
		luau = candidate;
		break;
	}
}
if (luau === null) {
	console.error("No Luau interpreter found. See tools/README.md.");
	process.exit(1);
}

const run = spawnSync(luau, [join(root, "scripts", "export_audio.lua")], {
	cwd: root,
	encoding: "utf8",
	maxBuffer: 256 * 1024 * 1024,
});

if (run.error) {
	console.error(run.error.message);
	process.exit(1);
}
const problems = (run.stdout ?? "").split("\n").filter((line) => line.startsWith("PROBLEM "));
if (run.status !== 0 || problems.length > 0) {
	for (const problem of problems) console.error(problem.replace("PROBLEM ", "  problem: "));
	if (run.stderr) process.stderr.write(run.stderr);
	console.error("audio render failed");
	process.exit(1);
}

const lines = (run.stdout ?? "").split("\n");
mkdirSync(outDir, { recursive: true });

const written = [];
let index = 0;
while (index < lines.length) {
	const begin = lines[index].match(/^BEGIN (\S+) (\d+)$/);
	if (!begin) {
		index += 1;
		continue;
	}
	const [, name, byteCount] = begin;
	const expected = Number(byteCount);
	const chunks = [];
	index += 1;
	while (index < lines.length && !lines[index].startsWith("END ")) {
		const chunk = lines[index].trim();
		if (chunk.length > 0) chunks.push(chunk);
		index += 1;
	}
	const buffer = Buffer.from(chunks.join(""), "hex");
	if (buffer.length !== expected) {
		console.error(`${name}: expected ${expected} bytes, decoded ${buffer.length}`);
		process.exit(1);
	}
	const path = join(outDir, `${name}.wav`);
	writeFileSync(path, buffer);
	written.push({ name, bytes: buffer.length });
	index += 1;
}

// Pull the manifest block the Lua side printed.
const manifestStart = lines.indexOf("MANIFEST");
const manifestEnd = lines.indexOf("MANIFEST_END");
const entries = {};
if (manifestStart !== -1 && manifestEnd > manifestStart) {
	const body = lines.slice(manifestStart + 1, manifestEnd).join("\n");
	for (const match of body.matchAll(/"(\w+)": \{ "seconds": ([\d.]+), "bytes": (\d+) \}/g)) {
		entries[match[1]] = { seconds: Number(match[2]), bytes: Number(match[3]) };
	}
}

const manifest = {
	generatedBy: "scripts/export_audio.mjs",
	sampleRate: 22050,
	format: "mono 16-bit PCM",
	note: "Original synthesised audio. Upload each .wav as your own Roblox audio asset, then paste the asset ids into Audio.FALLBACK_IDS.",
	effects: entries,
	worksheet: Object.fromEntries(written.map(({ name }) => [name, { soundId: "rbxassetid://<PASTE_ID>" }])),
};
writeFileSync(join(outDir, "manifest.json"), `${JSON.stringify(manifest, null, 2)}\n`);

for (const { name, bytes } of written) {
	console.log(`  ${name.padEnd(10)} ${String(bytes).padStart(7)} bytes -> build/audio/${name}.wav`);
}
console.log(`wrote ${written.length} wav files + manifest.json to build/audio`);
