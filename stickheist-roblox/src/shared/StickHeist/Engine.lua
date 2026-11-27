--!strict
--[[
	Engine
	======

	The authoritative run state machine: where you are, what you're carrying,
	which choices are legal, and what happens when you pick one.

	This is pure and Roblox-free on purpose. The server calls it (so a client
	can never skip a scene or invent an item) and the test suite calls it (so the
	actual rules of the game are covered, not just the story data).

	STATE SHAPE
	-----------
	  nodeId    string
	  items     {[string]: true}    -- inventory
	  flags     {[string]: true}    -- story flags, without the "flag." prefix
	  history   {string}            -- node ids visited, oldest first
	  fails     number              -- deaths/retries this run
	  steps     number              -- choices taken this run
	  startedAt number
	  finished  boolean
	  ending    string?             -- ending id once finished
	  grade     string?
	  checkpoint string             -- node to restart from after a failure

	The held-set used by the story's requirement syntax is `items` plus
	`flags` presented as "flag.<name>", which is exactly what `Engine.meets`
	understands.
]]

local Engine = {}

Engine.MAX_STEPS = 200 -- a run can never be longer than this; also a loop guard

type Choice = { [string]: any }
type Run = { [string]: any }

local function splitRequirement(req: string): (boolean, string)
	if string.sub(req, 1, 1) == "!" then
		return true, string.sub(req, 2)
	end
	return false, req
end

local function isHeld(run: any, key: string): boolean
	if string.sub(key, 1, 5) == "flag." then
		return run.flags[string.sub(key, 6)] == true
	end
	return run.items[key] == true
end

--[[
	True if the run satisfies a requirement list. Handles both `need` (all) and
	`needAny` (at least one), plus the "!" negation prefix.
]]
function Engine.meets(run: Run, choice: Choice): boolean
	if choice.need then
		for _, req in ipairs(choice.need :: { string }) do
			local negated, key = splitRequirement(req)
			if negated == isHeld(run, key) then
				return false
			end
		end
	end
	if choice.needAny then
		local any = false
		for _, req in ipairs(choice.needAny :: { string }) do
			local negated, key = splitRequirement(req)
			if negated ~= isHeld(run, key) then
				any = true
				break
			end
		end
		if not any then
			return false
		end
	end
	return true
end

function Engine.newRun(story: any, now: number): any
	local items = {}
	for _, item in ipairs(story.initialItems or {}) do
		items[item] = true
	end
	return {
		nodeId = story.start,
		items = items,
		flags = {},
		history = { story.start },
		fails = 0,
		steps = 0,
		startedAt = now,
		finished = false,
		ending = nil,
		grade = nil,
		checkpoint = story.start,
	}
end

function Engine.node(story: any, run: any): any
	return story.get(run.nodeId)
end

--[[
	The choice list as the UI should render it: authored order preserved, with
	`enabled` and `visible` resolved. Hidden-but-locked choices (secrets) are
	returned with `visible = false` so the client can render the right number of
	rows without ever revealing the label.
]]
function Engine.choices(story: any, run: any): { any }
	local node = Engine.node(story, run)
	if node == nil or node.kind ~= "scene" then
		return {}
	end

	local out = {}
	for index, choice in ipairs(node.choices :: { Choice }) do
		local allowed = Engine.meets(run, choice)
		local visible = (not choice.hidden) or allowed
		local entry: { [string]: any } = {
			index = index,
			enabled = allowed,
			visible = visible,
			secret = choice.hidden == true and not allowed,
		}
		-- Never leak the text of a locked secret row; the client only needs to
		-- know that *something* is there so the layout does not jump.
		if visible then
			entry.label = choice.label
			entry.note = if allowed then nil else choice.note
		end
		table.insert(out, entry)
	end
	return out
end

local function grant(run: any, choice: any)
	if choice.give then
		for _, entry in ipairs(choice.give :: { string }) do
			if string.sub(entry, 1, 5) == "flag." then
				run.flags[string.sub(entry, 6)] = true
			else
				run.items[entry] = true
			end
		end
	end
	if choice.take then
		for _, entry in ipairs(choice.take :: { string }) do
			if string.sub(entry, 1, 5) == "flag." then
				run.flags[string.sub(entry, 6)] = nil
			else
				run.items[entry] = nil
			end
		end
	end
end

--[[
	Picks a choice by its 1-based authored index.

	Returns a result table; it never throws, because this runs inside a remote
	handler and a malicious client can send anything.

	  ok      boolean
	  reason  string?    -- why it was rejected
	  node    table?     -- the node entered
	  died    boolean?   -- the choice's failText fired (a "fail" beat, not an ending)
	  ending  table?     -- the ending node, if the run finished
]]
function Engine.choose(story: any, run: any, index: any): any
	if run.finished then
		return { ok = false, reason = "run_finished" }
	end
	if type(index) ~= "number" or index ~= math.floor(index) then
		return { ok = false, reason = "bad_index" }
	end
	if run.steps >= Engine.MAX_STEPS then
		return { ok = false, reason = "step_limit" }
	end

	local node = Engine.node(story, run)
	if node == nil or node.kind ~= "scene" then
		return { ok = false, reason = "not_a_scene" }
	end

	local choice = node.choices[index]
	if choice == nil then
		return { ok = false, reason = "no_such_choice" }
	end
	if not Engine.meets(run, choice) then
		return { ok = false, reason = "requirement_not_met" }
	end

	run.steps += 1
	grant(run, choice)

	if choice.failText then
		-- A fail beat: the player dies, but the run continues from the
		-- checkpoint with the failure counted.
		run.fails += 1
		return {
			ok = true,
			died = true,
			failText = choice.failText,
			node = node,
		}
	end

	local target = story.get(choice.to)
	if target == nil then
		return { ok = false, reason = "story_broken" }
	end

	run.nodeId = target.id
	table.insert(run.history, target.id)

	if target.kind == "ending" then
		run.finished = true
		run.ending = target.ending
		run.grade = target.grade
		return { ok = true, node = target, ending = target }
	end

	run.checkpoint = target.id
	return { ok = true, node = target }
end

--[[
	Restarts after a failure. Goes back to the last scene (the checkpoint) and
	keeps the fail count and inventory, so "all the endings" is still a grind but
	never a punishment.
]]
function Engine.retry(run: any): boolean
	if run.finished then
		return false
	end
	if run.fails == 0 then
		return false
	end
	run.nodeId = run.checkpoint
	table.insert(run.history, run.checkpoint)
	return true
end

--[[
	Ends the run with a failure ending (used when the server has to force-terminate
	a run, e.g. the player leaves and comes back to a stale session).
]]
function Engine.abort(story: any, run: any): any
	local node = story.get(run.nodeId)
	run.finished = true
	run.ending = "aborted"
	run.grade = "fail"
	return node
end

--[[
	The run summary consumed by Save.recordRun and the achievement engine.
]]
function Engine.summary(story: any, run: any, now: number): any
	local flags = {}
	for name in pairs(run.flags) do
		table.insert(flags, name)
	end
	local items = {}
	for name in pairs(run.items) do
		table.insert(items, name)
	end
	local grade = run.grade
	if grade == nil then
		local node = story.get(run.nodeId)
		grade = if node and node.grade then node.grade else "fail"
	end
	return {
		ending = run.ending or run.nodeId,
		grade = grade,
		flags = flags,
		items = items,
		fails = run.fails,
		steps = run.steps,
		loot = run.items.loot == true,
		seconds = math.max(0, now - run.startedAt),
	}
end

-- ---------------------------------------------------------------------------
-- Host registry
-- ---------------------------------------------------------------------------
--[[
	Some hosts (the browser build) cannot keep a Lua table across a bridge, so
	runs are stored in a module-level registry and addressed by an opaque handle.
	The Roblox server does not use these wrappers at all — it keeps its own
	session table — but they are exercised by the browser build and by the
	Engine tests, which is what keeps the browser honest.
]]
local registry: { [string]: any } = {}
local nextHandle = 0

-- Host wrappers that take only a handle (convenient across a WebAssembly
-- boundary, where passing the story table on every call is wasteful).
local function storyOf(handle: string): any
	local entry = registry[handle]
	if entry == nil then
		return nil
	end
	return entry.story
end

local function runOf(handle: string): any
	local entry = registry[handle]
	if entry == nil then
		return nil
	end
	return entry.run
end

function Engine.installRegistry()
	registry = {}
	nextHandle = 0
end

--[[
	Story adapters for hosts that cannot pass tables containing functions across
	a boundary (a WebAssembly bridge serialises values, so closures are lost).

	A host installs plain node data once:

	    local key = Engine.installStory({ start = "start", nodes = {...}, initialItems = {...} })
	    local handle = Engine.hostNewRun(key, { startedAt = now }, wantsCompletionist)

	Roblox never uses this: it hands the real Story module straight in.
]]
local storyRegistry: { [string]: any } = {}
local nextStoryKey = 0

function Engine.installStory(data: any): string
	nextStoryKey += 1
	local key = "story-" .. tostring(nextStoryKey)
	local nodes = data.nodes or data

	storyRegistry[key] = {
		start = data.start,
		initialItems = data.initialItems or {},
		get = function(id: string): any
			return nodes[id]
		end,
		endingList = function(): { any }
			local list = {}
			for _, node in pairs(nodes) do
				if type(node) == "table" and node.kind == "ending" then
					table.insert(list, node)
				end
			end
			table.sort(list, function(a: any, b: any)
				return a.ending < b.ending
			end)
			return list
		end,
	}
	return key
end

--[[
	Resolves whatever the host passed: a ready story object (Roblox, tests) or a
	key from `Engine.installStory`.
]]
local function storyAdapter(story: any): any
	if type(story) == "string" then
		local resolved = storyRegistry[story]
		if resolved == nil then
			error("unknown story key: " .. story, 0)
		end
		return resolved
	end
	return story
end

--[[
	Starts a run from an Engine.installStory key. This is the entry point for
	hosts that cannot pass tables with functions across their boundary.
]]
function Engine.storyFrom(key: string): any
	return storyAdapter(key)
end

function Engine.hostNewRunKey(storyKey: string, initialState: any, wantsCompletionist: boolean): string
	local adapted = storyAdapter(storyKey)
	return Engine.hostNewRun(adapted, initialState, wantsCompletionist)
end

function Engine.hostNewRun(story: any, initialState: any, wantsCompletionist: boolean): string
	nextHandle += 1
	local handle = "run-" .. tostring(nextHandle)
	local adapted = storyAdapter(story)
	local run = Engine.newRun(adapted, (initialState and initialState.startedAt) or os.time())
	if wantsCompletionist then
		run.flags.allOtherEndings = true
	end
	registry[handle] = { story = adapted, run = run }
	return handle
end

function Engine.hostGet(handle: string): any
	return runOf(handle)
end

function Engine.hostScene(handle: string): any
	local run = runOf(handle)
	if run == nil then
		return nil
	end
	return run.nodeId
end

function Engine.hostChoices(handle: string): { any }
	local story = storyOf(handle)
	local run = runOf(handle)
	if story == nil or run == nil then
		return {}
	end
	return Engine.choices(story, run)
end

function Engine.hostChoose(handle: string, index: any): any
	local story = storyOf(handle)
	local run = runOf(handle)
	if story == nil or run == nil then
		return { ok = false, reason = "no_run" }
	end
	return Engine.choose(story, run, index)
end

function Engine.hostRetry(handle: string): boolean
	local run = runOf(handle)
	if run == nil then
		return false
	end
	return Engine.retry(run)
end

function Engine.hostSummary(handle: string, now: number): any
	local story = storyOf(handle)
	local run = runOf(handle)
	if story == nil or run == nil then
		return nil
	end
	return Engine.summary(story, run, now)
end

function Engine.hostPretty(handle: string): any
	local run = runOf(handle)
	if run == nil then
		return nil
	end
	return {
		nodeId = run.nodeId,
		flags = run.flags,
		items = run.items,
		fails = run.fails,
		steps = run.steps,
		finished = run.finished,
		ending = run.ending,
		grade = run.grade,
		checkpoint = run.checkpoint,
	}
end

return Engine
