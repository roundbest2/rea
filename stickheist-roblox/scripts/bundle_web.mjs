#!/usr/bin/env node
/**
 * Bundles the browser presentation layer into one ES module.
 *
 * Why: `web/game.js` imports `./host.mjs`, which imports `fengari`. Browsers
 * cannot resolve bare specifiers, and serving node_modules over a static host is
 * not an option. esbuild inlines the whole graph into `web/game.bundle.js`.
 *
 * Two shims are required, both because fengari branches on `typeof process`:
 *   - `os.exit`, `io.read`, `debug.debug` use fs/tmp/readline-sync on Node and a
 *     browser path otherwise. Defining `process` as `undefined` makes esbuild
 *     fold the browser branches away, so the Node builtins are never bundled.
 *   - leftover `fs`/`tmp`/`crypto`/`path`/`os` stays external. Nothing in the
 *     browser path touches them, so the imports are unreachable.
 */
import { build } from "esbuild";
import { readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, "..");

/**
 * fengari's luaconf.js reads `process.env.FENGARICONF` at module scope, before
 * any `typeof process` guard. In a browser there is no `process`, so that read
 * has to go. Rewriting this one line is narrower than injecting a fake
 * `process` everywhere (which would also disable fengari's own browser
 * branches). The substitution is exact-match and fails loudly if upstream
 * changes the line.
 */
const fengariConfPatch = {
	name: "fengari-luaconf-patch",
	setup(pluginBuild) {
		pluginBuild.onLoad({ filter: /fengari[\\/]src[\\/]luaconf\.js$/ }, async (args) => {
			const source = await readFile(args.path, "utf8");
			const original = "const conf = (process.env.FENGARICONF ? JSON.parse(process.env.FENGARICONF) : {});";
			if (!source.includes(original)) {
				throw new Error(
					"bundle_web: fengari's luaconf.js changed. Re-check how it reads FENGARICONF.",
				);
			}
			return {
				contents: source.replace(original, "const conf = {};  // patched: no process in a browser"),
				loader: "js",
			};
		});
	},
};

await build({
	entryPoints: [join(root, "web/game.js")],
	outfile: join(root, "web/game.bundle.js"),
	bundle: true,
	format: "esm",
	platform: "browser",
	target: "es2020",
	plugins: [fengariConfPatch],
	define: {
		// fengari gates its Node-only stdlib (fs, tmp, readline-sync) on
		// `typeof process`. Mapping the identifier to `undefined` folds those
		// branches away, so the Node builtins are never bundled. The one
		// unguarded read is patched by `fengariConfPatch` above.
		"process": "undefined",
	},
	external: ["fs", "os", "tmp", "crypto", "path", "child_process", "readline-sync"],
	logLevel: "warning",
	sourcemap: false,
});

console.log("bundle_web: web/game.bundle.js");
