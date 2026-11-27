--!nocheck
--[[
	Save schema tests. Most of these are about *abuse*: DataStore entries get
	hand-edited, truncated, half-written and restored from old versions, and the
	game must never crash or lock a player out because of it.
]]

local Spec = require("./Spec")
local Story = require("../src/shared/StickHeist/Story")
local Save = require("../src/shared/StickHeist/Save")
local Achievements = require("../src/shared/StickHeist/Achievements")

local describe, it, expect = Spec.describe, Spec.it, Spec.expect

describe("Save.newProfile", function()
	it("produces a valid, empty profile", function()
		local profile = Save.newProfile(1000)
		expect(Save.isValid(profile)).toBe(true)
		expect(profile.stats.runs).toBe(0)
		expect(profile.stats.firstPlayed).toBe(1000)
		expect(profile.stats.lastPlayed).toBe(1000)
	end)
end)

describe("Save.migrate", function()
	it("repairs nil, string and number saves", function()
		for _, bad in ipairs({ nil, "corrupt", 42, true }) do
			local profile = Save.migrate(bad, 50)
			expect(Save.isValid(profile)).toBe(true)
		end
	end)

	it("drops unknown fields and coerces wrong types", function()
		local profile = Save.migrate({
			version = 1,
			endings = { walkout = true, tackled = "yes", pike = 1 },
			achievements = { first_night = true, ghost = "no", all_fails = 1234.9 },
			stats = { runs = "lots", deaths = -4, secondsPlayed = 12.7 },
			settings = { muted = "yes", textSpeed = 99 },
			somethingElse = { nested = true },
		}, 500)

		expect(Save.isValid(profile)).toBe(true)
		expect(profile.endings.walkout).toBe(true)
		expect(profile.endings.tackled).toBe(nil)
		expect(profile.endings.pike).toBe(nil)
		expect(profile.achievements.first_night).toBe(0)
		expect(profile.achievements.ghost).toBe(nil)
		expect(profile.achievements.all_fails).toBe(1234)
		expect(profile.stats.runs).toBe(0)
		expect(profile.stats.deaths).toBe(0)
		expect(profile.stats.secondsPlayed).toBe(12)
		expect(profile.settings.muted).toBe(false)
		expect(profile.settings.textSpeed).toBe(4)
		expect(profile.somethingElse).toBe(nil)
		expect(profile.version).toBe(Save.VERSION)
	end)

	it("recomputes endingsFound instead of trusting it", function()
		local profile = Save.migrate({
			endings = { a = true, b = true },
			stats = { endingsFound = 900 },
		}, 1)
		expect(profile.stats.endingsFound).toBe(2)
	end)

	it("flags a corrupt run history rather than losing the save", function()
		local profile = Save.migrate({ runs = { "not a table", { ending = "walkout" } } }, 1)
		expect(profile.recovered).toBe(true)
		expect(#profile.runs).toBe(1)
		expect(profile.runs[1].ending).toBe("walkout")
		expect(Save.isValid(profile)).toBe(true)
	end)

	it("truncates an oversized run history", function()
		local runs = {}
		for index = 1, 500 do
			runs[index] = { ending = "walkout", grade = "success", when = index, seconds = 10, steps = 3 }
		end
		local profile = Save.migrate({ runs = runs }, 1)
		expect(#profile.runs).toBe(Save.MAX_RUN_HISTORY)
	end)

	it("never lets lastPlayed go backwards past firstPlayed", function()
		local profile = Save.migrate({ stats = { firstPlayed = 900, lastPlayed = 10 } }, 1)
		expect(profile.stats.lastPlayed).toBe(900)
	end)

	it("is idempotent", function()
		local once = Save.migrate({ endings = { walkout = true }, stats = { runs = 3 } }, 10)
		local twice = Save.migrate(once, 10)
		expect(twice.stats.runs).toBe(once.stats.runs)
		expect(twice.endings.walkout).toBe(true)
		expect(Save.isValid(twice)).toBe(true)
	end)
end)

describe("Save.recordRun", function()
	it("reports a new ending exactly once", function()
		local profile = Save.newProfile(0)
		local _, isNew = Save.recordRun(profile, { ending = "walkout", grade = "success", seconds = 90, steps = 10 }, 100)
		expect(isNew).toBe(true)
		local _, isNewAgain = Save.recordRun(profile, { ending = "walkout", grade = "success", seconds = 80, steps = 9 }, 200)
		expect(isNewAgain).toBe(false)
		expect(profile.stats.runs).toBe(2)
		expect(profile.stats.endingsFound).toBe(1)
	end)

	it("counts failures as deaths", function()
		local profile = Save.newProfile(0)
		Save.recordRun(profile, { ending = "tackled", grade = "fail" }, 1)
		Save.recordRun(profile, { ending = "roof", grade = "fail" }, 2)
		Save.recordRun(profile, { ending = "walkout", grade = "success" }, 3)
		expect(profile.stats.deaths).toBe(2)
		expect(profile.stats.runs).toBe(3)
	end)

	it("accumulates seen flags and strips the flag prefix", function()
		local profile = Save.newProfile(0)
		Save.recordRun(profile, { ending = "walkout", grade = "success", flags = { "flag.drankTea", "vanceRespect" } }, 1)
		expect(profile.flagsSeen.drankTea).toBe(true)
		expect(profile.flagsSeen.vanceRespect).toBe(true)
		expect(profile.flagsSeen["flag.drankTea"]).toBe(nil)
	end)

	it("keeps newest runs first and caps history", function()
		local profile = Save.newProfile(0)
		for index = 1, Save.MAX_RUN_HISTORY + 5 do
			Save.recordRun(profile, { ending = "walkout", grade = "success", seconds = 1 }, index)
		end
		expect(#profile.runs).toBe(Save.MAX_RUN_HISTORY)
		expect(profile.runs[1].when).toBe(Save.MAX_RUN_HISTORY + 5)
		expect(Save.isValid(profile)).toBe(true)
	end)

	it("clamps absurd run durations", function()
		local profile = Save.newProfile(0)
		Save.recordRun(profile, { ending = "walkout", grade = "success", seconds = 99999999, steps = 9999 }, 1)
		expect(profile.runs[1].seconds).toBe(Save.MAX_SECONDS_PER_RUN)
		expect(profile.runs[1].steps).toBe(1000)
	end)

	it("works end-to-end with the achievement engine", function()
		local profile = Save.newProfile(0)
		local list = Achievements.build(Story)
		local unlocks = Achievements.evaluate(list, profile, {
			ending = "walkout", grade = "success", flags = {}, items = {}, fails = 0, steps = 8, loot = false, seconds = 60,
		})
		Save.recordAchievements(profile, unlocks, 500)
		expect(profile.achievements.ending_walkout).toBe(500)
		expect(profile.achievements.first_night).toBe(500)
		expect(Save.isValid(profile)).toBe(true)
	end)
end)

describe("Save.summary", function()
	it("counts endings by grade and matches the story", function()
		local profile = Save.newProfile(0)
		profile.endings.walkout = true
		profile.endings.tackled = true
		local summary = Save.summary(profile, Story, Achievements.build(Story))
		expect(summary.endingsFound).toBe(2)
		expect(summary.endingsTotal).toBe(#Story.endingList())
		expect(summary.byGrade.success[1]).toBe(1)
		expect(summary.byGrade.fail[1]).toBe(1)
		expect(summary.percent).toBeNear(2 / #Story.endingList())
	end)

	it("does not count endings that are not in the story", function()
		local profile = Save.newProfile(0)
		profile.endings.notARealEnding = true
		local summary = Save.summary(profile, Story, Achievements.build(Story))
		expect(summary.endingsFound).toBe(0)
	end)
end)

return true
