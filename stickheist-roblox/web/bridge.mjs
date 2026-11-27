/**
 * bridge.mjs — runs the game's real Luau modules inside a browser tab.
 *
 * Why this exists: the Roblox build needs Studio to look at, and a screenshot
 * is a poor way to check 20 endings, 26 achievements and the save migration
 * rules. So the *exact same* modules that run on the Roblox server
 * (Story / Engine / Save / Achievements) are executed here in Lua via Fengari,
 * with a tiny DOM renderer on the JS side.
 *
 * That means the `play/` build is a real build, not a mockup: if a choice is
 * locked in the browser it is locked for the same reason it is locked in
 * Roblox, because Engine.choose made the decision.
 *
 * Only the *presentation* is duplicated (Roblox Frames vs DOM). Everything
 * else — story, rules, saves, achievements — is shared.
 */
import { lua, lauxlib, lualib, to_luastring, to_jsstring } from "fengari";

const SOURCES = [
	"Story.lua",
	"Engine.lua",
	"Save.lua",
	"Achievements.lua",
	"Audio.lua",
];

/**
 * Load the shared modules once, returning a handle to call into them.
 *
 * `basePath` is where the converted modules live (relative to the page, so the
 * page must fetch them itself). Pass `sources` instead to inline them — the
 * bundle does this when opened from file://, where relative fetches are blocked.
 */
export async function createGame({ basePath = "./gen/", sources = null } = {}) {
	const L = lauxlib.luaL_newstate();
	lualib.luaL_openlibs(L);

	const sourceCache = new Map();
	async function readModule(name) {
		if (!sourceCache.has(name)) {
			if (sources && sources[name] != null) {
				sourceCache.set(name, sources[name]);
			} else {
				const response = await fetch(`${basePath}${name}`);
				if (!response.ok) throw new Error(`cannot fetch ${name}: ${response.status}`);
				sourceCache.set(name, await response.text());
			}
		}
		return sourceCache.get(name);
	}

	// Modules are loaded and stored in this JS-side registry. Each module is also
	// injected as a global before it runs, so a module that requires another can
	// find it. (A Lua-side table would not work: each chunk gets its own
	// environment, so writes from the shim would not be visible to the module.)
	const modules = new Map();

	async function load(name) {
		if (modules.has(name)) return;
		const source = await readModule(name);

		// Give this chunk the already-loaded modules as globals.
		for (const [loadedName, ref] of modules) {
			lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, ref);
			lua.lua_setglobal(L, to_luastring(loadedName.replace(".lua", "")));
		}

		const js = to_luastring(`return (function()\n${source}\nend)()`);
		if (lauxlib.luaL_loadbuffer(L, js, js.length, to_luastring(`@${name}`)) !== lua.LUA_OK) {
			throw new Error(to_jsstring(lua.lua_tostring(L, -1)));
		}
		if (lua.lua_pcall(L, 0, 1, 0) !== lua.LUA_OK) {
			throw new Error(to_jsstring(lua.lua_tostring(L, -1)));
		}

		const ref = lauxlib.luaL_ref(L, lua.LUA_REGISTRYINDEX);
		modules.set(name, ref);
	}

	// Lua 5.3 (the WASM interpreter) lacks a few Luau builtins the modules use.
	// This prelude defines only the differences; it never shadows real Luau.
	const PRELUDE = `
		if math.clamp == nil then
			function math.clamp(value, minimum, maximum)
				if value < minimum then return minimum end
				if value > maximum then return maximum end
				return value
			end
		end
		if table.clear == nil then
			function table.clear(t)
				for key in pairs(t) do t[key] = nil end
			end
		end
		if table.create == nil then
			function table.create(count, value)
				local out = {}
				for index = 1, count do out[index] = value end
				return out
			end
		end
		if bit32 == nil then bit32 = {} end
		if bit32.bxor == nil then
			function bit32.band(a, b)
				local result, bit = 0, 1
				while a > 0 and b > 0 do
					if a % 2 == 1 and b % 2 == 1 then result = result + bit end
					a = math.floor(a / 2); b = math.floor(b / 2); bit = bit * 2
				end
				return result
			end
			function bit32.bor(a, b)
				local result, bit = 0, 1
				while a > 0 or b > 0 do
					if a % 2 == 1 or b % 2 == 1 then result = result + bit end
					a = math.floor(a / 2); b = math.floor(b / 2); bit = bit * 2
				end
				return result
			end
			function bit32.bxor(a, b)
				local result, bit = 0, 1
				while a > 0 or b > 0 do
					if (a % 2) ~= (b % 2) then result = result + bit end
					a = math.floor(a / 2); b = math.floor(b / 2); bit = bit * 2
				end
				return result
			end
			function bit32.lshift(a, n) return (a * (2 ^ n)) % 4294967296 end
			function bit32.rshift(a, n) return math.floor(a / (2 ^ n)) end
		end
	`;
	{
		const js = to_luastring(PRELUDE);
		if (lauxlib.luaL_loadbuffer(L, js, js.length, to_luastring("@prelude")) !== lua.LUA_OK) {
			throw new Error(to_jsstring(lua.lua_tostring(L, -1)));
		}
		if (lua.lua_pcall(L, 0, 0, 0) !== lua.LUA_OK) {
			throw new Error(to_jsstring(lua.lua_tostring(L, -1)));
		}
	}

	// Module-to-module requires resolve to the loaded global of the same name.
	// (Installed eagerly: modules are loaded in dependency order below.)
	{
		lua.lua_pushjsfunction(L, (state) => {
			const name = to_jsstring(lua.lua_tostring(state, 1)).replace(".lua", "");
			lua.lua_getglobal(state, to_luastring(name));
			if (lua.lua_isnil(state, -1)) {
				lua.lua_pop(state, 1);
				lua.lua_pushnil(state);
				return 1;
			}
			return 1;
		});
		lua.lua_setglobal(L, to_luastring("require"));
	}

	for (const name of SOURCES) {
		await load(name);
	}

	// Modules loaded later must still see earlier globals inside their own
	// chunks, so expose every module as a global at the end as well.
	for (const [name, ref] of modules) {
		lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, ref);
		lua.lua_setglobal(L, to_luastring(name.replace(".lua", "")));
	}

	// Pull the four modules out into JS-land as opaque references.
	const handle = {};
	for (const [name, ref] of modules) {
		handle[name.replace(".lua", "")] = ref;
	}

	return new GameHandle(L, handle);
}

class GameHandle {
	constructor(L, refs) {
		this.L = L;
		this.refs = refs;
		// Functions that Lua may call back into (see `GameHandle.call`).
		this.callbacks = new Map();
	}

	/** Reads a plain value from a module by dotted path, e.g. "Story.start". */
	read(moduleName, path) {
		const L = this.L;
		lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, this.refs[moduleName]);
		for (const part of path.split(".")) {
			lua.lua_getfield(L, -1, to_luastring(part));
			lua.lua_remove(L, -2);
		}
		const value = readLuaValue(L, -1);
		lua.lua_pop(L, 1);
		return value;
	}

	/** Calls a function on a module by dotted path, e.g. "Story.emergency". */
	call(moduleName, path, args = []) {
		const L = this.L;
		lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, this.refs[moduleName]);
		for (const part of path.split(".")) {
			lua.lua_getfield(L, -1, to_luastring(part));
			lua.lua_remove(L, -2);
		}
		for (const arg of args) pushJsValue(L, arg);
		const status = lua.lua_pcall(L, args.length, 1, 0);
		if (status !== lua.LUA_OK) {
			const error = to_jsstring(lua.lua_tostring(L, -1));
			lua.lua_pop(L, 1);
			throw new Error(error);
		}
		const value = readLuaValue(L, -1);
		lua.lua_pop(L, 1);
		return value;
	}
}

function pushJsValue(L, value) {
	if (value === null || value === undefined) {
		lua.lua_pushnil(L);
	} else if (typeof value === "boolean") {
		lua.lua_pushboolean(L, value);
	} else if (typeof value === "number") {
		lua.lua_pushnumber(L, value);
	} else if (typeof value === "string") {
		lua.lua_pushstring(L, to_luastring(value));
	} else if (Array.isArray(value)) {
		// Arrays can carry named properties too (a Lua table with both list and
		// map parts round-trips as one). Dropping the named half was a real bug:
		// `profile.endings` would silently empty out between calls.
		const named = Object.keys(value).filter((key) => !/^\d+$/.test(key));
		lua.lua_createtable(L, value.length, named.length);
		value.forEach((item, index) => {
			pushJsValue(L, item);
			lua.lua_rawseti(L, -2, index + 1);
		});
		for (const key of named) {
			pushJsValue(L, value[key]);
			lua.lua_setfield(L, -2, to_luastring(key));
		}
	} else if (typeof value === "object") {
		lua.lua_createtable(L, 0, Object.keys(value).length);
		for (const [key, item] of Object.entries(value)) {
			pushJsValue(L, item);
			lua.lua_setfield(L, -2, to_luastring(key));
		}
	} else {
		lua.lua_pushnil(L);
	}
}

function readLuaValue(L, index) {
	const type = lua.lua_type(L, index);
	switch (type) {
		case lua.LUA_TNIL:
			return null;
		case lua.LUA_TBOOLEAN:
			return lua.lua_toboolean(L, index);
		case lua.LUA_TNUMBER:
			return lua.lua_tonumber(L, index);
		case lua.LUA_TSTRING:
			return to_jsstring(lua.lua_tostring(L, index));
		case lua.LUA_TTABLE:
			return readLuaTable(L, index);
		default:
			return null;
	}
}

function readLuaTable(L, index) {
	const absolute = lua.lua_absindex(L, index);
	const keys = [];
	lua.lua_pushnil(L);
	while (lua.lua_next(L, absolute) !== 0) {
		const value = readLuaValue(L, -1);
		const key = readLuaValue(L, -2);
		keys.push([key, value]);
		lua.lua_pop(L, 1);
	}
	// Arrays (1..n contiguous) become real JS arrays so the renderer can trust
	// `.map`; everything else becomes an object.
	let isArray = keys.length > 0;
	let maxIndex = 0;
	for (const [key] of keys) {
		if (typeof key !== "number" || key < 1 || !Number.isInteger(key)) {
			isArray = false;
			break;
		}
		maxIndex = Math.max(maxIndex, key);
	}
	if (isArray && maxIndex !== keys.length) {
		isArray = false;
	}
	if (keys.length === 0) {
		return [];
	}
	if (isArray) {
		const out = new Array(keys.length);
		for (const [key, value] of keys) out[key - 1] = value;
		return out;
	}
	const out = {};
	for (const [key, value] of keys) out[key] = value;
	return out;
}
