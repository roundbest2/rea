--!nocheck
--[[
	Spec
	====

	A ~120 line test runner so the pure game logic can be tested with the stock
	Luau CLI (no Roblox, no TestEZ, no network). Deliberately boring: it prints
	one line per test and exits non-zero on the first failure count.

	Usage:
		luau tests/run_tests.lua
]]

local Spec = {}

local suites = {}
local current = nil
local passed, failed = 0, 0
local failures = {}

function Spec.describe(name, body)
	current = { name = name, tests = {} }
	table.insert(suites, current)
	body()
	current = nil
end

function Spec.it(name, body)
	assert(current ~= nil, "Spec.it called outside describe")
	table.insert(current.tests, { name = name, body = body })
end

local function deepEqual(a, b)
	if a == b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	for key, value in pairs(a) do
		if not deepEqual(value, b[key]) then
			return false
		end
	end
	for key in pairs(b) do
		if a[key] == nil then
			return false
		end
	end
	return true
end

function Spec.expect(value)
	local expectations = {}

	function expectations.toBe(expected)
		if value ~= expected then
			error(string.format("expected %s, got %s", tostring(expected), tostring(value)), 2)
		end
	end

	function expectations.toBeTruthy()
		if not value then
			error("expected a truthy value, got " .. tostring(value), 2)
		end
	end

	function expectations.toBeFalsy()
		if value then
			error("expected a falsy value, got " .. tostring(value), 2)
		end
	end

	function expectations.toEqual(expected)
		if not deepEqual(value, expected) then
			error("tables are not deeply equal", 2)
		end
	end

	function expectations.toContain(needle)
		for _, item in ipairs(value) do
			if item == needle then
				return
			end
		end
		error(string.format("expected list to contain %s", tostring(needle)), 2)
	end

	function expectations.toBeNear(expected, epsilon)
		if math.abs(value - expected) > (epsilon or 1e-6) then
			error(string.format("expected %.6f, got %.6f", expected, value), 2)
		end
	end

	function expectations.toBeGreaterThan(expected)
		if not (value > expected) then
			error(string.format("expected %s > %s", tostring(value), tostring(expected)), 2)
		end
	end

	function expectations.toThrow(pattern)
		local ok, err = pcall(value)
		if ok then
			error("expected function to throw, but it returned normally", 2)
		end
		if pattern and not string.find(tostring(err), pattern, 1, true) then
			error(string.format("error %q did not contain %q", tostring(err), pattern), 2)
		end
	end

	return expectations
end

function Spec.run()
	for _, suite in ipairs(suites) do
		print("")
		print("\27[1m" .. suite.name .. "\27[0m")
		for _, test in ipairs(suite.tests) do
			local ok, err = pcall(test.body)
			if ok then
				passed += 1
				print("  \27[32m✓\27[0m " .. test.name)
			else
				failed += 1
				table.insert(failures, suite.name .. " › " .. test.name .. "\n      " .. tostring(err))
				print("  \27[31m✗\27[0m " .. test.name)
				print("      " .. tostring(err))
			end
		end
	end

	print("")
	print(string.rep("─", 52))
	if failed == 0 then
		print(string.format("\27[32m%d passed\27[0m, 0 failed", passed))
	else
		print(string.format("\27[32m%d passed\27[0m, \27[31m%d failed\27[0m", passed, failed))
		for _, failure in ipairs(failures) do
			print("  " .. failure)
		end
	end
	return failed == 0
end

return Spec
