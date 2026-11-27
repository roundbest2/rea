#!/usr/bin/env node
/**
 * luaify — makes the Luau modules loadable by a plain Lua 5.3/5.4 runtime.
 *
 * The browser build runs the *same* game modules the Roblox server runs, which
 * means the Lua-in-WASM interpreter has to accept them. Two things block that:
 *
 *   1. Luau type annotations  (`function f(a: string): boolean`)
 *   2. `goto` as an identifier (reserved in Lua 5.3) — already avoided in the
 *      source, so nothing to do here.
 *
 * This is a small tokenizer, not a regex: it understands strings, long strings,
 * comments and long comments, so a colon inside narration text is never touched.
 * It then removes:
 *
 *   - `type X = ...` / `export type X = ...` declarations
 *   - `<T, U>` generic parameter lists on function definitions
 *   - `: Type` annotations on parameters, locals and return values
 *   - `:: Type` casts
 *   - `--!strict` / `--!nonstrict` directives (harmless but noise)
 *
 * Correctness is not assumed: `npm run verify` compares the behaviour of the
 * stripped copy against the real Luau interpreter over thousands of seeded
 * playthroughs (see tests/golden.lua + scripts/verify_port.mjs). If the stripper
 * ever mangles something, that comparison fails.
 */
import { readdirSync, readFileSync, mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));

/** Token kinds we care about. */
export function tokenize(source) {
	const tokens = [];
	let index = 0;
	const length = source.length;

	while (index < length) {
		const char = source[index];

		// Long comments --[[ ... ]] and long strings [[ ... ]] / [==[ ... ]==]
		const longMatch = /^(\[=*\[)/.exec(source.slice(index));
		if (longMatch) {
			const open = longMatch[1];
			const close = closingFor(open);
			const end = source.indexOf(close, index + open.length);
			const stop = end === -1 ? length : end + close.length;
			tokens.push({ type: "longstring", text: source.slice(index, stop) });
			index = stop;
			continue;
		}

		// Long comments (--[[ ... ]]) must win over the single-line rule.
		const longComment = /^--(\[=*\[)/.exec(source.slice(index));
		if (longComment) {
			const open = longComment[1];
			const close = closingFor(open);
			const end = source.indexOf(close, index + open.length);
			const stop = end === -1 ? length : end + close.length;
			tokens.push({ type: "comment", text: source.slice(index, stop) });
			index = stop;
			continue;
		}

		if (char === "-" && source[index + 1] === "-") {
			const lineEnd = source.indexOf("\n", index);
			const stop = lineEnd === -1 ? length : lineEnd;
			tokens.push({ type: "comment", text: source.slice(index, stop) });
			index = stop;
			continue;
		}

		if (char === '"' || char === "'") {
			let stop = index + 1;
			while (stop < length) {
				if (source[stop] === "\\") stop += 2;
				else if (source[stop] === char) {
					stop += 1;
					break;
				} else stop += 1;
			}
			tokens.push({ type: "string", text: source.slice(index, stop) });
			index = stop;
			continue;
		}

		if (/\s/.test(char)) {
			let stop = index;
			while (stop < length && /\s/.test(source[stop])) stop += 1;
			tokens.push({ type: "space", text: source.slice(index, stop) });
			index = stop;
			continue;
		}

		const identifier = /^[A-Za-z_][A-Za-z0-9_]*/.exec(source.slice(index));
		if (identifier) {
			tokens.push({ type: "name", text: identifier[0] });
			index += identifier[0].length;
			continue;
		}

		const number = /^0[xX][0-9a-fA-F]+|^\d+\.?\d*([eE][+-]?\d+)?/.exec(source.slice(index));
		if (number) {
			tokens.push({ type: "number", text: number[0] });
			index += number[0].length;
			continue;
		}

		// Variadic marker, and the three-character operators we care about.
		if (source.startsWith("...", index)) {
			tokens.push({ type: "op", text: "..." });
			index += 3;
			continue;
		}

		const two = source.slice(index, index + 2);
		if (two === "::" || two === "->" || two === "..") {
			tokens.push({ type: "op", text: two });
			index += 2;
			continue;
		}

		tokens.push({ type: "op", text: char });
		index += 1;
	}

	return tokens;
}

/**
 * `[[` closes with `]]`, `[==[` closes with `]==]`. Getting this wrong makes a
 * long comment swallow the rest of the file, which is exactly the bug this
 * function exists to prevent.
 */
function closingFor(open) {
	const equals = open.slice(1, -1);
	return `]${equals}]`;
}

const isTrivia = (token) => token.type === "space" || token.type === "comment";
const nextSignificant = (tokens, from) => {
	for (let i = from; i < tokens.length; i += 1) {
		if (!isTrivia(tokens[i])) return i;
	}
	return -1;
};

/** Walks a balanced pair from an opening token, returning the index after it. */
function skipBalanced(tokens, index) {
	const opens = { "(": ")", "{": "}", "[": "]", "<": ">" };
	const open = tokens[index].text;
	const close = opens[open];
	if (close === undefined) return index + 1;

	let depth = 0;
	for (let i = index; i < tokens.length; i += 1) {
		if (isTrivia(tokens[i])) continue;
		if (tokens[i].type === "string" || tokens[i].type === "longstring") continue;
		if (tokens[i].text === open) depth += 1;
		else if (tokens[i].text === close) {
			depth -= 1;
			if (depth === 0) return i + 1;
		}
	}
	return tokens.length;
}

/**
 * Skips one type expression starting at `index`, returning the index of the
 * first token after it.
 */
function skipType(tokens, index) {
	let i = index;

	for (;;) {
		// Skip whitespace but STOP at comments: a `--` after an annotation is the
		// start of a trailing comment, not part of the type.
		while (i < tokens.length && tokens[i].type === "space") i += 1;
		if (i >= tokens.length) return tokens.length;
		const at = i;
		const token = tokens[at];
		if (token.type === "comment") return at - 1 < 0 ? 0 : at;

		if (token.text === "{" || token.text === "(" || token.text === "[") {
			i = skipBalanced(tokens, at);
		} else if (token.text === "<") {
			i = skipBalanced(tokens, at);
		} else if (token.type === "name") {
			i = at + 1;
		} else if (token.text === "...") {
			i = at + 1;
		} else {
			return at;
		}

		// Qualified name: A.B.C
		let after = nextSignificant(tokens, i);
		while (after !== -1 && tokens[after].text === ".") {
			const nameAt = nextSignificant(tokens, after + 1);
			if (nameAt === -1 || tokens[nameAt].type !== "name") break;
			i = nameAt + 1;
			after = nextSignificant(tokens, i);
		}

		// Union / intersection / optional / arrow.
		// A comment ends the type too.
		if (after !== -1 && tokens[after].type === "comment") {
			return i;
		}
		if (after !== -1 && (tokens[after].text === "|" || tokens[after].text === "&")) {
			i = after + 1;
			continue;
		}
		if (after !== -1 && tokens[after].text === "?") {
			return after + 1;
		}
		if (after !== -1 && tokens[after].text === "->") {
			i = after + 1;
			continue;
		}
		if (after !== -1 && tokens[after].text === "," && tokens[at].text !== "") {
			// Tuple type: (a, b) already handled by balance; a bare `a, b` only
			// occurs inside parens, so stop here.
			return i;
		}
		return i;
	}
}

/**
 * Rewrites Luau compound assignment (`x += 1`, `t.k -= 2`, `a[i] *= 3`) into
 * plain Lua. Works on tokens, skipping strings and comments, and strips the
 * whitespace on either side of the operator so the rebuilt lvalue is valid.
 */
function expandCompoundAssignment(tokens) {
	const out = [];
	let i = 0;
	const ARITHMETIC = new Set(["+", "-", "*", "/", "%", "^"]);

	// Reads a dotted/indexed lvalue starting at `start`; returns [text, nextIndex].
	function readLValue(start) {
		const first = nextSignificant(tokens, start);
		if (first === -1 || tokens[first].type !== "name") return [null, start];
		let text = tokens[first].text;
		let cursor = first + 1;
		for (;;) {
			const dot = nextSignificant(tokens, cursor);
			if (dot !== -1 && tokens[dot].text === ".") {
				const field = nextSignificant(tokens, dot + 1);
				if (field === -1 || tokens[field].type !== "name") break;
				text += `.${tokens[field].text}`;
				cursor = field + 1;
				continue;
			}
			if (dot !== -1 && tokens[dot].text === "[") {
				const close = skipBalanced(tokens, dot);
				text += `[${tokens.slice(dot + 1, close - 1).map((t) => t.text).join("")}]`;
				cursor = close;
				continue;
			}
			break;
		}
		return [text, cursor];
	}

	while (i < tokens.length) {
		// Trivia is emitted untouched; an lvalue never starts mid-whitespace, and
		// consuming it here is how statements end up glued together.
		if (isTrivia(tokens[i])) {
			out.push(tokens[i]);
			i += 1;
			continue;
		}
		const [target, afterTarget] = readLValue(i);
		if (target !== null) {
			const opAt = nextSignificant(tokens, afterTarget);
			const op = opAt === -1 ? null : tokens[opAt];

			// `..=`
			if (op && op.text === ".") {
				const second = nextSignificant(tokens, opAt + 1);
				const equal = second === -1 ? -1 : nextSignificant(tokens, second + 1);
				if (
					second !== -1 &&
					tokens[second].text === "." &&
					equal !== -1 &&
					tokens[equal].text === "="
				) {
					out.push({ type: "name", text: `${target} = ${target} ..` });
					i = equal + 1;
					continue;
				}
			}

			if (op && ARITHMETIC.has(op.text)) {
				const equal = nextSignificant(tokens, opAt + 1);
				if (equal !== -1 && tokens[equal].text === "=") {
					// Preserve any whitespace/newline that preceded the lvalue, so
					// statements do not run together (`end` + `x = ...`).
					for (let k = i - 1; k >= 0 && out.length > 0; k -= 1) {
						break;
					}
					out.push({ type: "name", text: `${target} = ${target} ${op.text}` });
					// Emit the whitespace between the operator and `=`, then resume at
					// the `=`. Resuming at `equal + 1` would swallow a following space
					// and glue the next statement onto this one.
					for (let k = opAt + 1; k < equal; k += 1) {
						out.push(tokens[k]);
					}
					i = equal + 1;
					continue;
				}
			}
		}
		out.push(tokens[i]);
		i += 1;
	}
	return out;
}


/**
 * Rewrites Luau's `if .. then .. else ..` *expression* into an immediately
 * invoked function:
 *
 *     local x = if a then b else c
 *     local x = (function() if a then return b else return c end end)()
 *
 * Expressions can nest and can span lines, so this walks tokens with a small
 * recursive parser rather than pattern-matching text.
 */
function rewriteIfExpressions(tokens) {
	function rewriteRange(from, to) {
		// Returns a new token array for tokens[from, to).
		const out = [];
		let i = from;
		while (i < to) {
			const token = tokens[i];
			// An `if` that appears where a value is expected.
			const prev = lastSignificant(out);
			const valueExpected =
				prev === null ||
				["=", "(", ",", "{", "[", "return", "then", "else", "..", "-", "+", "*", "/", "%", "^", "and", "or", "not", "==", "~=", "<", ">", "<=", ">="].includes(prev.text);
			if (token.text === "if" && valueExpected) {
				const parsed = parseIfExpression(i, to);
				if (parsed !== null) {
					out.push({ type: "op", text: "(" }, { type: "name", text: "function() " }, ...parsed.tokens, { type: "name", text: " end" }, { type: "op", text: ")" }, { type: "op", text: "(" }, { type: "op", text: ")" });
					i = parsed.next;
					continue;
				}
			}
			out.push(token);
			i += 1;
		}
		return out;
	}

	function lastSignificant(list) {
		for (let i = list.length - 1; i >= 0; i -= 1) {
			if (!isTrivia(list[i])) return list[i];
		}
		return null;
	}

	// Parses an `if` expression at `start`; returns { tokens, next } or null.
	function parseIfExpression(start, limit) {
		const pieces = [];
		let cursor = start + 1; // past `if`

		// Collect the condition, then find its matching `then` at depth 0.
		const condition = [];
		let depth = 0;
		let thenAt = -1;
		for (let i = cursor; i < limit; i += 1) {
			const current = tokens[i];
			if (isTrivia(current)) {
				condition.push(current);
				continue;
			}
			if (["(", "{", "["].includes(current.text)) depth += 1;
			else if ([")", "}", "]"].includes(current.text)) {
				if (depth === 0) return null;
				depth -= 1;
			}
			if (depth === 0 && current.text === "then") {
				thenAt = i;
				break;
			}
			if (depth === 0 && (current.text === "do" || current.text === "end")) return null;
			condition.push(current);
		}
		if (thenAt === -1) return null;

		// `then` branch: up to `else` or `elseif` at the same depth.
		const thenBranch = [];
		depth = 0;
		let elseAt = -1;
		for (let i = thenAt + 1; i < limit; i += 1) {
			const current = tokens[i];
			if (isTrivia(current)) {
				thenBranch.push(current);
				continue;
			}
			if (["(", "{", "["].includes(current.text)) depth += 1;
			else if ([")", "}", "]"].includes(current.text)) {
				if (depth === 0) return null;
				depth -= 1;
			}
			if (depth === 0 && (current.text === "else" || current.text === "elseif")) {
				elseAt = i;
				break;
			}
			if (depth === 0 && (current.text === "end" || current.text === "do")) return null;
			thenBranch.push(current);
		}
		if (elseAt === -1) return null;

		// `else` branch: up to the end of the expression. We stop at a token that
		// cannot continue a value (a statement keyword, a closing bracket that
		// belongs to the caller, or a newline followed by a statement start).
		const isElseIf = tokens[elseAt].text === "elseif";
		const elseBranch = [];
		depth = 0;
		let endAt = limit;
		for (let i = elseAt + 1; i < limit; i += 1) {
			const current = tokens[i];
			if (isTrivia(current)) {
				elseBranch.push(current);
				continue;
			}
			if (["(", "{", "["].includes(current.text)) depth += 1;
			else if ([")", "}", "]"].includes(current.text)) {
				if (depth === 0) {
					endAt = i;
					break;
				}
				depth -= 1;
			}
			if (depth === 0) {
				const statementStarters = ["end", "local", "return", "for", "while", "repeat", "until", "function", "do"];
				if (statementStarters.includes(current.text)) {
					endAt = i;
					break;
				}
				// A comma or closing bracket ends the expression.
				if ([",", ";"].includes(current.text)) {
					endAt = i;
					break;
				}
			}
			elseBranch.push(current);
		}

		const formatBranch = (branch) => branch.filter((t) => t.type !== "space" || t.text.includes("\n")).map((t) => t.text).join("");
		pieces.push(
			{ type: "name", text: `if ${formatBranch(condition)} then return ${formatBranch(thenBranch)} else ` },
		);
		if (isElseIf) {
			const nested = parseIfExpression(elseAt, endAt);
			if (nested === null) return null;
			pieces.push(...nested.tokens);
			pieces.push({ type: "name", text: " end" });
			return { tokens: pieces, next: nested.next };
		}
		pieces.push({ type: "name", text: `return ${formatBranch(elseBranch)} end ` });
		return { tokens: pieces, next: endAt };
	}

	return rewriteRange(0, tokens.length);
}

export function luaify(source) {
	const tokens = tokenize(source);
	const out = [];
	let i = 0;

	while (i < tokens.length) {
		const token = tokens[i];

		// Drop the mode directive comments.
		if (token.type === "comment" && /^--!(strict|nonstrict)/.test(token.text)) {
			i += 1;
			continue;
		}

		// `type X = ...` / `export type X = ...`
		if (token.type === "name" && (token.text === "type" || token.text === "export")) {
			const nameAt = nextSignificant(tokens, i + 1);
			const isExport = token.text === "export";
			if (
				nameAt !== -1 &&
				(isExport ? tokens[nameAt].text === "type" : tokens[nameAt].type === "name")
			) {
				// Consume up to end of line for line-based declarations, or to a
				// blank-line boundary. Type aliases in this project are one line.
				let j = nameAt;
				let depth = 0;
				while (j < tokens.length) {
					const current = tokens[j];
					if (isTrivia(current)) {
						if (current.type === "comment" || depth === 0) {
							if (current.text.includes("\n")) {
								j += 1;
								break;
							}
						}
						j += 1;
						continue;
					}
					if (current.text === "{" || current.text === "(" || current.text === "<") depth += 1;
					else if (current.text === "}" || current.text === ")" || current.text === ">") depth -= 1;
					j += 1;
					if (depth === 0 && j < tokens.length && isTrivia(tokens[j]) && tokens[j].text.includes("\n")) {
						j += 1;
						break;
					}
				}
				i = j;
				continue;
			}
		}

		// Generic parameter list on a function definition: `f<T>(`
		if (token.type === "name") {
			const ltAt = nextSignificant(tokens, i + 1);
			if (ltAt !== -1 && tokens[ltAt].text === "<") {
				const afterGenerics = skipBalanced(tokens, ltAt);
				const parenAt = nextSignificant(tokens, afterGenerics);
				if (parenAt !== -1 && tokens[parenAt].text === "(") {
					out.push(token);
					i = afterGenerics;
					continue;
				}
			}
		}

		// `::` cast — drop the operator and the type after it.
		if (token.type === "op" && token.text === "::") {
			i = skipType(tokens, i + 1);
			continue;
		}

		// `: Type` annotation.
		if (token.type === "op" && token.text === ":") {
			const prevAt = nextSignificant(tokens, i - 1);
			const prev = prevAt === -1 ? null : tokens[prevAt];
			const previousIsValueLike =
				prev !== null &&
				(prev.type === "name" ||
					prev.text === ")" ||
					prev.text === "]" ||
					prev.text === ">" ||
					prev.text === "...");

			if (previousIsValueLike) {
				const typeEnd = skipType(tokens, i + 1);
				const after = nextSignificant(tokens, typeEnd);
				// A method call is `obj:name(`, where the type-skip consumed one
				// name and the next token is `(`. Declarations are never followed
				// by `(` at that point.
				const isMethodCall =
					after !== -1 &&
					tokens[after].text === "(" &&
					prev.type === "name" &&
					tokens[nextSignificant(tokens, i + 1)]?.type === "name" &&
					typeEnd === nextSignificant(tokens, i + 1) + 1;

				if (!isMethodCall) {
					i = typeEnd;
					continue;
				}
			}
		}

		out.push(token);
		i += 1;
	}

	const noIfExpressions = rewriteIfExpressions(out);
	const expanded = expandCompoundAssignment(noIfExpressions);
	let result = expanded.map((t) => t.text).join("");

	// Collapse the whitespace left behind by removed annotations, but never
	// inside strings (they were preserved as single tokens, so this is safe for
	// the trailing-space case only).
	result = result.replace(/[ \t]+\n/g, "\n");
	result = result.replace(/\(\s+,/g, "(");
	result = result.replace(/,\s*,/g, ",");
	result = result.replace(/\(\s*\)/g, "()");

	return result;
}

function main() {
	const sourceDir = join(root, "src", "shared", "StickHeist");
	const targetDir = join(root, "web", "gen");
	mkdirSync(targetDir, { recursive: true });

	const files = readdirSync(sourceDir).filter((name) => name.endsWith(".lua") && name !== "StickFigure.lua" && name !== "SetBuilder.lua" && name !== "Palette.lua" && name !== "Remotes.lua");
	let converted = 0;
	for (const name of files) {
		const source = readFileSync(join(sourceDir, name), "utf8");
		const output = luaify(source);
		writeFileSync(join(targetDir, name), `-- GENERATED from src/shared/StickHeist/${name} by scripts/luaify.mjs.\n-- Do not edit: edit the Luau source instead.\n${output}`);
		converted += 1;
	}
	// Inline copy: the bundle uses this so the page also runs from file://,
	// where relative `fetch` of the generated modules is blocked.
	const names = files.map((name) => name.replace(/\.lua$/, ""));
	const inline = [
		"// GENERATED from src/shared/StickHeist by scripts/luaify.mjs.",
		"// Do not edit: this is the inlined form the browser bundle ships.",
		"export const SOURCES = {",
		...files.map((name, index) => {
			const body = readFileSync(join(targetDir, name), "utf8");
			return `\t${JSON.stringify(name)}: ${JSON.stringify(body)},`;
		}),
		"};",
		"",
	].join("\n");
	writeFileSync(join(root, "web", "gen", "sources.bundle.js"), inline);
	void names;

	console.log(`luaify: ${converted} modules -> web/gen/ (+ sources.bundle.js)`);
}

if (process.argv[1] && process.argv[1].endsWith("luaify.mjs")) {
	main();
}
