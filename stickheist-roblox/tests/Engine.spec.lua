--!nocheck
--[[
	Engine tests. These cover the *rules*, not the content: requirement checks,
	negation, locked secrets, fail beats, retries and the summary that feeds the
	save file. A bug here is a client being able to skip the vault.
]]

local Spec = require("./Spec")
local Story = require("../src/shared/StickHeist/Story")
local Engine = require("../src/shared/StickHeist/Engine")

local describe, it, expect = Spec.describe, Spec.it, Spec.expect

-- A tiny two-scene story fixture so rule tests don't depend on real content.
local function fixture()
	local nodes = {}
	local list = {
		{ id = "a", kind = "scene", text = { "a" }, choices = {
			{ label = "take lamp", to = "b", give = { "lamp", "flag.lit" } },
			{ label = "secret", to = "end_secret", need = { "lamp" }, hidden = true },
			{ label = "negated", to = "end_neg", need = { "!lamp" } },
			{ label = "die", to = "b", failText = "you died" },
		} },
		{ id = "b", kind = "scene", text = { "b" }, choices = {
			{ label = "finish", to = "end_ok" },
			{ label = "both", to = "end_ok", needAny = { "nope", "lamp" } },
		} },
		{ id = "end_ok", kind = "ending", ending = "ok", name = "OK", grade = "success", text = { "ok" } },
		{ id = "end_secret", kind = "ending", ending = "secret", name = "Secret", grade = "secret", text = { "s" } },
		{ id = "end_neg", kind = "ending", ending = "neg", name = "Neg", grade = "joke", text = { "n" } },
	}
	for _, node in ipairs(list) do
		nodes[node.id] = node
	end
	return {
		start = "a",
		initialItems = {},
		get = function(id)
			return nodes[id]
		end,
		endingList = function()
			return { list[3], list[4], list[5] }
		end,
	}
end

describe("Engine.newRun", function()
	it("starts at the story start with its initial items", function()
		local run = Engine.newRun(Story, 1000)
		expect(run.nodeId).toBe(Story.start)
		expect(run.items.pike).toBe(true)
		expect(run.steps).toBe(0)
		expect(run.finished).toBe(false)
		expect(run.startedAt).toBe(1000)
	end)
end)

describe("Engine.meets", function()
	it("handles need, needAny and negation", function()
		local story = fixture()
		local run = Engine.newRun(story, 0)
		expect(Engine.meets(run, story.get("a").choices[1])).toBe(true)  -- no reqs
		expect(Engine.meets(run, story.get("a").choices[2])).toBe(false) -- needs lamp
		expect(Engine.meets(run, story.get("a").choices[3])).toBe(true)  -- needs !lamp
		run.items.lamp = true
		expect(Engine.meets(run, story.get("a").choices[2])).toBe(true)
		expect(Engine.meets(run, story.get("a").choices[3])).toBe(false)
		expect(Engine.meets(run, story.get("b").choices[2])).toBe(true)  -- needAny
	end)

	it("treats flags and items in the same namespace rules", function()
		local story = fixture()
		local run = Engine.newRun(story, 0)
		-- flag.lit is granted alongside the lamp; the flag is stored bare.
		expect(Engine.meets(run, { need = { "flag.lit" } })).toBe(false)
		Engine.choose(story, run, 1)
		expect(run.flags.lit).toBe(true)
		expect(Engine.meets(run, { need = { "flag.lit" } })).toBe(true)
		expect(Engine.meets(run, { need = { "!flag.lit" } })).toBe(false)
	end)
end)

describe("Engine.choices", function()
	it("hides locked secret choices but keeps row positions", function()
		local story = fixture()
		local run = Engine.newRun(story, 0)
		local view = Engine.choices(story, run)
		expect(#view).toBe(4)
		expect(view[2].visible).toBe(false)
		expect(view[2].secret).toBe(true)
		expect(view[2].label).toBe(nil) -- label is withheld while locked
		expect(view[1].visible).toBe(true)
		expect(view[3].enabled).toBe(true)
	end)

	it("shows a note on a locked but visible choice", function()
		local story = fixture()
		story.get("a").choices[2].hidden = false
		story.get("a").choices[2].note = "needs a lamp"
		local run = Engine.newRun(story, 0)
		local view = Engine.choices(story, run)
		expect(view[2].visible).toBe(true)
		expect(view[2].enabled).toBe(false)
		expect(view[2].note).toBe("needs a lamp")
	end)
end)

describe("Engine.choose", function()
	it("grants items and flags and moves the run", function()
		local story = fixture()
		local run = Engine.newRun(story, 0)
		local result = Engine.choose(story, run, 1)
		expect(result.ok).toBe(true)
		expect(run.nodeId).toBe("b")
		expect(run.items.lamp).toBe(true)
		expect(run.flags.lit).toBe(true)
		expect(run.steps).toBe(1)
		expect(#run.history).toBe(2)
	end)

	it("refuses locked choices and unknown indexes without changing state", function()
		local story = fixture()
		local run = Engine.newRun(story, 0)
		expect(Engine.choose(story, run, 2).reason).toBe("requirement_not_met")
		expect(Engine.choose(story, run, 99).reason).toBe("no_such_choice")
		expect(Engine.choose(story, run, "zero").reason).toBe("bad_index")
		expect(Engine.choose(story, run, 1.5).reason).toBe("bad_index")
		expect(run.steps).toBe(0)
		expect(run.nodeId).toBe("a")
	end)

	it("does not advance on a fail beat but counts the failure", function()
		local story = fixture()
		local run = Engine.newRun(story, 0)
		local result = Engine.choose(story, run, 4)
		expect(result.ok).toBe(true)
		expect(result.died).toBe(true)
		expect(result.failText).toBe("you died")
		expect(run.nodeId).toBe("a")
		expect(run.fails).toBe(1)
	end)

	it("finishes the run at an ending and refuses further choices", function()
		local story = fixture()
		local run = Engine.newRun(story, 0)
		Engine.choose(story, run, 3) -- negated -> end_neg
		expect(run.finished).toBe(true)
		expect(run.ending).toBe("neg")
		expect(run.grade).toBe("joke")
		expect(Engine.choose(story, run, 1).reason).toBe("run_finished")
	end)

	it("guards against a payload that tries to walk the step counter forever", function()
		local story = fixture()
		local run = Engine.newRun(story, 0)
		run.steps = Engine.MAX_STEPS
		expect(Engine.choose(story, run, 1).reason).toBe("step_limit")
	end)
end)

describe("Engine.retry", function()
	it("returns to the checkpoint and keeps the failure count", function()
		local story = fixture()
		local run = Engine.newRun(story, 0)
		Engine.choose(story, run, 1)  -- move to b, so the checkpoint is b
		run.nodeId = "a"
		local failBeat = Engine.choose(story, run, 4)
		expect(failBeat.died).toBe(true)
		expect(run.fails).toBe(1)
		expect(Engine.retry(run)).toBe(true)
		expect(run.nodeId).toBe("b")
		expect(run.fails).toBe(1)
	end)

	it("refuses to retry a finished run or a run with no failures", function()
		local story = fixture()
		local run = Engine.newRun(story, 0)
		expect(Engine.retry(run)).toBe(false)
		run.finished = true
		run.fails = 1
		expect(Engine.retry(run)).toBe(false)
	end)
end)

describe("Engine.summary", function()
	it("reports grade, loot, failures and elapsed seconds", function()
		local story = fixture()
		local run = Engine.newRun(story, 100)
		run.items.loot = true
		Engine.choose(story, run, 1)
		Engine.choose(story, run, 1)
		local summary = Engine.summary(story, run, 160)
		expect(summary.ending).toBe("ok")
		expect(summary.grade).toBe("success")
		expect(summary.loot).toBe(true)
		expect(summary.seconds).toBe(60)
		expect(summary.fails).toBe(0)
		expect(summary.steps).toBe(2)
	end)

	it("never reports negative elapsed time", function()
		local story = fixture()
		local run = Engine.newRun(story, 500)
		local summary = Engine.summary(story, run, 100)
		expect(summary.seconds).toBe(0)
	end)
end)

return true
