--!nonstrict
--[[
	Stick Heist — client entry point.

	Responsibilities, in order:
	  1. build the ScreenGui + a UIScale that fits phones through 4K
	  2. wait for the server's remotes and pull an initial snapshot
	  3. route server state into the story screen / ending card / gallery
	  4. play synthesised SFX through a small provider

	The client contains no game rules. If you are looking for what a choice does,
	it is in shared/StickHeist/Story.lua and shared/StickHeist/Engine.lua, and it
	runs on the server.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("StickHeist")
local Palette = require(Shared:WaitForChild("Palette"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local UIKit = require(script.UIKit)
local StoryScreen = require(script.screens.StoryScreen)
local EndingCard = require(script.screens.EndingCard)
local Gallery = require(script.screens.Gallery)

local T = Palette.theme
local player = Players.LocalPlayer

-- ---------------------------------------------------------------------------
-- Root UI
-- ---------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "StickHeistGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
gui.DisplayOrder = 10
gui.Parent = player:WaitForChild("PlayerGui")

-- One scale for the whole game: reference resolution 1280x720, clamped so a
-- phone does not get microscopic text and a 4K screen does not get a billboard.
local uiScale = Instance.new("UIScale")
uiScale.Parent = gui

local function updateScale()
	local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local scale = math.min(viewport.X / 1280, viewport.Y / 720)
	uiScale.Scale = math.clamp(scale, 0.62, 1.6)
end
updateScale()
if workspace.CurrentCamera then
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
end

-- Hide the Roblox chrome: this is a story game, not a platformer.
pcall(function()
	local starterGui = game:GetService("StarterGui")
	starterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
end)
UserInputService.MouseIconEnabled = true

-- ---------------------------------------------------------------------------
-- Places to stand: the player is an observer, not a character in the world.
-- ---------------------------------------------------------------------------

local function parkCharacter(character: Model)
	character:PivotTo(CFrame.new(0, -500, 0))
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = 0
		humanoid.JumpPower = 0
	end
end

if player.Character then
	parkCharacter(player.Character)
end
player.CharacterAdded:Connect(parkCharacter)

-- ---------------------------------------------------------------------------
-- Audio provider
-- ---------------------------------------------------------------------------
--[[
	Roblox cannot play a sample buffer directly, so the provider maps effect
	names to Sound instances. `Audio.FALLBACK_IDS` is all zeros by default (this
	game ships no third-party audio); when a maker uploads the generated .wav
	files from scripts/export_audio.lua they can fill the ids in and the game
	picks them up automatically.
]]
local Audio = require(Shared:WaitForChild("Audio"))

local soundCache = {}
local muted = false

local provider = {
	play = function(name: string): boolean
		if muted then
			return false
		end
		local id = Audio.FALLBACK_IDS[name]
		if id == nil or id == 0 then
			return false
		end
		local sound = soundCache[name]
		if sound == nil then
			sound = Instance.new("Sound")
			sound.Name = "SFX_" .. name
			sound.SoundId = "rbxassetid://" .. tostring(id)
			sound.Volume = 0.45
			sound.Parent = SoundService
			soundCache[name] = sound
		end
		sound:Play()
		return true
	end,
}

local function sfx(name: string)
	Audio.playWith(provider, name, { muted = muted })
end

-- ---------------------------------------------------------------------------
-- Toasts
-- ---------------------------------------------------------------------------

local toastHost = UIKit.screen(gui, "Toasts", UIKit.Z.toast)
local queue: { { kind: string, title: string, body: string } } = {}
local showingToast = false

local function pumpToasts()
	if showingToast or #queue == 0 then
		return
	end
	showingToast = true
	local entry = table.remove(queue, 1) :: any
	local accent = T.gold
	if entry.kind == "achievement" then
		accent = T.cyan
	elseif entry.kind == "fail" then
		accent = T.danger
	elseif entry.kind == "error" then
		accent = T.orange
	end
	UIKit.badge(toastHost, entry.title, entry.body, accent)
	if entry.kind == "achievement" then
		sfx("unlock")
	elseif entry.kind == "fail" then
		sfx("fail")
	elseif entry.kind == "ending" then
		sfx("ending")
	end
	task.delay(0.55, function()
		showingToast = false
		pumpToasts()
	end)
end

local function pushToast(kind: string, title: string, body: string)
	table.insert(queue, { kind = kind, title = title, body = body })
	pumpToasts()
end

-- ---------------------------------------------------------------------------
-- Screens
-- ---------------------------------------------------------------------------

local remotesFolder = ReplicatedStorage:WaitForChild(Remotes.FOLDER_NAME)
local chooseRemote = remotesFolder:WaitForChild(Remotes.Choose) :: RemoteEvent
local retryRemote = remotesFolder:WaitForChild(Remotes.Retry) :: RemoteEvent
local startRunRemote = remotesFolder:WaitForChild(Remotes.StartRun) :: RemoteEvent
local stateRemote = remotesFolder:WaitForChild(Remotes.StateChanged) :: RemoteEvent
local toastRemote = remotesFolder:WaitForChild(Remotes.Toast) :: RemoteEvent
local requestState = remotesFolder:WaitForChild(Remotes.RequestState) :: RemoteFunction

local lastState: any = nil

local gallery: any
local endingCard: any

local storyScreen = StoryScreen.new(gui, {
	lowQuality = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled,
	onChoose = function(index: number)
		sfx("click")
		chooseRemote:FireServer(index)
	end,
	onGallery = function()
		sfx("click")
		if gallery and lastState then
			gallery:show(lastState)
		end
	end,
})

endingCard = EndingCard.new(gui, {
	onContinue = function()
		sfx("click")
		startRunRemote:FireServer()
	end,
})

gallery = Gallery.new(gui, {
	onClose = function()
		sfx("click")
	end,
})

local function applyState(state: any)
	if state == nil or state.ready == false then
		return
	end

	-- Ending card payloads arrive on their own, before the profile update.
	if state.endingCard then
		local isNew = lastState ~= nil
			and lastState.endings ~= nil
			and lastState.endings[state.endingCard.id] ~= true
		storyScreen:setVisible(false)
		endingCard:show(state.endingCard, isNew)
		sfx("ending")
		return
	end

	lastState = state
	if state.settings then
		muted = state.settings.muted == true
		storyScreen:applySettings(state.settings)
	end

	if state.run then
		endingCard.root.Visible = false
		storyScreen:setVisible(true)
		storyScreen:render(state)
	else
		-- Between runs (typically while the ending card is up). Keep the last
		-- set on screen rather than flashing an empty backdrop.
		storyScreen:setVisible(state.endingCard == nil)
	end
end

stateRemote.OnClientEvent:Connect(applyState)
toastRemote.OnClientEvent:Connect(function(kind: any, title: any, body: any)
	pushToast(tostring(kind), tostring(title), tostring(body))
end)

-- Retry is offered as an on-screen prompt after a fail beat, not a hidden key.
local retryPrompt = UIKit.panel(gui, "RetryPrompt", UIKit.Z.popup)
retryPrompt.Size = UDim2.fromOffset(320, 96)
retryPrompt.Position = UDim2.new(0.5, -160, 0.5, -48)
retryPrompt.Visible = false

UIKit.label(retryPrompt, "Msg", "That didn't work.", {
	color = T.text,
	size = 18,
	font = Enum.Font.GothamBold,
	size2 = UDim2.new(1, -32, 0, 22),
	zIndex = UIKit.Z.popup + 1,
}).Position = UDim2.new(0, 16, 0, 14)

local retryButton, _ = UIKit.button(retryPrompt, "Retry", "Try again", {
	size2 = UDim2.fromOffset(140, 34),
	zIndex = UIKit.Z.popup + 1,
})
retryButton.Position = UDim2.new(0, 16, 0, 44)
retryButton.MouseButton1Click:Connect(function()
	retryPrompt.Visible = false
	sfx("click")
	retryRemote:FireServer()
end)

-- Show the prompt whenever the run has failures and no ending is on screen.
RunService.Heartbeat:Connect(function(dt)
	storyScreen:update(dt)
	if lastState and lastState.run and lastState.run.fails > 0 and not endingCard.root.Visible and not gallery.root.Visible then
		retryPrompt.Visible = true
	else
		retryPrompt.Visible = false
	end
end)

-- ---------------------------------------------------------------------------
-- Boot
-- ---------------------------------------------------------------------------

task.spawn(function()
	local ok, state = pcall(function()
		return requestState:InvokeServer()
	end)
	if ok then
		applyState(state)
	else
		warn("[StickHeist] failed to request state:", state)
	end
end)

print("[StickHeist] client ready")
