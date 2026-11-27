--!strict
--[[
	Achievements
	============

	Pure achievement rules. No Roblox APIs, so the whole thing is testable with
	the stock Luau CLI.

	DESIGN
	------
	An achievement is a table:

		id      string
		name    string
		desc    string            -- shown when unlocked
		hint    string?           -- shown when locked (omit for hidden ones)
		hidden  boolean?          -- locked entries render as "???"
		tier    "bronze"|"silver"|"gold"|"platinum"
		check   (profile, run) -> boolean
		progress (profile) -> number?   -- optional 0..1 for the gallery bar

	`profile` is the persisted save record (see Save.lua). `run` is the summary of
	the run that just finished:

		run.ending    string      -- ending id
		run.grade     string      -- success|fail|secret|joke
		run.flags     {string}    -- flags held at the end
		run.items     {string}    -- items held at the end
		run.fails     number      -- deaths/retries during this run
		run.steps     number      -- scenes visited
		run.loot      boolean     -- left with loot
		run.seconds   number

	Every achievement is evaluated against the *whole profile*, so checks can
	reference "all fail endings" etc. without the caller tracking that itself.
]]

local Achievements = {}

-- Endings are injected at the bottom of this file from Story, so the two stay
-- in sync automatically and adding an ending can never silently skip an
-- achievement.

local function hasFlag(run: any, flag: string): boolean
	for _, value in ipairs(run.flags or {}) do
		if value == flag or value == "flag." .. flag then
			return true
		end
	end
	return false
end

--[[
	Resolves an ending list from either a story object (Roblox: has
	`endingList`) or plain node data (browser bridge: `{ nodes = ... }`, because
	functions do not survive serialisation). Keeping both shapes working is what
	lets the Roblox build and the browser build share this file unchanged.
]]
-- Sorted by ending id so `build` produces a stable order regardless of which
-- input shape it received (node maps iterate in arbitrary order).
local function sortEndings(list: { any }): { any }
	table.sort(list, function(a: any, b: any)
		return tostring(a.ending) < tostring(b.ending)
	end)
	return list
end

local function kindOf(node: any): string?
	local ok, kind = pcall(function()
		return node.kind
	end)
	if not ok then
		return nil
	end
	return kind
end

local function endingsOf(story: any): { any }
	if type(story.endingList) == "function" then
		local listed = story.endingList
		return sortEndings((listed :: any)())
	end
	-- A bare list of records (what a bridge returns for a node map).
	if type(story) == "table" and kindOf(story[1]) ~= nil then
		local list = {}
		for _, node in ipairs(story) do
			if kindOf(node) == "ending" then
				table.insert(list, node)
			end
		end
		return sortEndings(list)
	end
	local nodes = (type(story) == "table" and story.nodes) or story
	local list = {}
	for _, node in pairs(nodes) do
		if type(node) == "table" and kindOf(node) == "ending" then
			table.insert(list, node)
		end
	end
	return sortEndings(list)
end

Achievements.endingsOf = endingsOf

local function countEndingsByGrade(profile: any, grade: string, story: any): (number, number)
	local reached, total = 0, 0
	for _, node in ipairs(endingsOf(story)) do
		if node.grade == grade then
			total += 1
			if profile.endings[node.ending] then
				reached += 1
			end
		end
	end
	return reached, total
end

--[[
	Builds the achievement list. Called with Story so this module does not need
	to require it (keeps the dependency arrow one-way: Achievements -> nothing).
]]
function Achievements.build(story: any): { any }
	local list = {}

	local function add(entry: any)
		table.insert(list, entry)
	end

	-- ------------------------------------------------------------------
	-- One per ending. These are generated so every authored ending is
	-- guaranteed to have an achievement, in authored order.
	-- ------------------------------------------------------------------
	for _, node in ipairs(endingsOf(story)) do
		local gradeTier = "bronze"
		if node.grade == "secret" then
			gradeTier = "gold"
		elseif node.grade == "success" then
			gradeTier = "silver"
		end
		add({
			id = "ending_" .. node.ending,
			name = node.name,
			desc = string.format("Reach the \"%s\" ending.", node.name),
			hidden = node.grade == "secret",
			tier = gradeTier,
			kind = "ending",
			ending = node.ending,
			check = function(profile: any, run: any): boolean
				return run.ending == node.ending
			end,
		})
	end

	-- ------------------------------------------------------------------
	-- Play-style achievements.
	-- ------------------------------------------------------------------
	add({
		id = "first_night",
		name = "First Night",
		desc = "Finish your first run, however badly.",
		tier = "bronze",
		check = function(_profile: any, _run: any): boolean
			return true
		end,
	})

	add({
		id = "clean_hands",
		name = "Clean Hands",
		desc = "Reach an ending with an empty trolley and a clear conscience.",
		tier = "silver",
		check = function(_profile: any, run: any): boolean
			return run.ending == "cleanhands" and not run.loot
		end,
	})

	add({
		id = "ghost",
		name = "Ghost",
		desc = "Reach a success ending without a single failure that night.",
		hint = "Try a run where nothing goes wrong. Nothing.",
		tier = "gold",
		check = function(_profile: any, run: any): boolean
			return run.grade == "success" and run.fails == 0
		end,
	})

	add({
		id = "persistent",
		name = "Persistent",
		desc = "Fail five times in a single night and keep going.",
		tier = "bronze",
		check = function(_profile: any, run: any): boolean
			return run.fails >= 5
		end,
	})

	add({
		id = "van_life",
		name = "Van Life",
		desc = "Reach a success ending in Pike's van.",
		tier = "silver",
		check = function(_profile: any, run: any): boolean
			return run.ending == "pike" or run.ending == "crane"
		end,
	})

	add({
		id = "tea_time",
		name = "Do Not Hurry The Water",
		desc = "Have tea with the enemy.",
		hint = "Vance is a terrible man and an excellent host.",
		tier = "silver",
		check = function(_profile: any, run: any): boolean
			return hasFlag(run, "drankTea")
		end,
	})

	add({
		id = "behind_the_cat",
		name = "Behind The Cat",
		desc = "Find what is behind the cat poster.",
		hint = "Someone keeps a secret in a break room.",
		tier = "silver",
		check = function(_profile: any, run: any): boolean
			return hasFlag(run, "originalReport")
		end,
	})

	add({
		id = "gerald",
		name = "Gerald Says Hi",
		desc = "Make a friend on the plaza before the job even starts.",
		hint = "Some people are waiting to hand you a ladder.",
		tier = "bronze",
		check = function(_profile: any, run: any): boolean
			return hasFlag(run, "geraldFriend")
		end,
	})

	add({
		id = "loud",
		name = "That Was The Plan?",
		desc = "Use the fire alarm panel for something other than fire.",
		tier = "bronze",
		check = function(_profile: any, run: any): boolean
			return hasFlag(run, "mayhem") or hasFlag(run, "blown")
		end,
	})

	add({
		id = "newspaper",
		name = "A Real Voice",
		desc = "Talk your way into a book deal.",
		tier = "bronze",
		special = true,
		hidden = true,
		check = function(_profile: any, run: any): boolean
			return run.ending == "surrendered_writeup"
		end,
	})

	add({
		id = "all_fails",
		name = "Learning Experience",
		desc = "Reach every failed ending.",
		hint = "There is more than one way to be caught.",
		tier = "gold",
		progress = function(profile: any): number
			local reached, total = countEndingsByGrade(profile, "fail", story)
			return if total == 0 then 0 else reached / total
		end,
		check = function(profile: any): boolean
			local reached, total = countEndingsByGrade(profile, "fail", story)
			return total > 0 and reached == total
		end,
	})

	add({
		id = "all_secrets",
		name = "The Long Way Round",
		desc = "Reach every secret ending.",
		hint = "Some ways out are not on the plans.",
		tier = "gold",
		progress = function(profile: any): number
			local reached, total = countEndingsByGrade(profile, "secret", story)
			return if total == 0 then 0 else reached / total
		end,
		check = function(profile: any): boolean
			local reached, total = countEndingsByGrade(profile, "secret", story)
			return total > 0 and reached == total
		end,
	})

	add({
		id = "all_endings",
		name = "The Whole Story",
		desc = "Reach all endings.",
		tier = "platinum",
		progress = function(profile: any): number
			local endings = endingsOf(story)
			local total = #endings
			local reached = 0
			for _, node in ipairs(endings) do
				if profile.endings[node.ending] then
					reached += 1
				end
			end
			return if total == 0 then 0 else reached / total
		end,
		check = function(profile: any): boolean
			for _, node in ipairs(endingsOf(story)) do
				if not profile.endings[node.ending] then
					return false
				end
			end
			return true
		end,
	})

	add({
		id = "night_shift",
		name = "Night Shift",
		desc = "Finish twenty-five runs. The night is long.",
		tier = "silver",
		progress = function(profile: any): number
			return math.clamp(profile.stats.runs / 25, 0, 1)
		end,
		check = function(profile: any): boolean
			return profile.stats.runs >= 25
		end,
	})

	add({
		id = "social",
		name = "Community Outreach",
		desc = "Befriend a guard, a constable and the enemy in the same save file.",
		hint = "Three different people. Three different runs is fine.",
		tier = "gold",
		progress = function(profile: any): number
			local found = 0
			if profile.flagsSeen.marloweFriend then found += 1 end
			if profile.flagsSeen.davisFriend then found += 1 end
			if profile.flagsSeen.vanceRespect then found += 1 end
			return found / 3
		end,
		check = function(profile: any): boolean
			return profile.flagsSeen.marloweFriend == true
				and profile.flagsSeen.davisFriend == true
				and profile.flagsSeen.vanceRespect == true
		end,
	})

	-- Tiers must be one of the four known values; catch typos immediately.
	for _, entry in ipairs(list) do
		if entry.tier ~= "bronze" and entry.tier ~= "silver" and entry.tier ~= "gold" and entry.tier ~= "platinum" and entry.tier ~= "joke" then
			error(string.format("achievement %s has bad tier %q", entry.id, tostring(entry.tier)), 0)
		end
	end

	return list
end

--[[
	Evaluates every achievement against the profile plus the run that just
	finished. Returns the ids that are *newly* unlocked (already-unlocked ones
	are not repeated), and mutates nothing — the caller applies them via
	Save.recordAchievements so persistence stays in one place.

	`list` may be the array from `build`, or a story's node data (the browser
	bridge sends plain data, so the catalogue is rebuilt there). Accepting both
	keeps the rule in one place instead of duplicating it in the host.
]]
-- Normalises every accepted input into a real catalogue:
--   * the Story module (Roblox, tests)   -> build
--   * an already-built catalogue         -> as-is
--   * plain node data (browser bridge)   -> build
-- Needed because a bridge can hand over data but never closures.
local function asCatalogue(list: any): { any }
	if type(list) == "table" and list[1] ~= nil and type(list[1].check) == "function" then
		return list
	end
	if type(list) == "table" and type(list.endingList) == "function" then
		return Achievements.build(list)
	end
	return Achievements.build(list or { nodes = {} })
end

function Achievements.evaluate(list: any, profile: any, run: any): { string }
	-- Accept the Story module, a built catalogue, or plain node data. Rebuilding
	-- from anything but a catalogue keeps some callers working, but a catalogue
	-- must be passed through untouched or the meta awards lose their rules.
	local catalogue: { any } = asCatalogue(list)
	local unlocked = {}
	for _, entry in ipairs(catalogue) do
		if not profile.achievements[entry.id] then
			local ok, result = pcall(entry.check, profile, run)
			if ok and result then
				table.insert(unlocked, entry.id)
			end
		end
	end
	return unlocked
end

--[[
	Plain-data view of a catalogue, for hosts that cannot receive closures (the
	browser bridge drops functions). Everything a gallery needs is here; the
	`check`/`progress` rules stay Lua-side and are reached via `progressOf`.
]]
function Achievements.preview(list: any): { any }
	local rows = {}
	for _, entry in ipairs(asCatalogue(list)) do
		table.insert(rows, {
			id = entry.id,
			name = entry.name,
			desc = entry.desc,
			tier = entry.tier,
			kind = entry.kind,
			hidden = entry.hidden == true,
			hint = entry.hint,
			hasProgress = type(entry.progress) == "function",
		})
	end
	return rows
end

--[[
	Progress toward one award as 0..1, or nil when it has no progress meter.
]]
function Achievements.progressOf(list: any, id: string, profile: any): number?
	for _, entry in ipairs(asCatalogue(list)) do
		if entry.id == id then
			local progress = entry.progress
			if type(progress) ~= "function" then
				return nil
			end
			return (progress :: any)(profile)
		end
	end
	return nil
end

function Achievements.byId(list: { any }): { [string]: any }
	local index = {}
	for _, entry in ipairs(list) do
		index[entry.id] = entry
	end
	return index
end

return Achievements
