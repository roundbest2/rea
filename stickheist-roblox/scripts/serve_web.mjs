#!/usr/bin/env node
/**
 * Minimal static server for the browser build.
 *
 * Binds 0.0.0.0 and takes the port from PORT so it can be reached through a
 * sandbox proxy. Serves only `web/`, and only known extensions — this is a
 * preview server, not a file server.
 */
import { createServer } from "node:http";
import { readFile, stat } from "node:fs/promises";
import { extname, join, normalize, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { dirname } from "node:path";

const here = dirname(fileURLToPath(import.meta.url));
const webRoot = join(here, "..", "web");
const port = Number(process.env.PORT ?? 4173);
const host = process.env.HOST ?? "0.0.0.0";

const TYPES = {
	".html": "text/html; charset=utf-8",
	".js": "text/javascript; charset=utf-8",
	".mjs": "text/javascript; charset=utf-8",
	".css": "text/css; charset=utf-8",
	".lua": "text/plain; charset=utf-8",
	".json": "application/json; charset=utf-8",
	".svg": "image/svg+xml",
	".png": "image/png",
	".ico": "image/x-icon",
};

const server = createServer(async (request, response) => {
	const url = new URL(request.url ?? "/", `http://${request.headers.host ?? "localhost"}`);
	let path = decodeURIComponent(url.pathname);
	if (path.endsWith("/")) path += "index.html";

	// Reject anything that escapes web/.
	const resolved = normalize(join(webRoot, path));
	if (!resolved.startsWith(webRoot + sep) || resolved.includes(`${sep}..${sep}`)) {
		response.writeHead(403).end("forbidden");
		return;
	}
	if (!TYPES[extname(resolved)]) {
		response.writeHead(404).end("not found");
		return;
	}

	try {
		const info = await stat(resolved);
		if (!info.isFile()) throw new Error("not a file");
		const body = await readFile(resolved);
		response.writeHead(200, {
			"content-type": TYPES[extname(resolved)],
			"cache-control": "no-store",
			// Not needed by the game, but harmless and keeps the preview happy
			// if it is ever embedded.
			"access-control-allow-origin": "*",
		});
		response.end(body);
	} catch {
		response.writeHead(404).end("not found");
	}
});

server.listen(port, host, () => {
	console.log(`serve_web: http://${host}:${port}/  (root: web/)`);
});
