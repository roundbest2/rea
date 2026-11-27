--!nocheck
--[[
	Achievement rule tests. The interesting cases are the meta-achievements
	(all fails / all secrets / all endings), because they are computed from the
	profile rather than the single run, and the completionist ending, which is
	the only ending gated on state the story does not otherwise expose.
]]

local Spec = require("./Spec")
local Story = require("../src/shared/StickHeist/Story")
local Save = require("../src/shared/StickHeist/Save")
local Achievements = require("../src/shared/StickHeist/Achievements")

local describe, it, expect = Spec.describe, Spec.it, Spec.expect
local list = Achievements.build(Story)
local index = Achievements.byId(list)

local function makeRun(overrides)
	local run = {
		ending = "walkout",
		grade = "success",
		flags = {},
		items = {},
		fails = 0,
		steps = 12,
		loot = false,
		seconds = 120,
	}
	for key, value in pairs(overrides or {}) do
		run[key] = value
	end
	return run
end

local function profileWith(reached)
	local profile = Save.newProfile(0)
	for _, ending in ipairs(reached or {}) do
		profile.endings[ending] = true
	end
	return profile
end

describe("Achievements catalogue", function()
	it("has an achievement for every ending", function()
		for _, node in ipairs(Story.endingList()) do
			expect(index["ending_" .. node.ending] ~= nil).toBeTruthy()
		end
	end)

	it("has unique ids", function()
		local seen = {}
		for _, entry in ipairs(list) do
			expect(seen[entry.id]).toBeFalsy()
			seen[entry.id] = true
		end
	end)

	it("gives every achievement a name, description and tier", function()
		for _, entry in ipairs(list) do
			expect(type(entry.name) == "string" and entry.name ~= "").toBeTruthy()
			expect(type(entry.desc) == "string" and entry.desc ~= "").toBeTruthy()
			expect(type(entry.tier) == "string").toBeTruthy()
			expect(type(entry.check) == "function").toBeTruthy()
		end
	end)

	it("hides secret-ending achievements and shows a hint on meta ones", function()
		for _, node in ipairs(Story.endingList()) do
			local entry = index["ending_" .. node.ending]
			if node.grade == "secret" then
				expect(entry.hidden).toBe(true)
			end
		end
		expect(index.all_fails.hint ~= nil).toBeTruthy()
		expect(index.all_endings.progress ~= nil).toBeTruthy()
	end)

	it("never checks a single-run achievement against the wrong ending", function()
		-- A run that finishes "walkout" must not unlock the "pike" achievement.
		local profile = Save.newProfile(0)
		local unlocked = Achievements.evaluate(list, profile, makeRun({ ending = "walkout" }))
		expect(#unlocked).toBeGreaterThan(0)
		local sawWalkout = false
		for _, id in ipairs(unlocked) do
			expect(id == "ending_pike").toBeFalsy()
			if id == "ending_walkout" then
				sawWalkout = true
			end
		end
		expect(sawWalkout).toBeTruthy()
	end)
end)

describe("Achievements evaluation", function()
	it("unlocks first_night on any completed run", function()
		local profile = Save.newProfile(0)
		local unlocked = Achievements.evaluate(list, profile, makeRun({ ending = "tackled", grade = "fail" }))
		local found = false
		for _, id in ipairs(unlocked) do
			if id == "first_night" then
				found = true
			end
		end
		expect(found).toBeTruthy()
	end)

	it("unlocks ghost only for a flawless success", function()
		local profile = Save.newProfile(0)
		local unlocked = Achievements.evaluate(list, profile, makeRun({ fails = 0, grade = "success" }))
		local found = false
		for _, id in ipairs(unlocked) do
			if id == "ghost" then found = true end
		end
		expect(found).toBeTruthy()

		local messy = Achievements.evaluate(list, Save.newProfile(0), makeRun({ fails = 2 }))
		for _, id in ipairs(messy) do
			expect(id == "ghost").toBeFalsy()
		end
	end)

	it("unlocks meta achievements only when every member is reached", function()
		local fails, secrets = {}, {}
		for _, node in ipairs(Story.endingList()) do
			if node.grade == "fail" then table.insert(fails, node.ending) end
			if node.grade == "secret" then table.insert(secrets, node.ending) end
		end

		local partial = profileWith({ fails[1] })
		local unlocked = Achievements.evaluate(list, partial, makeRun({ ending = fails[1], grade = "fail" }))
		for _, id in ipairs(unlocked) do
			expect(id == "all_fails").toBeFalsy()
		end

		local complete = profileWith(fails)
		unlocked = Achievements.evaluate(list, complete, makeRun({ ending = fails[1], grade = "fail" }))
		local found = false
		for _, id in ipairs(unlocked) do
			if id == "all_fails" then found = true end
		end
		expect(found).toBeTruthy()

		local all = profileWith(secrets)
		unlocked = Achievements.evaluate(list, all, makeRun({ ending = secrets[1], grade = "secret" }))
		found = false
		for _, id in ipairs(unlocked) do
			if id == "all_secrets" then found = true end
		end
		expect(found).toBeTruthy()
	end)

	it("reports progress for meta achievements", function()
		local fails = {}
		for _, node in ipairs(Story.endingList()) do
			if node.grade == "fail" then table.insert(fails, node.ending) end
		end
		local profile = profileWith({ fails[1], fails[2] })
		expect(index.all_fails.progress(profile)).toBeNear(2 / #fails)
	end)

	it("unlocks all_endings only at 100%", function()
		local everyEnding = {}
		for _, node in ipairs(Story.endingList()) do
			table.insert(everyEnding, node.ending)
		end
		local complete = profileWith(everyEnding)
		local unlocked = Achievements.evaluate(list, complete, makeRun({ ending = "walkout" }))
		local found = false
		for _, id in ipairs(unlocked) do
			if id == "all_endings" then found = true end
		end
		expect(found).toBeTruthy()

		table.remove(everyEnding)
		local nearly = profileWith(everyEnding)
		unlocked = Achievements.evaluate(list, nearly, makeRun({ ending = "walkout" }))
		for _, id in ipairs(unlocked) do
			expect(id == "all_endings").toBeFalsy()
		end
	end)

	it("never re-unlocks something already unlocked", function()
		local profile = Save.newProfile(0)
		local first = Achievements.evaluate(list, profile, makeRun({}))
		expect(#first).toBeGreaterThan(0)
		Save.recordAchievements(profile, first, 100)
		local second = Achievements.evaluate(list, profile, makeRun({}))
		for _, id in ipairs(second) do
			expect(profile.achievements[id] == nil).toBeTruthy()
		end
	end)

	it("survives a check that throws instead of taking the server down", function()
		local broken = {
			{ id = "bad", name = "Bad", desc = "Bad", tier = "bronze", check = function()
				error("boom")
			end },
		}
		local unlocked = Achievements.evaluate(broken, Save.newProfile(0), makeRun({}))
		expect(#unlocked).toBe(0)
	end)

	it("unlocks social only when all three friendships were seen across runs", function()
		local profile = Save.newProfile(0)
		profile.flagsSeen.marloweFriend = true
		local unlocked = Achievements.evaluate(list, profile, makeRun({}))
		for _, id in ipairs(unlocked) do
			expect(id == "social").toBeFalsy()
		end
		profile.flagsSeen.davisFriend = true
		profile.flagsSeen.vanceRespect = true
		unlocked = Achievements.evaluate(list, profile, makeRun({}))
		local found = false
		for _, id in ipairs(unlocked) do
			if id == "social" then found = true end
		end
		expect(found).toBeTruthy()
	end)
end)

return true
