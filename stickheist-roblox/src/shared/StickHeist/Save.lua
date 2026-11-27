--!strict
--[[
	Save
	====

	The save schema and every rule for changing it. Still pure: this module never
	touches `DataStoreService`, it just returns plain tables that the server
	persists. That keeps the tricky parts (migration, clamping, merges) testable
	in the CLI and makes the server code a thin shell around it.

	PROFILE SHAPE
	-------------
	  version       number
	  endings       {[endingId]: true}          -- every ending ever reached
	  achievements  {[achievementId]: number}   -- unlock timestamp (os.time)
	  flagsSeen     {[flagName]: true}          -- flags seen across all runs
	  itemsSeen     {[itemName]: true}
	  runs          {RunRecord}                 -- last N runs, newest first
	  stats         {
	                  runs, deaths, endingsFound,
	                  firstPlayed, lastPlayed, secondsPlayed
	                }
	  settings      { muted: boolean, textSpeed: number, reducedMotion: boolean }

	MIGRATION
	---------
	`Save.migrate` accepts any table (including malformed DataStore data) and
	returns a profile that is guaranteed to satisfy the schema. Unknown fields
	are dropped, numbers are clamped, and missing fields are filled in. It never
	throws; a corrupt save becomes a fresh save plus a `recovered` flag, which is
	better than locking a player out of their account.
]]

local Save = {}

Save.VERSION = 2
Save.MAX_RUN_HISTORY = 25

-- How many seconds of play a run record keeps, and how many runs count toward
-- "secondsPlayed". Keeps the profile small enough for a DataStore write.
Save.MAX_SECONDS_PER_RUN = 60 * 60

function Save.newProfile(now: number?): any
	local stamp = now or 0
	return {
		version = Save.VERSION,
		endings = {},
		achievements = {},
		flagsSeen = {},
		itemsSeen = {},
		runs = {},
		stats = {
			runs = 0,
			deaths = 0,
			endingsFound = 0,
			firstPlayed = stamp,
			lastPlayed = stamp,
			secondsPlayed = 0,
		},
		settings = {
			muted = false,
			textSpeed = 1,
			reducedMotion = false,
		},
		recovered = false,
	}
end

local function isTable(value: any): boolean
	return type(value) == "table"
end

local function clampNumber(value: any, min: number, max: number, fallback: number): number
	if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		return fallback
	end
	return math.clamp(value, min, max)
end

-- Strictly `true` only. A corrupted entry like `walkout = {}` or
-- `walkout = "yes"` must not be turned into progress the player never earned.
local function copyBoolMap(source: any): { [string]: boolean }
	local out = {}
	if not isTable(source) then
		return out
	end
	for key, value in pairs(source) do
		if type(key) == "string" and value == true then
			out[key] = true
		end
	end
	return out
end

--[[
	Coerces anything into a valid profile. `now` is injected so tests are
	deterministic (this module never calls os.time itself).
]]
function Save.migrate(raw: any, now: number?): any
	local profile = Save.newProfile(now)
	if not isTable(raw) then
		return profile
	end

	local corrupted = false

	profile.endings = copyBoolMap(raw.endings)
	profile.flagsSeen = copyBoolMap(raw.flagsSeen)
	profile.itemsSeen = copyBoolMap(raw.itemsSeen)

	if isTable(raw.achievements) then
		for key, value in pairs(raw.achievements) do
			if type(key) == "string" then
				if type(value) == "number" and value > 0 then
					profile.achievements[key] = math.floor(value)
				elseif value == true then
					profile.achievements[key] = 0
				end
			end
		end
	end

	if isTable(raw.stats) then
		profile.stats.runs = math.floor(clampNumber(raw.stats.runs, 0, 1e9, 0))
		profile.stats.deaths = math.floor(clampNumber(raw.stats.deaths, 0, 1e9, 0))
		profile.stats.endingsFound = math.floor(clampNumber(raw.stats.endingsFound, 0, 1e4, 0))
		profile.stats.secondsPlayed = math.floor(clampNumber(raw.stats.secondsPlayed, 0, 1e12, 0))
		profile.stats.firstPlayed = math.floor(clampNumber(raw.stats.firstPlayed, 0, 1e12, now or 0))
		profile.stats.lastPlayed = math.floor(clampNumber(raw.stats.lastPlayed, 0, 1e12, now or 0))
	end

	if isTable(raw.settings) then
		profile.settings.muted = raw.settings.muted == true
		profile.settings.reducedMotion = raw.settings.reducedMotion == true
		profile.settings.textSpeed = clampNumber(raw.settings.textSpeed, 0.25, 4, 1)
	end

	-- Last-played can never run backwards past first-played.
	if profile.stats.lastPlayed < profile.stats.firstPlayed then
		profile.stats.lastPlayed = profile.stats.firstPlayed
	end

	if isTable(raw.runs) then
		for index, record in ipairs(raw.runs) do
			if index > Save.MAX_RUN_HISTORY then
				break
			end
			if isTable(record) and type(record.ending) == "string" then
				table.insert(profile.runs, {
					ending = record.ending,
					grade = if type(record.grade) == "string" then record.grade else "fail",
					when = math.floor(clampNumber(record.when, 0, 1e12, now or 0)),
					seconds = math.floor(clampNumber(record.seconds, 0, Save.MAX_SECONDS_PER_RUN, 0)),
					steps = math.floor(clampNumber(record.steps, 0, 1000, 0)),
				})
			elseif record ~= nil then
				corrupted = true
			end
		end
	elseif raw.runs ~= nil then
		corrupted = true
	end

	-- Derived counts are recomputed rather than trusted.
	local endingsFound = 0
	for _ in pairs(profile.endings) do
		endingsFound += 1
	end
	profile.stats.endingsFound = endingsFound

	profile.version = Save.VERSION
	profile.recovered = corrupted
	return profile
end

--[[
	Records the result of one finished run.

	Returns (profile, newlyReachedEnding, isNewBest) where `newlyReachedEnding`
	is true the first time this ending is ever seen, so the UI can show a
	"NEW ENDING" stamp.
]]
function Save.recordRun(profile: any, result: any, now: number): (any, boolean, boolean)
	local ending = tostring(result.ending or "unknown")
	local grade = tostring(result.grade or "fail")
	local seconds = math.floor(clampNumber(result.seconds, 0, Save.MAX_SECONDS_PER_RUN, 0))
	local steps = math.floor(clampNumber(result.steps, 0, 1000, 0))

	local stats: any = profile.stats
	local isNew = profile.endings[ending] ~= true
	profile.endings[ending] = true

	local isFail = grade == "fail"
	stats.runs += 1
	if isFail then
		stats.deaths += 1
	end
	stats.secondsPlayed += seconds
	stats.lastPlayed = math.max(stats.lastPlayed, now)
	if stats.firstPlayed == 0 then
		stats.firstPlayed = now
	end

	if isTable(result.flags) then
		for _, flag in ipairs(result.flags) do
			local name = tostring(flag)
			if string.sub(name, 1, 5) == "flag." then
				name = string.sub(name, 6)
			end
			profile.flagsSeen[name] = true
		end
	end
	if isTable(result.items) then
		for _, item in ipairs(result.items) do
			profile.itemsSeen[tostring(item)] = true
		end
	end

	table.insert(profile.runs, 1, {
		ending = ending,
		grade = grade,
		when = now,
		seconds = seconds,
		steps = steps,
	})
	while #profile.runs > Save.MAX_RUN_HISTORY do
		table.remove(profile.runs)
	end

	local endingsFound = 0
	for _ in pairs(profile.endings) do
		endingsFound += 1
	end
	profile.stats.endingsFound = endingsFound

	return profile, isNew, isFail
end

--[[
	Applies newly unlocked achievement ids, stamping each with a time. Already
	unlocked achievements keep their original timestamp.
]]
function Save.recordAchievements(profile: any, ids: { string }, now: number): number
	local added = 0
	for _, id in ipairs(ids) do
		if profile.achievements[id] == nil then
			profile.achievements[id] = now
			added += 1
		end
	end
	return added
end

local function requireSibling(name: string): any
	-- Roblox: siblings are children of the shared folder.
	local okScript, scriptRef = pcall(function()
		return script
	end)
	if okScript and scriptRef ~= nil and scriptRef.Parent ~= nil then
		local child = scriptRef.Parent:FindFirstChild(name)
		if child then
			return require(child)
		end
	end
	-- Plain Lua (browser bridge / tests): `require` is the host-provided shim.
	local ok, module = pcall(require, name)
	if ok then
		return module
	end
	return nil
end

--[[
	Finishes a run end to end: records it, evaluates achievements against the
	updated profile, applies the unlocks, and returns the new profile.

	This exists because some hosts (the browser build) cannot keep a mutable Lua
	table across their boundary — a profile mutated in place would be lost on the
	way back. One call in, one profile out is the only shape that survives that.

	    local result = Save.completeRun(profile, runSummary, { nodes = nodes }, now)
	    profile = result.profile

	`achievements` may be a story's node data (as above) or a prebuilt list.
]]
function Save.completeRun(
	profile: any,
	runSummary: any,
	story: any,
	now: number,
	achievements: { any }?,
	achievementsModule: any?
): any
	-- Prefer a prebuilt list when the host passes one (bridges cannot send the
	-- catalogue's closures, but they can send the story data it is built from).
	-- The caller can also hand in the module directly: the engine runs inside
	-- the CLI, where `require` names cannot be resolved from here.
	local Achievements = achievementsModule or requireSibling("Achievements")
	if achievements == nil and Achievements == nil then
		error("Save.completeRun needs the Achievements module or a prebuilt list", 0)
	end
	local updated, isNewEnding = Save.recordRun(profile, runSummary, now)

	local unlocked = {}
	if Achievements ~= nil then
		local catalogue = achievements
		if catalogue == nil then
			catalogue = Achievements.build(story)
		end
		unlocked = Achievements.evaluate(catalogue, updated, runSummary)
	end
	local added = Save.recordAchievements(updated, unlocked, now)

	return {
		profile = updated,
		unlocked = unlocked,
		added = added,
		isNewEnding = isNewEnding,
	}
end

-- [[Host helper]] Variant of recordAchievements that returns the updated
-- profile, for bridges where in-place mutation does not survive the trip.
function Save.recordAchievementsProfile(profile: any, ids: { string }, now: number): any
	Save.recordAchievements(profile, ids, now)
	return profile
end

--[[
	Cheap structural check used before writing to a DataStore: if this returns
	false the profile should not be persisted and the write should be skipped
	rather than overwriting a good save with junk.
]]
function Save.isValid(profile: any): boolean
	if not isTable(profile) then
		return false
	end
	if type(profile.version) ~= "number" or profile.version ~= Save.VERSION then
		return false
	end
	if not isTable(profile.endings) or not isTable(profile.achievements) then
		return false
	end
	if not isTable(profile.stats) or not isTable(profile.runs) then
		return false
	end
	for key, value in pairs(profile.endings) do
		if type(key) ~= "string" or type(value) ~= "boolean" then
			return false
		end
	end
	for key, value in pairs(profile.achievements) do
		if type(key) ~= "string" or type(value) ~= "number" then
			return false
		end
	end
	if #profile.runs > Save.MAX_RUN_HISTORY then
		return false
	end
	return true
end

--[[
	A compact summary for the game's "endings" screen.
	`story` is the Story module; passing it in keeps this module dependency-free.
]]
-- Mirrors Achievements.endingsOf: accepts a story object, plain node data, or a
-- bare array of ending records (what a bridge returns for a story's node map).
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
	if type(story) == "table" and type(story.endingList) == "function" then
		local listed = story.endingList
		return (listed :: any)()
	end
	if type(story) == "table" and kindOf(story[1]) ~= nil then
		local list = {}
		for _, node in ipairs(story) do
			if kindOf(node) == "ending" then
				table.insert(list, node)
			end
		end
		return list
	end
	local nodes = (type(story) == "table" and story.nodes) or story
	local list = {}
	for _, node in pairs(nodes) do
		if type(node) == "table" and kindOf(node) == "ending" then
			table.insert(list, node)
		end
	end
	table.sort(list, function(a: any, b: any)
		return tostring(a.ending) < tostring(b.ending)
	end)
	return list
end

--[[
	`achievements` is either a built catalogue or a count.

	A count is accepted because the browser bridge cannot carry the catalogue's
	closures; passing `#catalogue` is enough for a summary and means the totals
	never silently read zero.
]]
function Save.summary(profile: any, story: any, achievements: any): any
	local achievementTotal = 0
	if type(achievements) == "number" then
		achievementTotal = achievements
	elseif type(achievements) == "table" then
		achievementTotal = #achievements
	end

	local endings = endingsOf(story)
	local totalEndings = #endings
	local found = 0
	local byGrade: { [string]: { number } } = {
		success = { 0, 0 },
		fail = { 0, 0 },
		secret = { 0, 0 },
		joke = { 0, 0 },
	}
	for _, node in ipairs(endings) do
		local bucket = byGrade[node.grade]
		if bucket then
			bucket[2] += 1
			if profile.endings[node.ending] then
				bucket[1] += 1
				found += 1
			end
		end
	end

	local unlocked = 0
	for _ in pairs(profile.achievements) do
		unlocked += 1
	end

	return {
		endingsFound = found,
		endingsTotal = totalEndings,
		percent = if totalEndings == 0 then 0 else found / totalEndings,
		byGrade = byGrade,
		achievementsUnlocked = unlocked,
		achievementsTotal = achievementTotal,
		runs = profile.stats.runs,
		deaths = profile.stats.deaths,
	}
end

return Save
