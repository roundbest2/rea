--!nonstrict
--[[
	Stick Heist — server entry point.

	Validates the story graph before anything else can run. A broken graph is a
	soft-lock waiting to happen, so failing loudly here (and refusing to serve)
	is better than letting players fall out of the world.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("StickHeist")
local Story = require(Shared:WaitForChild("Story"))

local ok, err = pcall(Story.validate)
if not ok then
	warn("[StickHeist] Story graph is invalid; refusing to start.")
	warn(tostring(err))
	error("StickHeist story graph is invalid", 0)
end

require(script.StoryService)

print(string.format("[StickHeist] %s — %s (v%d) ready.",
	Story.title, Story.subtitle, Story.version))
