--!nonstrict
--[[
	EndingCard
	==========

	The card shown when a run finishes: the ending's name, its grade, the closing
	narration, and a "NEW" stamp the first time you reach it.

	One deliberate design choice: the card cannot be dismissed for ~0.6s, so a
	player mashing choices cannot skip the ending they just earned. After that,
	clicking anywhere continues.
]]

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("StickHeist")
local Palette = require(Shared:WaitForChild("Palette"))
local ClientRoot = script.Parent.Parent
local UIKit = require(ClientRoot:WaitForChild("UIKit"))

local T = Palette.theme

local EndingCard = {}
EndingCard.__index = EndingCard

local GRADE_LABEL = {
	success = "A WAY OUT",
	fail = "CAUGHT",
	secret = "SECRET",
	joke = "SOMETHING ELSE",
}

function EndingCard.new(gui: Instance, options: any)
	local self = setmetatable({}, EndingCard)
	self.gui = gui
	self.onContinue = options.onContinue

	self.root = UIKit.screen(gui, "EndingCard", 20)
	self.root.BackgroundColor3 = T.night
	self.root.BackgroundTransparency = 1
	self.root.Visible = false

	local dim = Instance.new("Frame")
	dim.Name = "Dim"
	dim.BackgroundColor3 = T.night
	dim.BackgroundTransparency = 0.05
	dim.BorderSizePixel = 0
	dim.Size = UDim2.fromScale(1, 1)
	dim.ZIndex = UIKit.Z.panel
	dim.Parent = self.root

	self.panel = UIKit.panel(self.root, "Card", UIKit.Z.panel + 2)
	self.panel.Size = UDim2.new(0.62, 0, 0.62, 0)
	self.panel.Position = UDim2.fromScale(0.19, 0.16)
	self.panel.ZIndex = UIKit.Z.panel + 2
	UIKit.padding(self.panel, 28, 24)

	self.gradeBar = Instance.new("Frame")
	self.gradeBar.Name = "GradeBar"
	self.gradeBar.BackgroundColor3 = T.gold
	self.gradeBar.BorderSizePixel = 0
	self.gradeBar.Size = UDim2.new(1, 0, 0, 4)
	self.gradeBar.Position = UDim2.new(0, 0, 0, 0)
	self.gradeBar.ZIndex = UIKit.Z.panel + 3
	self.gradeBar.Parent = self.panel

	self.gradeLabel = UIKit.label(self.panel, "Grade", "", {
		color = T.gold,
		size = 14,
		font = Enum.Font.GothamBold,
		size2 = UDim2.new(1, 0, 0, 18),
		zIndex = UIKit.Z.panel + 3,
	})
	self.gradeLabel.Position = UDim2.new(0, 0, 0, 14)

	self.nameLabel = UIKit.label(self.panel, "Name", "", {
		color = T.text,
		size = 40,
		font = Enum.Font.GothamBold,
		size2 = UDim2.new(1, 0, 0, 52),
		zIndex = UIKit.Z.panel + 3,
	})
	self.nameLabel.Position = UDim2.new(0, 0, 0, 38)

	self.newStamp = UIKit.label(self.panel, "New", "NEW ENDING", {
		color = T.gold,
		size = 13,
		font = Enum.Font.GothamBold,
		size2 = UDim2.fromOffset(120, 18),
		zIndex = UIKit.Z.panel + 3,
		xAlign = Enum.TextXAlignment.Right,
	})
	self.newStamp.Position = UDim2.new(1, -120, 0, 20)
	self.newStamp.Visible = false

	UIKit.divider(self.panel, 100, UIKit.Z.panel + 3)

	self.body = UIKit.label(self.panel, "Body", "", {
		color = T.textMuted,
		size = 19,
		font = Enum.Font.Gotham,
		wrapped = true,
		size2 = UDim2.new(1, 0, 1, -150),
		zIndex = UIKit.Z.panel + 3,
	})
	self.body.Position = UDim2.new(0, 0, 0, 118)
	self.body.LineHeight = 1.2

	local continueButton, _ = UIKit.button(self.panel, "Continue", "Continue", {
		size2 = UDim2.fromOffset(180, 42),
		zIndex = UIKit.Z.panel + 4,
	})
	continueButton.AnchorPoint = Vector2.new(1, 1)
	continueButton.Position = UDim2.new(1, 0, 1, 0)
	continueButton.MouseButton1Click:Connect(function()
		self:hide()
	end)

	self.continueButton = continueButton
	self.dismissableAt = 0
	return self
end

function EndingCard:show(card: any, isNew: boolean)
	local accent = Palette.grade[card.grade] or T.gold
	self.gradeBar.BackgroundColor3 = accent
	self.gradeLabel.TextColor3 = accent
	self.gradeLabel.Text = GRADE_LABEL[card.grade] or "ENDING"
	self.nameLabel.Text = card.name or card.id
	self.body.Text = table.concat(card.text or {}, " ")
	self.newStamp.Visible = isNew == true
	self.continueButton.Visible = false
	self.dismissableAt = os.clock() + 0.6
	self.root.Visible = true

	self.panel.Position = UDim2.fromScale(0.19, 0.22)
	self.panel.BackgroundTransparency = 1
	TweenService:Create(self.panel, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.fromScale(0.19, 0.16),
		BackgroundTransparency = 0.04,
	}):Play()

	task.delay(0.6, function()
		if self.root.Visible then
			self.continueButton.Visible = true
		end
	end)
end

function EndingCard:hide()
	if os.clock() < self.dismissableAt then
		return
	end
	self.root.Visible = false
	if self.onContinue then
		self.onContinue()
	end
end

function EndingCard:destroy()
	self.root:Destroy()
end

return EndingCard
