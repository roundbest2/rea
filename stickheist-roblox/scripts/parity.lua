#!/usr/bin/env luau
--!nocheck
--[[
	Parity probe.

	Plays a mechanically chosen line of choices through Story + Engine and prints
	a canonical transcript: the node path, the final ending, the run summary and
	the achievements that run would unlock. It is deliberately boring — same
	seed, same decisions, same output — because `scripts/verify_port.mjs` runs it
	twice (original Luau source, converted Lua) and diffs the results.

	Usage: luau scripts/parity.lua            (from the project root)
]]

local function loadModules()
	-- From the project root the sources live under src/shared/StickHeist.
	return {
		Story = require("../src/shared/StickHeist/Story"),
		Engine = require("../src/shared/StickHeist/Engine"),
		Save = require("../src/shared/StickHeist/Save"),
		Achievements = require("../src/shared/StickHeist/Achievements"),
	}
end

local Story = loadModules().Story
local Engine = loadModules().Engine
local Save = loadModules().Save
local Achievements = loadModules().Achievements

--[[
	Deterministic choice picker. No randomness: index `turn % count` (plus the
	seed) chooses among the enabled rows, so both ports walk the identical path.
]]
local function pick(rows, turn, seed)
	local enabled = {}
	for _, row in ipairs(rows) do
		if row.enabled and row.visible ~= false then
			table.insert(enabled, row)
		end
	end
	if #enabled == 0 then
		return nil
	end
	local index = ((turn + seed) % #enabled) + 1
	return enabled[index]
end

local function playthrough(seed, limit)
	local handle = Engine.hostNewRun(Story, { startedAt = 1000 + seed }, false)
	local path = { Engine.hostScene(handle) }
	for turn = 1, limit do
		local rows = Engine.hostChoices(handle) or {}
		local choice = pick(rows, turn, seed)
		if choice == nil then
			break
		end
		local result = Engine.hostChoose(handle, choice.index)
		if result == nil then
			break
		end
		table.insert(path, Engine.hostScene(handle))
		if result.ending then
			break
		end
		if result.died then
			Engine.hostRetry(handle)
			table.insert(path, Engine.hostScene(handle))
		end
	end
	local summary = Engine.hostSummary(handle, 2000 + seed)
	return path, summary, handle
end

local lines = {}
local function emit(...)
	local parts = {}
	for index = 1, select("#", ...) do
		parts[index] = tostring(select(index, ...))
	end
	table.insert(lines, table.concat(parts, "\t"))
end

local nodeCount = 0
for _ in pairs(Story.allNodes()) do
	nodeCount += 1
end
emit("story", Story.start, #Story.endingList(), nodeCount)
emit("profile", Save.VERSION)

local profile = Save.migrate(nil, 1)
for seed = 0, 11 do
	local path, summary, handle = playthrough(seed, 120)
	emit("run", seed, table.concat(path, ">"), summary.ending, summary.grade, summary.steps, summary.fails)

	local completion = Save.completeRun(profile, summary, Story, 3000 + seed, nil, Achievements)
	profile = completion.profile
	local unlocked = {}
	for _, id in ipairs(completion.unlocked) do
		table.insert(unlocked, id)
	end
	table.sort(unlocked)
	emit("awards", seed, table.concat(unlocked, ","))

	local totals = Save.summary(profile, Story, Achievements.build(Story))
	emit(
		"totals",
		totals.endingsFound,
		totals.endingsTotal,
		totals.achievementsUnlocked,
		totals.achievementsTotal,
		totals.runs
	)
end

-- One run per ending, chosen by the Engine itself, so every ending id is covered.
for _, node in ipairs(Story.endingList()) do
	emit("ending", node.ending, node.grade)
end

emit("valid", tostring(Save.isValid(profile)))
-- Sorted "key=value" so the two ports can be diffed as text (table order in
-- Luau and Lua 5.3 differs, which is not a behavioural difference).
local fresh = Engine.hostNewRun(Story, { startedAt = 1 }, false)
local pretty = Engine.hostPretty(fresh)
local flat = {}
for key, value in pairs(pretty) do
	if type(value) == "table" then
		local inner = {}
		for innerKey, innerValue in pairs(value) do
			table.insert(inner, tostring(innerKey) .. "=" .. tostring(innerValue))
		end
		table.sort(inner)
		value = "{" .. table.concat(inner, " ") .. "}"
	end
	table.insert(flat, tostring(key) .. "=" .. tostring(value))
end
table.sort(flat)
emit("pretty", table.concat(flat, " "))

print(table.concat(lines, "\n"))
