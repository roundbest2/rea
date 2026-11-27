--!nonstrict
--[[
	StoryScreen
	===========

	The actual game: a set-built backdrop, the cast, a text panel that types
	out narration one panel at a time, and the choice buttons.

	Everything on this screen is derived from the server's state payload. The
	screen owns *presentation only*: which panel of narration is showing, the
	typewriter cursor, and the button press animation. It never decides what a
	choice does — it sends the index and waits for the server's state.

	INPUT
	  click / tap on the text panel → advance narration
	  click / tap a choice        → submit choice (locked choices are ignored)
	  1..6                        → pick the matching choice directly
	  space / enter               → advance narration
	  tab                         → open the gallery (handled by the controller)
]]

local RunService = game:GetService("RunService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("StickHeist")
local Palette = require(Shared:WaitForChild("Palette"))
local SetBuilder = require(Shared:WaitForChild("SetBuilder"))
local StickFigure = require(Shared:WaitForChild("StickFigure"))

local ClientRoot = script.Parent.Parent
local UIKit = require(ClientRoot:WaitForChild("UIKit"))

local T = Palette.theme

local StoryScreen = {}
StoryScreen.__index = StoryScreen

local TYPE_SPEED = 52 -- characters per second at textSpeed = 1

function StoryScreen.new(gui: Instance, options: any)
	local self = setmetatable({}, StoryScreen)

	self.gui = gui
	self.options = options
	self.onChoose = options.onChoose
	self.onGallery = options.onGallery
	self.settings = { textSpeed = 1, reducedMotion = false, muted = false }

	self.root = UIKit.screen(gui, "StoryScreen", 0)
	UIKit.vignette(self.root)

	self.backdrop = Instance.new("Frame")
	self.backdrop.Name = "Backdrop"
	self.backdrop.BackgroundColor3 = T.night
	self.backdrop.BorderSizePixel = 0
	self.backdrop.Size = UDim2.fromScale(1, 1)
	self.backdrop.ZIndex = UIKit.Z.backdrop
	self.backdrop.ClipsDescendants = true
	self.backdrop.Parent = self.root

	self.castLayer = Instance.new("Frame")
	self.castLayer.Name = "Cast"
	self.castLayer.BackgroundTransparency = 1
	self.castLayer.Size = UDim2.fromScale(1, 1)
	self.castLayer.ZIndex = 30
	self.castLayer.Parent = self.root

	self.figure = StickFigure.new(self.castLayer, {
		name = "Rook",
		color = Palette.character.Rook,
		accent = T.gold,
	})
	self.figure.root.Size = UDim2.fromScale(0.17, 0.42)
	self.figure.root.Position = UDim2.fromScale(0.2, 0.2)
	self.figure:setPose("idle")
	self.figure:startIdle(11)

	self:buildTextPanel()
	self:buildChoicePanel()
	self:buildHud()
	self:bindInput()

	self.set = nil
	self.tickConnection = nil
	self.currentState = nil
	self.panelIndex = 1
	self.typing = false
	self.typed = 0
	self.fullText = ""

	return self
end

function StoryScreen:buildTextPanel()
	local panel = UIKit.panel(self.root, "TextPanel")
	panel.Size = UDim2.new(1, -48, 0, 190)
	panel.Position = UDim2.new(0, 24, 1, -214)
	panel.ZIndex = UIKit.Z.panel
	self.textPanel = panel
	UIKit.padding(panel, 20, 16)

	local plate = Instance.new("TextLabel")
	plate.Name = "Speaker"
	plate.BackgroundColor3 = T.gold
	plate.TextColor3 = T.ink
	plate.Font = Enum.Font.GothamBold
	plate.TextSize = 14
	plate.Size = UDim2.fromOffset(0, 22)
	plate.AutomaticSize = Enum.AutomaticSize.X
	plate.ZIndex = UIKit.Z.content + 2
	plate.Visible = false
	plate.Parent = panel
	plate.Position = UDim2.new(0, 0, 0, -11)
	UIKit.corner(plate, 4)
	UIKit.padding(plate, 8, 2)
	self.speakerPlate = plate

	local body = UIKit.label(panel, "Body", "", {
		size = 21,
		font = Enum.Font.Gotham,
		wrapped = true,
		zIndex = UIKit.Z.content,
		size2 = UDim2.new(1, 0, 1, -22),
	})
	body.Position = UDim2.new(0, 0, 0, 14)
	body.LineHeight = 1.15
	self.body = body

	local hint = UIKit.label(panel, "Hint", "click to continue", {
		color = T.textDim,
		size = 13,
		font = Enum.Font.Gotham,
		zIndex = UIKit.Z.content,
		size2 = UDim2.new(1, 0, 0, 16),
		xAlign = Enum.TextXAlignment.Right,
	})
	hint.Position = UDim2.new(0, 0, 1, -12)
	hint.TextTransparency = 0.2
	self.hint = hint

	-- Whole panel is the advance hitbox, not just the text.
	local hitbox = Instance.new("TextButton")
	hitbox.Name = "Advance"
	hitbox.Text = ""
	hitbox.BackgroundTransparency = 1
	hitbox.Size = UDim2.fromScale(1, 1)
	hitbox.ZIndex = UIKit.Z.content + 3
	hitbox.Parent = panel
	hitbox.MouseButton1Click:Connect(function()
		self:advance()
	end)
end

function StoryScreen:buildChoicePanel()
	local holder = Instance.new("Frame")
	holder.Name = "Choices"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.new(0.56, 0, 0, 300)
	holder.Position = UDim2.new(1, -24, 0.5, -150)
	holder.AnchorPoint = Vector2.new(1, 0.5)
	holder.ZIndex = UIKit.Z.panel
	holder.Parent = self.root

	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 8)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = holder

	self.choiceButtons = {}
	self.choiceHolder = holder
end

function StoryScreen:buildHud()
	local hud = Instance.new("Frame")
	hud.Name = "Hud"
	hud.BackgroundTransparency = 1
	hud.Size = UDim2.new(1, -48, 0, 40)
	hud.Position = UDim2.new(0, 24, 0, 16)
	hud.ZIndex = UIKit.Z.content
	hud.Parent = self.root

	local title = UIKit.label(hud, "Chapter", "", {
		color = T.textMuted,
		size = 15,
		font = Enum.Font.GothamBold,
		size2 = UDim2.new(0.5, 0, 0, 20),
	})
	title.Position = UDim2.new(0, 0, 0, 0)
	self.chapterLabel = title

	local fails = UIKit.label(hud, "Fails", "", {
		color = T.danger,
		size = 13,
		font = Enum.Font.Gotham,
		size2 = UDim2.new(0.5, 0, 0, 18),
		xAlign = Enum.TextXAlignment.Right,
	})
	fails.Position = UDim2.new(0.5, 0, 0, 1)
	fails.AnchorPoint = Vector2.new(0, 0)
	self.failsLabel = fails

	local galleryButton = UIKit.button(hud, "Gallery", "Endings & Achievements", {
		size2 = UDim2.fromOffset(190, 30),
		size = 13,
		background = T.panel,
	})
	galleryButton.Position = UDim2.new(1, -190, 0, 0)
	galleryButton.ZIndex = UIKit.Z.content
	galleryButton.MouseButton1Click:Connect(function()
		if self.onGallery then
			self.onGallery()
		end
	end)
end

function StoryScreen:bindInput()
	local input = game:GetService("UserInputService")

	self.inputConnection = input.InputBegan:Connect(function(event, processed)
		if processed or not self.root.Visible then
			return
		end
		if event.KeyCode == Enum.KeyCode.Space or event.KeyCode == Enum.KeyCode.Return then
			self:advance()
		elseif event.KeyCode == Enum.KeyCode.Tab then
			if self.onGallery then
				self.onGallery()
			end
		else
			local number = tonumber(event.KeyCode.Name:match("^(%d)$"))
			if number and self.choiceButtons[number] then
				self:submit(number)
			end
		end
	end)
end

function StoryScreen:rebuildSet(location: string, art: { string }?)
	if self.set then
		self.set.destroy()
		self.set = nil
	end
	if self.tickConnection then
		self.tickConnection:Disconnect()
		self.tickConnection = nil
	end

	local quality = 1
	if self.options.lowQuality then
		quality = 0.5
	end

	self.set = SetBuilder.build(self.backdrop, location, art, {
		quality = quality,
		motion = not self.settings.reducedMotion,
	})

	if self.set.tick then
		local tick = self.set.tick
		self.tickConnection = RunService.Heartbeat:Connect(function(dt)
			tick(dt)
		end)
	end
end

--[[
	Renders a server state payload. Called for every scene change.
]]
function StoryScreen:render(state: any)
	if state == nil or state.run == nil then
		return
	end
	local run = state.run
	self.currentState = state
	self.panelIndex = 1
	self.typed = 0
	self.typing = true

	if self.lastNodeId ~= run.nodeId then
		self.lastNodeId = run.nodeId
		self:rebuildSet(run.location, run.art)
		self.figure:setPose(self:poseFor(run))
	end

	self.chapterLabel.Text = string.format("%s  ·  %s", run.title, run.location:gsub("^%l", string.upper))
	if run.fails and run.fails > 0 then
		self.failsLabel.Text = string.format("%d close call%s", run.fails, if run.fails == 1 then "" else "s")
	else
		self.failsLabel.Text = ""
	end

	if run.speaker then
		self.speakerPlate.Text = " " .. run.speaker:upper() .. " "
		self.speakerPlate.Visible = true
	else
		self.speakerPlate.Visible = false
	end

	self:showPanel()
	self:renderChoices(run.choices)
end

function StoryScreen:poseFor(run: any): string
	local id = run.nodeId
	if string.find(id, "vault") then
		return "crouch"
	elseif string.find(id, "escape") or string.find(id, "stairs") then
		return "run"
	elseif string.find(id, "lift") or string.find(id, "shaft") then
		return "reach"
	end
	return "idle"
end

function StoryScreen:showPanel()
	local run = self.currentState.run
	local text = run.text or { "..." }
	local panel = text[self.panelIndex] or text[#text]
	self.fullText = panel

	if self.settings.reducedMotion or self.settings.textSpeed <= 0 then
		self.body.Text = panel
		self.typing = false
		self.hint.Text = if self.panelIndex < #text then "click to continue" else "choose"
	else
		self.body.Text = ""
		self.typed = 0
		self.typing = true
		self.hint.Text = if self.panelIndex < #text then "click to continue" else "choose"
	end

	-- Pose reacts to the narration, which is the cheapest way to make a
	-- two-panel scene feel animated.
	-- Reduced motion means "no movement for its own sake": the pose still
	-- changes, it just does not animate into place.
	local speed = if self.settings.reducedMotion then 0 else 0.3
	if string.find(panel, "run") or string.find(panel, "sprint") then
		self.figure:animateTo("run", speed)
	elseif string.find(panel, "crouch") or string.find(panel, "kneel") then
		self.figure:animateTo("crouch", speed)
	elseif string.find(panel, "reach") or string.find(panel, "climb") then
		self.figure:animateTo("reach", speed)
	else
		self.figure:animateTo("idle", if self.settings.reducedMotion then 0 else 0.4)
	end
end

function StoryScreen:advance()
	if self.currentState == nil then
		return
	end
	if self.typing then
		-- First click completes the line instead of skipping it.
		self.body.Text = self.fullText
		self.typing = false
		return
	end
	local run = self.currentState.run
	local text = run and run.text or {}
	if self.panelIndex < #text then
		self.panelIndex += 1
		self:showPanel()
	end
end

function StoryScreen:renderChoices(choices: { any })
	for _, button in ipairs(self.choiceButtons) do
		button.instance:Destroy()
	end
	table.clear(self.choiceButtons)

	local visibleRows = 0
	for _, choice in ipairs(choices) do
		if choice.visible then
			visibleRows += 1
			local label = choice.label or "???"
			local button, api = UIKit.button(self.choiceHolder, "Choice" .. choice.index, label, {
				size2 = UDim2.new(1, 0, 0, 48),
				zIndex = UIKit.Z.panel + 2,
			})
			button.LayoutOrder = choice.index
			if not choice.enabled then
				api.setEnabled(false, choice.note or "locked")
			end
			button.MouseButton1Click:Connect(function()
				self:submit(choice.index)
			end)
			table.insert(self.choiceButtons, { index = choice.index, instance = button, api = api })
		end
	end

	self.choiceHolder.Visible = visibleRows > 0
end

function StoryScreen:submit(index: number)
	for _, entry in ipairs(self.choiceButtons) do
		if entry.index == index then
			if self.choiceHolder.Visible == false then
				return
			end
			if self.typing then
				self.body.Text = self.fullText
				self.typing = false
				return
			end
			if self.onChoose then
				self.onChoose(index)
			end
			return
		end
	end
end

function StoryScreen:applySettings(settings: any)
	if settings then
		self.settings = settings
	end
end

function StoryScreen:update(dt: number)
	if not self.typing then
		return
	end
	local speed = TYPE_SPEED * math.max(0.25, self.settings.textSpeed or 1)
	self.typed += dt * speed
	local count = math.floor(self.typed)
	if count >= #self.fullText then
		self.body.Text = self.fullText
		self.typing = false
	else
		self.body.Text = string.sub(self.fullText, 1, count)
	end
end

function StoryScreen:setVisible(visible: boolean)
	self.root.Visible = visible
end

function StoryScreen:destroy()
	if self.tickConnection then
		self.tickConnection:Disconnect()
	end
	if self.inputConnection then
		self.inputConnection:Disconnect()
	end
	if self.set then
		self.set.destroy()
	end
	self.figure:destroy()
	self.root:Destroy()
end

return StoryScreen
