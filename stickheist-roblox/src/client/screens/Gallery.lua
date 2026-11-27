--!nonstrict
--[[
	Gallery
	=======

	Two tabs:

	  ENDINGS   every ending, locked or not. Locked success/fail/joke endings
	            show their names (so there is something to chase); locked secret
	            endings show "???" so the hunt stays a hunt.

	  AWARDS    every achievement with tier, description and, for meta awards, a
	            progress meter. Locked hidden achievements show as "???".

	The gallery reads *only* from the server state payload: `state.endings` and
	`state.achievements` are maps of what this player has. The catalogue itself
	comes from the shared modules, which are deterministic, so the client can
	render locked cards without the server leaking anything.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("StickHeist")
local Palette = require(Shared:WaitForChild("Palette"))
local Story = require(Shared:WaitForChild("Story"))
local Achievements = require(Shared:WaitForChild("Achievements"))
local Save = require(Shared:WaitForChild("Save"))
local ClientRoot = script.Parent.Parent
local UIKit = require(ClientRoot:WaitForChild("UIKit"))

local T = Palette.theme

local CATALOGUE = Achievements.build(Story)

local TIER_COLOR = {
	bronze = Color3.fromRGB(196, 138, 96),
	silver = Color3.fromRGB(200, 208, 224),
	gold = Color3.fromRGB(250, 196, 64),
	platinum = Color3.fromRGB(150, 224, 232),
}

local Gallery = {}
Gallery.__index = Gallery

local function gradeColor(grade: string): Color3
	return Palette.grade[grade] or T.textMuted
end

function Gallery.new(gui: Instance, options: any)
	local self = setmetatable({}, Gallery)
	self.onClose = options.onClose

	self.root = UIKit.screen(gui, "Gallery", 30)
	self.root.BackgroundColor3 = T.night
	self.root.BackgroundTransparency = 0.04
	self.root.Visible = false

	local shell = UIKit.panel(self.root, "Shell", UIKit.Z.panel)
	shell.Size = UDim2.new(0.86, 0, 0.86, 0)
	shell.Position = UDim2.fromScale(0.07, 0.07)
	UIKit.padding(shell, 26, 20)

	UIKit.label(shell, "Title", "THE WHOLE NIGHT", {
		color = T.gold,
		size = 13,
		font = Enum.Font.GothamBold,
		size2 = UDim2.new(1, -120, 0, 16),
	})
	-- Position after creation reads better than nesting a hundred options.
	local titleLabel = shell:FindFirstChild("Title") :: TextLabel
	titleLabel.Position = UDim2.new(0, 0, 0, 0)

	local summary = UIKit.label(shell, "Summary", "", {
		color = T.text,
		size = 26,
		font = Enum.Font.GothamBold,
		size2 = UDim2.new(1, -120, 0, 32),
	})
	summary.Position = UDim2.new(0, 0, 0, 18)
	self.summaryLabel = summary

	self.progressTrack, self.progressApi = UIKit.meter(shell, "Progress")
	self.progressTrack.Position = UDim2.new(0, 0, 0, 56)
	self.progressTrack.Size = UDim2.new(1, 0, 0, 8)

	local close, _ = UIKit.button(shell, "Close", "Close", {
		size2 = UDim2.fromOffset(100, 34),
		size = 15,
		background = T.panelRaised,
	})
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, 0, 0, 0)
	close.MouseButton1Click:Connect(function()
		self:hide()
	end)
	self.closeButton = close

	local tabs = Instance.new("Frame")
	tabs.Name = "Tabs"
	tabs.BackgroundTransparency = 1
	tabs.Size = UDim2.new(1, 0, 0, 38)
	tabs.Position = UDim2.new(0, 0, 0, 76)
	tabs.ZIndex = UIKit.Z.content
	tabs.Parent = shell

	self.tabs = {}
	for index, name in ipairs({ "Endings", "Awards" }) do
		local tab, api = UIKit.button(tabs, name, name, {
			size2 = UDim2.fromOffset(120, 32),
			size = 15,
			background = if index == 1 then T.goldDark else T.panelRaised,
		})
		tab.Position = UDim2.new(0, (index - 1) * 128, 0, 0)
		tab.MouseButton1Click:Connect(function()
			self:selectTab(index)
		end)
		table.insert(self.tabs, { button = tab, api = api, name = name })
	end

	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "List"
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.Size = UDim2.new(1, 0, 1, -124)
	scroller.Position = UDim2.new(0, 0, 0, 124)
	scroller.ScrollBarThickness = 6
	scroller.ScrollBarImageColor3 = T.panelBorder
	scroller.CanvasSize = UDim2.new()
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroller.ZIndex = UIKit.Z.content
	scroller.Parent = shell

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroller
	self.list = scroller

	self.tab = 1
	self.state = nil
	return self
end

function Gallery:makeRow(order: number, height: number): Frame
	local row = Instance.new("Frame")
	row.Name = "Row"
	row.BackgroundColor3 = T.panelRaised
	row.BackgroundTransparency = 0.35
	row.BorderSizePixel = 0
	row.Size = UDim2.new(1, -12, 0, height)
	row.LayoutOrder = order
	row.ZIndex = UIKit.Z.content
	row.Parent = self.list
	UIKit.corner(row, 6)
	return row
end

function Gallery:renderEndings()
	for _, child in ipairs(self.list:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local order = 0
	for _, node in ipairs(Story.endingList()) do
		order += 1
		local reached = self.state.endings and self.state.endings[node.ending] == true
		local hidden = node.grade == "secret" and not reached

		local row = self:makeRow(order, 58)
		local accent = if reached then gradeColor(node.grade) else T.textDim

		local strip = Instance.new("Frame")
		strip.BackgroundColor3 = accent
		strip.BorderSizePixel = 0
		strip.Size = UDim2.new(0, 3, 1, 0)
		strip.ZIndex = UIKit.Z.content + 1
		strip.Parent = row
		UIKit.corner(strip, 2)

		local title = if hidden then "???" else node.name
		local nameLabel = UIKit.label(row, "Name", title, {
			color = if reached then T.text else T.textMuted,
			size = 18,
			font = Enum.Font.GothamBold,
			size2 = UDim2.new(0.45, 0, 0, 20),
			zIndex = UIKit.Z.content + 1,
		})
		nameLabel.Position = UDim2.new(0, 14, 0, 9)

		local gradeLabel = UIKit.label(row, "Grade", string.upper(node.grade), {
			color = accent,
			size = 12,
			font = Enum.Font.GothamBold,
			size2 = UDim2.new(0.2, 0, 0, 16),
			zIndex = UIKit.Z.content + 1,
		})
		gradeLabel.Position = UDim2.new(0, 14, 0, 30)

		local status = if reached then table.concat(node.text, " ") else (if hidden then "Secret ending. Not yet reached." else "Not yet reached.")
		local descLabel = UIKit.label(row, "Desc", status, {
			color = if reached then T.textMuted else T.textDim,
			size = 13,
			font = Enum.Font.Gotham,
			size2 = UDim2.new(0.52, -14, 1, -18),
			zIndex = UIKit.Z.content + 1,
		})
		descLabel.Position = UDim2.new(0.46, 0, 0, 9)
		if reached then
			descLabel.Text = string.sub(descLabel.Text, 1, 190)
		end

		local check = UIKit.label(row, "Check", if reached then "REACHED" else "", {
			color = accent,
			size = 12,
			font = Enum.Font.GothamBold,
			size2 = UDim2.fromOffset(80, 16),
			zIndex = UIKit.Z.content + 1,
			xAlign = Enum.TextXAlignment.Right,
		})
		check.AnchorPoint = Vector2.new(1, 0)
		check.Position = UDim2.new(1, -10, 0, 9)
	end
end

function Gallery:renderAwards()
	for _, child in ipairs(self.list:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local profileStub = {
		endings = self.state.endings or {},
		achievements = self.state.achievements or {},
		flagsSeen = self.state.flagsSeen or {},
		stats = self.state.stats or { runs = 0 },
	}

	local order = 0
	for _, entry in ipairs(CATALOGUE) do
		order += 1
		local unlocked = profileStub.achievements[entry.id] ~= nil
		local hidden = entry.hidden == true and not unlocked
		local tierColor = TIER_COLOR[entry.tier] or T.textMuted

		local row = self:makeRow(order, 56)
		local strip = Instance.new("Frame")
		strip.BackgroundColor3 = if unlocked then tierColor else T.textDim
		strip.BorderSizePixel = 0
		strip.Size = UDim2.new(0, 3, 1, 0)
		strip.ZIndex = UIKit.Z.content + 1
		strip.Parent = row
		UIKit.corner(strip, 2)

		local title = if hidden then "???" else entry.name
		local nameLabel = UIKit.label(row, "Name", title, {
			color = if unlocked then T.text else T.textMuted,
			size = 17,
			font = Enum.Font.GothamBold,
			size2 = UDim2.new(0.5, 0, 0, 19),
			zIndex = UIKit.Z.content + 1,
		})
		nameLabel.Position = UDim2.new(0, 14, 0, 8)

		local tierLabel = UIKit.label(row, "Tier", string.upper(entry.tier), {
			color = tierColor,
			size = 11,
			font = Enum.Font.GothamBold,
			size2 = UDim2.new(0.2, 0, 0, 14),
			zIndex = UIKit.Z.content + 1,
		})
		tierLabel.Position = UDim2.new(0, 14, 0, 28)

		local description = if hidden then "Hidden award." else (if unlocked then entry.desc else (entry.hint or entry.desc))
		local descLabel = UIKit.label(row, "Desc", description, {
			color = if unlocked then T.textMuted else T.textDim,
			size = 13,
			font = Enum.Font.Gotham,
			size2 = UDim2.new(0.5, -14, 1, -14),
			zIndex = UIKit.Z.content + 1,
		})
		descLabel.Position = UDim2.new(0.5, 0, 0, 8)

		if entry.progress and not unlocked then
			local percent = entry.progress(profileStub)
			local track, api = UIKit.meter(row, "Progress")
			track.Position = UDim2.new(0.5, 0, 1, -18)
			track.Size = UDim2.new(0.4, 0, 0, 4)
			api.set(percent)
			api.setColor(tierColor)

			local percentLabel = UIKit.label(row, "Percent", string.format("%d%%", math.floor(percent * 100)), {
				color = tierColor,
				size = 11,
				font = Enum.Font.GothamBold,
				size2 = UDim2.fromOffset(40, 14),
				zIndex = UIKit.Z.content + 1,
				xAlign = Enum.TextXAlignment.Right,
			})
			percentLabel.AnchorPoint = Vector2.new(1, 0)
			percentLabel.Position = UDim2.new(0.91, 0, 1, -24)
		end

		if unlocked then
			local check = UIKit.label(row, "Check", "EARNED", {
				color = tierColor,
				size = 12,
				font = Enum.Font.GothamBold,
				size2 = UDim2.fromOffset(70, 16),
				zIndex = UIKit.Z.content + 1,
				xAlign = Enum.TextXAlignment.Right,
			})
			check.AnchorPoint = Vector2.new(1, 0)
			check.Position = UDim2.new(1, -10, 0, 8)
		end
	end
end

function Gallery:selectTab(index: number)
	self.tab = index
	for tabIndex, tab in ipairs(self.tabs) do
		tab.button.BackgroundColor3 = if tabIndex == index then T.goldDark else T.panelRaised
	end
	if index == 1 then
		self:renderEndings()
	else
		self:renderAwards()
	end
end

function Gallery:render(state: any)
	self.state = state
	local summary = Save.summary(
		{ endings = state.endings or {}, achievements = state.achievements or {}, stats = state.stats or { runs = 0 } },
		Story,
		CATALOGUE
	)
	self.summaryLabel.Text = string.format(
		"%d / %d endings   ·   %d / %d awards",
		summary.endingsFound,
		summary.endingsTotal,
		summary.achievementsUnlocked,
		summary.achievementsTotal
	)
	self.progressApi.set(summary.percent)
	self:selectTab(self.tab)
end

function Gallery:show(state: any)
	self.root.Visible = true
	self.root.BackgroundTransparency = 1
	TweenService:Create(self.root, TweenInfo.new(0.2), { BackgroundTransparency = 0.04 }):Play()
	self:render(state)
end

function Gallery:hide()
	self.root.Visible = false
	if self.onClose then
		self.onClose()
	end
end

function Gallery:destroy()
	self.root:Destroy()
end

return Gallery
