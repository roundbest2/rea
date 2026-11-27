#!/usr/bin/env luau
--!nocheck
--[[
	Test entry point. Run with:  luau run_tests.lua
	or via npm:                  npm test

	Lives at the repo root because the stock Luau CLI resolves `require("./x")`
	relative to the requiring file's own directory.
]]

local Spec = require("./tests/Spec")

local allPassed = true

for _, loader in ipairs({
	"Story.spec",
	"Achievements.spec",
	"Save.spec",
	"Engine.spec",
}) do
	local name = loader
	local ok, err = pcall(function()
		-- Static requires so the CLI's dependency walker sees them.
		if name == "Story.spec" then
			require("./tests/Story.spec")
		elseif name == "Achievements.spec" then
			require("./tests/Achievements.spec")
		elseif name == "Save.spec" then
			require("./tests/Save.spec")
		elseif name == "Engine.spec" then
			require("./tests/Engine.spec")
		end
	end)
	if not ok then
		print("\27[31mFailed to load " .. name .. "\27[0m")
		print("  " .. tostring(err))
		allPassed = false
	end
end

-- The stock Luau CLI has no os.exit; it returns 0 on a clean run and 1 if the
-- script raises. So failure is reported by erroring with a summary, and the
-- exit code comes from the interpreter itself.
if not allPassed then
	print("")
	error("test files failed to load; not running suites", 0)
end

local ok = Spec.run()
if not ok then
	error("test suite failed", 0)
end
