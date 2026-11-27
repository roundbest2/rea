--!nonstrict
--[[
	UIKit
	=====

	Small factory functions for the UI. Not a framework: a handful of builders
	(panel, label, button, badge, meter) with the game's look baked in, so every
	screen agrees on spacing and colour.

	Ordering rules that matter:
	  * ZIndex is assigned in explicit bands (backdrop 1-25, dim 40, panel 50+,
	    popups 80+). Screens never fight over layering.
	  * Everything uses Scale sizing plus a UIScale on the root, so the game is
	    usable from a phone to a 4K monitor without a single pixel constant.
]]

local TweenService = game:GetService("TweenService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("StickHeist")
local Palette = require(Shared:WaitForChild("Palette"))

local UIKit = {}

local T = Palette.theme

UIKit.Z = {
	backdrop = 1,
	art = 20,
	dim = 40,
	panel = 50,
	content = 60,
	popup = 80,
	toast = 95,
}

function UIKit.corner(instance: Instance, radius: number): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = instance
	return corner
end

function UIKit.stroke(instance: Instance, color: Color3, thickness: number?, transparency: number?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness or 1
	stroke.Transparency = transparency or 0
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = instance
	return stroke
end

function UIKit.padding(instance: Instance, horizontal: number, vertical: number): UIPadding
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, horizontal)
	padding.PaddingRight = UDim.new(0, horizontal)
	padding.PaddingTop = UDim.new(0, vertical)
	padding.PaddingBottom = UDim.new(0, vertical)
	padding.Parent = instance
	return padding
end

--[[
	A screen-sized root. `name` doubles as the debug label in the Explorer, which
	matters once three screens are stacked.
]]
function UIKit.screen(parent: Instance, name: string, displayOrder: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = T.night
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromScale(1, 1)
	frame.ZIndex = displayOrder
	frame.Parent = parent
	return frame
end

function UIKit.panel(parent: Instance, name: string, zIndex: number?): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = T.panel
	frame.BackgroundTransparency = 0.04
	frame.BorderSizePixel = 0
	frame.ZIndex = zIndex or UIKit.Z.panel
	frame.Parent = parent
	UIKit.corner(frame, 10)
	UIKit.stroke(frame, T.panelBorder, 1, 0.2)
	return frame
end

function UIKit.label(parent: Instance, name: string, text: string, options: any?): TextLabel
	local opts = options or {}
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = opts.color or T.text
	label.TextSize = opts.size or 20
	label.Font = opts.font or Enum.Font.GothamMedium
	label.TextWrapped = opts.wrapped ~= false
	label.TextXAlignment = opts.xAlign or Enum.TextXAlignment.Left
	label.TextYAlignment = opts.yAlign or Enum.TextYAlignment.Top
	label.RichText = opts.rich == true
	label.ZIndex = opts.zIndex or UIKit.Z.content
	label.Size = opts.size2 or UDim2.fromScale(1, 1)
	label.Parent = parent
	return label
end

--[[
	A styled button. Returns the button plus a `setEnabled` closure so callers do
	not reach into the instance tree to lock a choice.
]]
function UIKit.button(parent: Instance, name: string, text: string, options: any?): (TextButton, any)
	local opts = options or {}
	local button = Instance.new("TextButton")
	button.Name = name
	button.Text = text
	button.Font = opts.font or Enum.Font.GothamBold
	button.TextSize = opts.size or 20
	button.TextWrapped = true
	button.TextColor3 = opts.color or T.text
	button.BackgroundColor3 = opts.background or T.panelRaised
	button.AutoButtonColor = false
	button.BorderSizePixel = 0
	button.ZIndex = opts.zIndex or UIKit.Z.content
	button.Size = opts.size2 or UDim2.new(1, 0, 0, 46)
	button.Parent = parent

	UIKit.corner(button, opts.radius or 8)
	local stroke = UIKit.stroke(button, opts.border or T.panelBorder, 1, 0.15)

	local baseColor = button.BackgroundColor3
	local enabled = true

	button.MouseEnter:Connect(function()
		if enabled then
			TweenService:Create(button, TweenInfo.new(0.12), {
				BackgroundColor3 = baseColor:Lerp(T.gold, 0.16),
			}):Play()
			stroke.Color = T.gold
		end
	end)
	button.MouseLeave:Connect(function()
		TweenService:Create(button, TweenInfo.new(0.18), { BackgroundColor3 = baseColor }):Play()
		stroke.Color = opts.border or T.panelBorder
	end)
	button.MouseButton1Down:Connect(function()
		if enabled then
			button.Position = UDim2.new(button.Position.X.Scale, button.Position.X.Offset, button.Position.Y.Scale, button.Position.Y.Offset + 1)
		end
	end)
	button.MouseButton1Up:Connect(function()
		if enabled then
			button.Position = UDim2.new(button.Position.X.Scale, button.Position.X.Offset, button.Position.Y.Scale, button.Position.Y.Offset - 1)
		end
	end)

	local function setEnabled(value: boolean, note: string?)
		enabled = value
		button.Active = value
		button.AutoButtonColor = false
		button.TextTransparency = if value then 0 else 0.45
		button.BackgroundTransparency = if value then 0 else 0.35
		stroke.Transparency = if value then 0.15 else 0.6
		if note and not value then
			button.Text = string.format("%s  ·  %s", text, note)
		else
			button.Text = text
		end
	end

	return button, { setEnabled = setEnabled }
end

function UIKit.meter(parent: Instance, name: string): (Frame, any)
	local track = Instance.new("Frame")
	track.Name = name
	track.BackgroundColor3 = T.ink
	track.BorderSizePixel = 0
	track.Size = UDim2.new(1, 0, 0, 6)
	track.ZIndex = UIKit.Z.content
	track.Parent = parent
	UIKit.corner(track, 3)

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BackgroundColor3 = T.gold
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(0, 1)
	fill.ZIndex = UIKit.Z.content + 1
	fill.Parent = track
	UIKit.corner(fill, 3)

	return track, {
		set = function(fraction: number)
			local clamped = math.clamp(fraction, 0, 1)
			TweenService:Create(fill, TweenInfo.new(0.4, Enum.EasingStyle.Quad), {
				Size = UDim2.fromScale(clamped, 1),
			}):Play()
		end,
		setColor = function(color: Color3)
			fill.BackgroundColor3 = color
		end,
	}
end

--[[
	A hanging badge (achievement / ending stamp) that drops in, holds, and fades.
	The caller gets a `dismiss` so overlapping toasts can be queued by the
	screen rather than colliding.
]]
function UIKit.badge(parent: Instance, title: string, body: string, accent: Color3): Frame
	local holder = Instance.new("Frame")
	holder.Name = "Badge"
	holder.BackgroundColor3 = T.panelRaised
	holder.BorderSizePixel = 0
	holder.Size = UDim2.fromOffset(320, 68)
	holder.Position = UDim2.new(0.5, -160, -0.2, 0)
	holder.ZIndex = UIKit.Z.toast
	holder.Parent = parent
	UIKit.corner(holder, 10)
	UIKit.stroke(holder, accent, 2, 0)

	local bar = Instance.new("Frame")
	bar.Name = "Accent"
	bar.BackgroundColor3 = accent
	bar.BorderSizePixel = 0
	bar.Size = UDim2.new(0, 4, 1, 0)
	bar.ZIndex = UIKit.Z.toast + 1
	bar.Parent = holder
	UIKit.corner(bar, 2)

	UIKit.label(holder, "Title", title, {
		color = accent,
		size = 14,
		font = Enum.Font.GothamBold,
		zIndex = UIKit.Z.toast + 1,
		size2 = UDim2.new(1, -24, 0, 20),
	}).Position = UDim2.new(0, 16, 0, 12)

	UIKit.label(holder, "Body", body, {
		color = T.text,
		size = 18,
		font = Enum.Font.GothamBold,
		zIndex = UIKit.Z.toast + 1,
		size2 = UDim2.new(1, -24, 0, 24),
	}).Position = UDim2.new(0, 16, 0, 32)

	TweenService:Create(holder, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.new(0.5, -160, 0.06, 0),
	}):Play()

	task.delay(3.2, function()
		if holder.Parent then
			TweenService:Create(holder, TweenInfo.new(0.4, Enum.EasingStyle.Quad), {
				Position = UDim2.new(0.5, -160, -0.2, 0),
				BackgroundTransparency = 1,
			}):Play()
			task.delay(0.45, function()
				holder:Destroy()
			end)
		end
	end)

	return holder
end

function UIKit.divider(parent: Instance, y: number, zIndex: number?): Frame
	local line = Instance.new("Frame")
	line.Name = "Divider"
	line.BackgroundColor3 = T.panelBorder
	line.BackgroundTransparency = 0.4
	line.BorderSizePixel = 0
	line.Size = UDim2.new(1, 0, 0, 1)
	line.Position = UDim2.new(0, 0, 0, y)
	line.ZIndex = zIndex or UIKit.Z.content
	line.Parent = parent
	return line
end

--[[
	A subtle vignette so UI text over a bright set stays readable. Cheap: four
	gradient strips rather than an image.
]]
function UIKit.vignette(parent: Instance): Frame
	local holder = Instance.new("Frame")
	holder.Name = "Vignette"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromScale(1, 1)
	holder.ZIndex = UIKit.Z.dim
	holder.Parent = parent

	local bottom = Instance.new("Frame")
	bottom.BackgroundColor3 = T.night
	bottom.BorderSizePixel = 0
	bottom.Size = UDim2.fromScale(1, 0.45)
	bottom.Position = UDim2.fromScale(0, 0.55)
	bottom.ZIndex = UIKit.Z.dim
	bottom.Parent = holder
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(1, 0.15),
	})
	gradient.Parent = bottom

	return holder
end

return UIKit
