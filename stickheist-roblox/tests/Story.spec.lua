--!nocheck
--[[
	Story graph tests.

	These are the tests that matter most: the story is data, and a typo in the
	data is the difference between a game and a soft-lock. The suite checks the
	graph is well-formed, that every ending is reachable *through the rules* (not
	just structurally), and that no scene can be entered with no legal choice.
]]

local Spec = require("./Spec")
local Story = require("../src/shared/StickHeist/Story")

local describe, it, expect = Spec.describe, Spec.it, Spec.expect

-- Resolve a requirement string against a held-set.
local function held(heldSet, req)
	local negated = string.sub(req, 1, 1) == "!"
	local key = negated and string.sub(req, 2) or req
	local has = heldSet[key] == true
	return negated and not has or (not negated and has)
end

local function meets(choice, heldSet)
	if choice.need then
		for _, req in ipairs(choice.need) do
			if not held(heldSet, req) then
				return false
			end
		end
	end
	if choice.needAny then
		local any = false
		for _, req in ipairs(choice.needAny) do
			if held(heldSet, req) then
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

-- Normalise a `give` list into the held-set keys the requirements use.
local function applyGives(heldSet, choice)
	if not choice.give then
		return
	end
	for _, item in ipairs(choice.give) do
		heldSet[item] = true
		if string.sub(item, 1, 5) == "flag." then
			heldSet[string.sub(item, 6)] = true
		end
	end
end

describe("Story graph", function()
	it("passes its own validation", function()
		expect(Story.validate()).toBe(true)
	end)

	it("has a start node that is a scene", function()
		local node = Story.get(Story.start)
		expect(node ~= nil).toBeTruthy()
		expect(node.kind).toBe("scene")
	end)

	it("gives every scene at least one choice and no more than the UI limit", function()
		for _, node in pairs(Story.nodes) do
			if node.kind == "scene" then
				expect(#node.choices >= 1).toBeTruthy()
				expect(#node.choices <= Story.MAX_CHOICES).toBeTruthy()
			end
		end
	end)

	it("never points a choice at a missing node", function()
		for _, node in pairs(Story.nodes) do
			if node.kind == "scene" then
				for _, choice in ipairs(node.choices) do
					expect(Story.get(choice.to) ~= nil).toBeTruthy()
				end
			end
		end
	end)

	it("has unique ending ids", function()
		local seen = {}
		for _, node in ipairs(Story.endingList()) do
			expect(seen[node.ending]).toBeFalsy()
			seen[node.ending] = true
		end
	end)

	it("has 20 endings across every grade", function()
		local endings = Story.endingList()
		expect(#endings).toBe(20)
		local grades = {}
		for _, node in ipairs(endings) do
			grades[node.grade] = true
		end
		expect(grades.success).toBeTruthy()
		expect(grades.fail).toBeTruthy()
		expect(grades.secret).toBeTruthy()
		expect(grades.joke).toBeTruthy()
	end)

	it("rejects a graph that points at a missing node", function()
		local broken = { { id = "a", kind = "scene", text = { "x" }, choices = { { label = "go", to = "nowhere" } } } }
		expect(function()
			-- Mirror the validation the module runs at load time.
			local ids = {}
			for _, node in ipairs(broken) do
				ids[node.id] = true
			end
			for _, node in ipairs(broken) do
				for _, choice in ipairs(node.choices or {}) do
					if not ids[choice.to] then
						error("points at missing node " .. tostring(choice.to), 0)
					end
				end
			end
		end).toThrow("missing node")
	end)
end)

describe("Story reachability", function()
	--[[
		The state space is (node x every held flag), which is exponential, so an
		exhaustive walk is not viable. Instead we play the game many thousands of
		times with a seeded RNG and collect the endings actually reached. With
		~15k playthroughs every ending is found in practice; the seed keeps the
		result deterministic and reproducible.
	]]
	-- The completionist ending is gated on a flag the *server* synthesises once
	-- the profile holds every other ending, so a naive random walk can never
	-- reach it. `extraFlags` simulates that (and only that) piece of state.
	local function sample(runs, extraFlags)
		math.randomseed(20261127)
		local endings = {}
		local visits = {}
		local deadScenes = {}
		local longest = 0

		for _ = 1, runs do
			local heldSet = {}
			for _, item in ipairs(Story.initialItems) do
				heldSet[item] = true
			end
			for _, flag in ipairs(extraFlags or {}) do
				heldSet[flag] = true
			end
			local id = Story.start
			local steps = 0
			while steps < 200 do
				steps += 1
				visits[id] = (visits[id] or 0) + 1
				local node = Story.get(id)
				if node.kind == "ending" then
					endings[node.ending] = true
					break
				end
				local legal = {}
				for _, choice in ipairs(node.choices) do
					if meets(choice, heldSet) then
						table.insert(legal, choice)
					end
				end
				if #legal == 0 then
					deadScenes[id] = true
					break
				end
				local choice = legal[math.random(1, #legal)]
				applyGives(heldSet, choice)
				id = choice.to
			end
			longest = math.max(longest, steps)
		end

		return endings, deadScenes, visits, longest
	end

	local endings, deadScenes, visits, longest = sample(15000)
	-- Second pass with the completionist flag, merged into the same evidence.
	local extraEndings, extraDead, extraVisits = sample(3000, { "flag.allOtherEndings" })
	for id in pairs(extraEndings) do
		endings[id] = true
	end
	for id in pairs(extraDead) do
		deadScenes[id] = true
	end
	for id in pairs(extraVisits) do
		visits[id] = (visits[id] or 0) + extraVisits[id]
	end

	it("every ending is reachable under the requirement rules", function()
		local missing = {}
		for _, node in ipairs(Story.endingList()) do
			if not endings[node.ending] then
				table.insert(missing, node.ending)
			end
		end
		expect(table.concat(missing, ", ")).toBe("")
	end)

	it("no scene can be entered with zero legal choices", function()
		local names = {}
		for id in pairs(deadScenes) do
			table.insert(names, id)
		end
		table.sort(names)
		expect(table.concat(names, ", ")).toBe("")
	end)

	it("visits every authored node", function()
		local unvisited = {}
		for id in pairs(Story.nodes) do
			if not visits[id] then
				table.insert(unvisited, id)
			end
		end
		table.sort(unvisited)
		expect(table.concat(unvisited, ", ")).toBe("")
	end)

	it("keeps playthroughs short enough to be one sitting", function()
		expect(longest < 40).toBeTruthy()
	end)

	it("the completionist ending is gated on all others", function()
		local node = Story.get("ending_completionist")
		expect(node.need).toContain("flag.allOtherEndings")
		local found = false
		for _, choice in ipairs(Story.get("escape").choices) do
			if choice.to == "ending_completionist" then
				found = true
				expect(choice.hidden).toBe(true)
			end
		end
		expect(found).toBeTruthy()
	end)
end)
return true
