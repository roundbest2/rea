--!nonstrict
--[[
	StickFigure
	===========

	Draws the cast out of plain Frames. Every character is seven rounded
	rectangles and a circle: thick ink lines, one accent band at the waist, no
	faces. All of it is built in code — no imported meshes, textures or audio.

	GEOMETRY
	--------
	The body is laid out in a normalised box: 0 is the top of the container, 1 is
	the bottom. Limbs are anchored at their *joint* (shoulder / hip) and rotated
	around it, using:

	    centre = joint + (sin θ, cos θ) · length/2

	so θ = 0 hangs straight down, positive θ swings to the right, and 180 points
	straight up. That one formula is why the poses below are readable numbers
	instead of hand-tuned offsets.

	USAGE
	  local figure = StickFigure.new(frame, { name = "Rook", color = ..., accent = ... })
	  figure:setPose("crouch")
	  figure:startIdle(seed)
]]

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Palette = require(script.Parent.Palette)

local StickFigure = {}
StickFigure.__index = StickFigure

local BODY_PX = 12
local LIMB_PX = 9
local NECK_PX = 6

-- Vertical layout, in container-height fractions.
local HEAD_D = 0.13
local HEAD_TOP = 0.05
local TORSO_LEN_IDLE = 0.30
local LEG_LEN = 0.34
local ARM_LEN = 0.26

local POSES = {
	idle = { torsoLen = TORSO_LEN_IDLE, legs = { -8, 8 }, arms = { 6, -6 }, headD = HEAD_D },
	reach = { torsoLen = 0.30, legs = { -14, 10 }, arms = { 158, -24 }, headD = HEAD_D },
	crouch = { torsoLen = 0.21, legs = { -52, 52 }, arms = { 34, -22 }, headD = HEAD_D },
	run = { torsoLen = 0.28, legs = { -38, 26 }, arms = { 52, -48 }, headD = HEAD_D },
	shrug = { torsoLen = 0.30, legs = { -10, 10 }, arms = { 78, -78 }, headD = HEAD_D },
	fall = { torsoLen = 0.26, legs = { -66, 54 }, arms = { 128, -122 }, headD = HEAD_D },
	sit = { torsoLen = 0.29, legs = { -74, 74 }, arms = { 16, -16 }, headD = HEAD_D },
}

StickFigure.poses = POSES

local function rounded(frame: Frame, radius: UDim): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius
	corner.Parent = frame
	return corner
end

local function newBar(parent: Instance, name: string, thicknessPx: number, color: Color3): Frame
	local bar = Instance.new("Frame")
	bar.Name = name
	bar.BackgroundColor3 = color
	bar.BorderSizePixel = 0
	bar.AnchorPoint = Vector2.new(0.5, 0.5)
	bar.Parent = parent
	rounded(bar, UDim.new(1, 0))
	bar:SetAttribute("ThicknessPx", thicknessPx)
	return bar
end

--[[
	Places one limb. `joint` is in container-scale fractions; `angleDeg` is
	measured from straight-down. `length` is a fraction of container height.
]]
local function placeLimb(bar: Frame, jointX: number, jointY: number, length: number, angleDeg: number, thicknessPx: number)
	local radians = math.rad(angleDeg)
	local halfX = math.sin(radians) * length / 2
	local halfY = math.cos(radians) * length / 2

	bar.Size = UDim2.new(0, thicknessPx, length, 0)
	bar.Position = UDim2.fromScale(jointX + halfX, jointY + halfY)
	bar.Rotation = -angleDeg
end

function StickFigure.new(container: GuiObject, options: any): any
	local self = setmetatable({}, StickFigure)

	local color = options.color or Palette.theme.ink
	local accent = options.accent or Palette.theme.gold
	local label = options.name or "Figure"

	local root = Instance.new("Frame")
	root.Name = "Figure_" .. label
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.ZIndex = 2
	root.Parent = container

	self.root = root
	self.color = color
	self.accent = accent
	self.characterName = label
	self.pose = "idle"

	self.head = Instance.new("Frame")
	self.head.Name = "Head"
	self.head.BackgroundColor3 = color
	self.head.BorderSizePixel = 0
	self.head.AnchorPoint = Vector2.new(0.5, 0.5)
	self.head.ZIndex = 3
	self.head.Parent = root
	rounded(self.head, UDim.new(1, 0))

	self.neck = newBar(root, "Neck", NECK_PX, color)
	self.torso = newBar(root, "Torso", BODY_PX, color)
	self.armLeft = newBar(root, "ArmLeft", LIMB_PX, color)
	self.armRight = newBar(root, "ArmRight", LIMB_PX, color)
	self.legLeft = newBar(root, "LegLeft", LIMB_PX, color)
	self.legRight = newBar(root, "LegRight", LIMB_PX, color)

	self.belt = Instance.new("Frame")
	self.belt.Name = "Belt"
	self.belt.BackgroundColor3 = accent
	self.belt.BorderSizePixel = 0
	self.belt.AnchorPoint = Vector2.new(0.5, 0.5)
	self.belt.ZIndex = 4
	self.belt.Parent = root
	rounded(self.belt, UDim.new(1, 0))

	self:setPose("idle")
	return self
end

--[[
	Applies a pose. `scale` lets the caller shrink the figure without changing
	the proportions (used for background actors).
]]
function StickFigure:setPose(poseName: string, scale: number?)
	local pose = POSES[poseName] or POSES.idle
	local s = scale or 1
	self.pose = poseName
	self.scale = s

	local headD = pose.headD * s
	local headTop = HEAD_TOP * (1 - s) * 0.5 + HEAD_TOP * s
	local headCY = headTop + headD / 2
	local shoulderY = headTop + headD + 0.03 * s
	local torsoLen = pose.torsoLen * s
	local hipY = shoulderY + torsoLen

	self.head.Size = UDim2.new(0, 0, headD * 0.62, 0)
	-- Keep the head circular-ish: width in pixels from the container height is
	-- handled by the Shape/UICorner pair, so use a square in pixel terms.
	local heightPx = self.root.AbsoluteSize.Y
	if heightPx > 0 then
		self.head.Size = UDim2.new(0, math.floor(headD * heightPx * 0.78), 0, math.floor(headD * heightPx))
	else
		self.head.Size = UDim2.new(0.09, 0, headD, 0)
	end
	self.head.Position = UDim2.fromScale(0.5, headCY)

	self.neck.Size = UDim2.new(0, NECK_PX, math.max(0.005, shoulderY - (headCY + headD / 2)), 0)
	self.neck.Position = UDim2.fromScale(0.5, (headCY + headD / 2 + shoulderY) / 2)

	self.torso.Size = UDim2.new(0, BODY_PX, torsoLen, 0)
	self.torso.Position = UDim2.fromScale(0.5, shoulderY + torsoLen / 2)

	self.belt.Size = UDim2.new(0, math.floor(BODY_PX * 2.4), 0, 4)
	self.belt.Position = UDim2.fromScale(0.5, hipY - 0.03 * s)

	placeLimb(self.legLeft, 0.487, hipY, LEG_LEN * s, pose.legs[1], LIMB_PX)
	placeLimb(self.legRight, 0.513, hipY, LEG_LEN * s, pose.legs[2], LIMB_PX)
	placeLimb(self.armLeft, 0.482, shoulderY + 0.02 * s, ARM_LEN * s, pose.arms[1], LIMB_PX)
	placeLimb(self.armRight, 0.518, shoulderY + 0.02 * s, ARM_LEN * s, pose.arms[2], LIMB_PX)

	self.joints = {
		hipY = hipY,
		shoulderY = shoulderY,
		headCY = headCY,
		headD = headD,
		scale = s,
	}
end

--[[
	A slow breathing loop. Called with a seed so three figures on screen do not
	bob in lockstep.
]]
function StickFigure:startIdle(seed: number?)
	local random = Random.new(seed or 1)
	local period = random:NextNumber(2.6, 3.8)
	local phase = random:NextNumber(0, math.pi * 2)
	local startedAt = os.clock()

	self.idleConnection = RunService.Heartbeat:Connect(function()
		local joints = self.joints
		if joints == nil then
			return
		end
		local t = (os.clock() - startedAt) / period * math.pi * 2 + phase
		local bob = math.sin(t) * 0.006 * (joints.scale or 1)
		local sway = math.sin(t * 0.5) * 2.2

		self.head.Position = UDim2.fromScale(0.5, joints.headCY + bob)
		self.armLeft.Rotation = -(POSES[self.pose].arms[1] + sway)
		self.armRight.Rotation = -(POSES[self.pose].arms[2] + sway)
	end)
end

function StickFigure:stopIdle()
	if self.idleConnection then
		self.idleConnection:Disconnect()
		self.idleConnection = nil
	end
end

--[[
	Pose change with a short cross-fade.

	`setPose` positions every joint immediately, which snaps between poses. A
	tween would need numeric endpoints for every joint, and the layout is computed
	from the pose table rather than stored, so instead this dips the figure and
	swaps at the bottom of the dip: cheap, and it reads as a motion cue rather
	than a teleport.

	Rapid calls cannot stack: any dip already in flight is cancelled first. Pass
	duration 0 for reduced motion — StoryScreen does, via applySettings.
]]
function StickFigure:animateTo(poseName: string, duration: number?)
	if self.pose == poseName and self.poseTween == nil then
		return
	end
	local seconds = duration or 0.25
	if seconds <= 0 or self.root == nil or self.root.Parent == nil then
		self:setPose(poseName)
		return
	end
	if self.poseTween then
		self.poseTween:Cancel()
		self.poseTween = nil
	end
	local basePosition = self.basePosition or self.root.Position
	self.basePosition = basePosition

	self.poseTween = TweenService:Create(
		self.root,
		TweenInfo.new(seconds * 0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Position = basePosition + UDim2.fromOffset(0, 6) }
	)
	self.poseTween:Play()
	task.delay(seconds * 0.5, function()
		if self.root == nil or self.root.Parent == nil then
			return
		end
		self:setPose(poseName)
		local back = TweenService:Create(
			self.root,
			TweenInfo.new(seconds * 0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = basePosition }
		)
		back:Play()
	end)
end

function StickFigure:destroy()
	if self.poseTween then
		self.poseTween:Cancel()
		self.poseTween = nil
	end
	self:stopIdle()
	if self.root then
		self.root:Destroy()
	end
end

return StickFigure
