--!nonstrict
--[[
	SetBuilder
	==========

	Turns a story node's `location` + `art` list into a flat backdrop made of
	Frames. Nothing is imported: buildings are rectangles, windows are smaller
	rectangles, rain is tall thin rectangles. This is the whole art direction.

	Every builder is deterministic — the same location and seed produce the same
	set — so a scene looks identical when you come back to it, which matters in a
	game about replaying the same night.

	PERFORMANCE
	-----------
	Backdrops are built once per scene and cached. Animated layers (rain, police
	lights, spotlight) return a `tick` function that the client calls from a
	single Heartbeat connection; the builder itself never creates loops. Counts
	are scaled by `quality` (1 = full, 0.5 = low) so phones don't melt.
]]

local Palette = require(script.Parent.Palette)

local SetBuilder = {}

local T = Palette.theme

local function newFrame(parent: Instance, name: string, color: Color3, transparency: number?): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = transparency or 0
	frame.BorderSizePixel = 0
	frame.Parent = parent
	return frame
end

local function gradient(frame: Frame, from: Color3, to: Color3, rotation: number?)
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(from, to)
	g.Rotation = rotation or 90
	g.Parent = frame
	return g
end

-- Deterministic RNG per set, so a location always looks the same.
local function rng(seed: number): Random
	return Random.new(seed)
end

local function hashString(value: string): number
	local hash = 2166136261
	for index = 1, #value do
		hash = bit32.bxor(hash, string.byte(value, index))
		hash = bit32.bmul(hash, 16777619)
	end
	return hash
end

-- ---------------------------------------------------------------------------
-- Shared pieces
-- ---------------------------------------------------------------------------

local function sky(parent: Frame, top: Color3, bottom: Color3)
	local skyFrame = newFrame(parent, "Sky", top)
	skyFrame.Size = UDim2.fromScale(1, 1)
	skyFrame.ZIndex = 1
	gradient(skyFrame, top, bottom)
	return skyFrame
end

--[[
	A city skyline behind everything: two parallax layers of building blocks,
	with a scattering of lit windows. `density` controls how many blocks.
]]
local function skyline(parent: Frame, seed: number, density: number, quality: number)
	local random = rng(seed)
	local layerFar = newFrame(parent, "SkylineFar", T.roof, 0)
	layerFar.Size = UDim2.fromScale(1, 0.55)
	layerFar.Position = UDim2.fromScale(0, 0.28)
	layerFar.ZIndex = 2

	local layerNear = newFrame(parent, "SkylineNear", T.nightSoft, 0)
	layerNear.Size = UDim2.fromScale(1, 0.42)
	layerNear.Position = UDim2.fromScale(0, 0.42)
	layerNear.ZIndex = 3

	for layerIndex, layer in ipairs({ layerFar, layerNear }) do
		local count = math.max(4, math.floor(density * quality * (if layerIndex == 1 then 9 else 6)))
		local x = -0.05
		for _ = 1, count do
			local width = random:NextNumber(0.07, 0.16)
			local height = random:NextNumber(0.3, 0.85) * (if layerIndex == 1 then 0.8 else 1)
			local block = newFrame(layer, "Block", if layerIndex == 1 then T.roof else T.nightSoft)
			block.Size = UDim2.fromScale(width, height)
			block.Position = UDim2.fromScale(x, 1 - height)
			block.ZIndex = layer.ZIndex
			-- Anchor blocks to the bottom of the layer.
			block.AnchorPoint = Vector2.new(0, 1)
			block.Position = UDim2.new(x, 0, 1, 0)

			if layerIndex == 2 and quality >= 1 then
				local windows = random:NextInteger(2, 5)
				for _ = 1, windows do
					local lit = random:NextNumber() > 0.45
					local window = newFrame(block, "Window", if lit then T.windowGlow else T.inkSoft)
					window.BackgroundTransparency = if lit then 0.15 else 0.55
					window.Size = UDim2.fromScale(random:NextNumber(0.12, 0.25), random:NextNumber(0.04, 0.09))
					window.Position = UDim2.fromScale(random:NextNumber(0.1, 0.7), random:NextNumber(0.1, 0.8))
					window.ZIndex = block.ZIndex + 1
				end
			end

			x += width + random:NextNumber(0.01, 0.05)
		end
	end
end

local function ground(parent: Frame, color: Color3, height: number)
	local floor = newFrame(parent, "Ground", color)
	floor.Size = UDim2.fromScale(1, height)
	floor.Position = UDim2.fromScale(0, 1 - height)
	floor.ZIndex = 4
	gradient(floor, color:Lerp(T.ink, 0.35), color, 90)
	return floor
end

local function moon(parent: Frame)
	local disc = newFrame(parent, "Moon", T.moon)
	disc.Size = UDim2.fromScale(0.05, 0.09)
	disc.Position = UDim2.fromScale(0.78, 0.1)
	disc.ZIndex = 2
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = disc

	local halo = newFrame(parent, "MoonHalo", T.moon, 0.86)
	halo.Size = UDim2.fromScale(0.12, 0.22)
	halo.Position = UDim2.fromScale(0.745, 0.035)
	halo.ZIndex = 1
	local haloCorner = Instance.new("UICorner")
	haloCorner.CornerRadius = UDim.new(1, 0)
	haloCorner.Parent = halo
end

local function pillars(parent: Frame, count: number, color: Color3, y: number, height: number)
	for index = 1, count do
		local pillar = newFrame(parent, "Pillar", color, 0.05)
		pillar.Size = UDim2.fromScale(0.02, height)
		pillar.Position = UDim2.fromScale(index / (count + 1), y)
		pillar.ZIndex = 4
	end
end

-- ---------------------------------------------------------------------------
-- Locations
-- ---------------------------------------------------------------------------

local builders: { [string]: (parent: Frame, seed: number, quality: number) -> () } = {}

builders.plaza = function(parent, seed, quality)
	sky(parent, T.night, T.dusk)
	moon(parent)
	skyline(parent, seed, 1, quality)
	ground(parent, T.alley, 0.22)

	-- The Trust's facade: tall, glassy, and smug.
	local tower = newFrame(parent, "Tower", T.nightSoft)
	tower.Size = UDim2.fromScale(0.44, 0.62)
	tower.Position = UDim2.fromScale(0.3, 0.16)
	tower.ZIndex = 4
	gradient(tower, T.nightSoft, T.brick, 90)

	local random = rng(seed + 7)
	for row = 1, 7 do
		for column = 1, 5 do
			local lit = random:NextNumber() > 0.62
			local window = newFrame(tower, "Window", if lit then T.windowGlow else T.inkSoft, if lit then 0.25 else 0.7)
			window.Size = UDim2.fromScale(0.14, 0.06)
			window.Position = UDim2.fromScale(0.06 + (column - 1) * 0.19, 0.05 + (row - 1) * 0.13)
			window.ZIndex = 5
		end
	end

	pillars(parent, 4, T.brickLit, 0.62, 0.16)
end

builders.bay = function(parent, seed, quality)
	sky(parent, T.night, T.alley)
	skyline(parent, seed + 3, 0.7, quality)
	ground(parent, T.alley, 0.3)

	-- The bay door: a big corrugated rectangle with an open strip at the bottom.
	local door = newFrame(parent, "BayDoor", T.brick)
	door.Size = UDim2.fromScale(0.6, 0.42)
	door.Position = UDim2.fromScale(0.2, 0.3)
	door.ZIndex = 4

	for index = 1, 9 do
		local slat = newFrame(door, "Slat", T.brickLit, 0.35)
		slat.Size = UDim2.fromScale(1, 0.012)
		slat.Position = UDim2.fromScale(0, index / 10)
		slat.ZIndex = 5
	end

	local opening = newFrame(parent, "Opening", T.night, 0)
	opening.Size = UDim2.fromScale(0.56, 0.09)
	opening.Position = UDim2.fromScale(0.22, 0.63)
	opening.ZIndex = 6
	gradient(opening, T.windowGlow, T.night, 90)

	-- FRAGILE (FRANKIE) boxes.
	local random = rng(seed + 11)
	for index = 1, math.floor(6 * quality) do
		local box = newFrame(parent, "Box", T.orange, 0.25)
		box.Size = UDim2.fromScale(random:NextNumber(0.05, 0.09), random:NextNumber(0.07, 0.12))
		box.Position = UDim2.fromScale(random:NextNumber(0.05, 0.9), random:NextNumber(0.78, 0.86))
		box.ZIndex = 5
	end
end

builders.breakroom = function(parent, seed, quality)
	sky(parent, T.inkSoft, T.brick)
	ground(parent, T.brick, 0.18)

	local wall = newFrame(parent, "Wall", T.brick)
	wall.Size = UDim2.fromScale(1, 0.8)
	wall.Position = UDim2.fromScale(0, 0)
	wall.ZIndex = 2
	gradient(wall, T.brickLit, T.brick, 90)

	-- Cabinet, fridge, and the cat poster.
	local cabinet = newFrame(parent, "Cabinet", T.brickLit)
	cabinet.Size = UDim2.fromScale(0.22, 0.3)
	cabinet.Position = UDim2.fromScale(0.08, 0.5)
	cabinet.ZIndex = 4

	local fridge = newFrame(parent, "Fridge", T.paper, 0.25)
	fridge.Size = UDim2.fromScale(0.16, 0.42)
	fridge.Position = UDim2.fromScale(0.72, 0.4)
	fridge.ZIndex = 4

	local poster = newFrame(parent, "Poster", T.paper, 0.05)
	poster.Size = UDim2.fromScale(0.12, 0.17)
	poster.Position = UDim2.fromScale(0.46, 0.2)
	poster.ZIndex = 5

	local cat = newFrame(poster, "Cat", T.ink)
	cat.Size = UDim2.fromScale(0.5, 0.4)
	cat.Position = UDim2.fromScale(0.25, 0.18)
	cat.ZIndex = 6
	local catCorner = Instance.new("UICorner")
	catCorner.CornerRadius = UDim.new(1, 0)
	catCorner.Parent = cat

	if quality >= 1 then
		local random = rng(seed + 5)
		for _ = 1, 6 do
			local crumb = newFrame(parent, "Crumb", T.inkSoft, 0.4)
			crumb.Size = UDim2.fromScale(0.004, 0.006)
			crumb.Position = UDim2.fromScale(random:NextNumber(0.1, 0.9), random:NextNumber(0.84, 0.92))
			crumb.ZIndex = 5
		end
	end
end

builders.lift = function(parent, seed, quality)
	sky(parent, T.ink, T.inkSoft)

	local shaft = newFrame(parent, "Shaft", T.nightSoft)
	shaft.Size = UDim2.fromScale(0.7, 1)
	shaft.Position = UDim2.fromScale(0.15, 0)
	shaft.ZIndex = 2
	gradient(shaft, T.ink, T.panelRaised, 90)

	for index = 1, 12 do
		local rung = newFrame(parent, "Rung", T.panelBorder, 0.4)
		rung.Size = UDim2.fromScale(0.02, 0.006)
		rung.Position = UDim2.fromScale(0.9, index / 13)
		rung.ZIndex = 3
	end

	local cable = newFrame(parent, "Cable", T.panelBorder, 0.2)
	cable.Size = UDim2.fromScale(0.004, 1)
	cable.Position = UDim2.fromScale(0.5, 0)
	cable.ZIndex = 3

	if quality >= 1 then
		local random = rng(seed + 2)
		for _ = 1, 10 do
			local fleck = newFrame(parent, "Fleck", T.panelBorder, 0.75)
			fleck.Size = UDim2.fromScale(0.002, 0.004)
			fleck.Position = UDim2.fromScale(random:NextNumber(0.2, 0.8), random:NextNumber(0, 1))
			fleck.ZIndex = 3
		end
	end
end

builders.records = function(parent, seed, quality)
	sky(parent, T.inkSoft, T.brick)
	ground(parent, T.brick, 0.12)

	local random = rng(seed + 13)
	-- Filing cabinets in a long row, receding.
	for index = 1, 9 do
		local height = 0.24 + random:NextNumber(0, 0.06)
		local cabinet = newFrame(parent, "Cabinet", T.brickLit:Lerp(T.ink, random:NextNumber(0.1, 0.45)))
		cabinet.Size = UDim2.fromScale(0.1, height)
		cabinet.Position = UDim2.fromScale(0.02 + (index - 1) * 0.108, 0.88 - height)
		cabinet.ZIndex = 4

		for drawer = 1, 3 do
			local handle = newFrame(cabinet, "Handle", T.inkSoft, 0.2)
			handle.Size = UDim2.fromScale(0.3, 0.02)
			handle.Position = UDim2.fromScale(0.35, drawer / 4)
			handle.ZIndex = 5
		end
	end
end

builders.exec = function(parent, seed, quality)
	sky(parent, T.night, T.dusk)
	skyline(parent, seed + 17, 0.8, quality)
	ground(parent, T.brick, 0.16)

	-- Floor-to-ceiling window wall.
	local glass = newFrame(parent, "Glass", T.windowGlow, 0.82)
	glass.Size = UDim2.fromScale(0.92, 0.6)
	glass.Position = UDim2.fromScale(0.04, 0.1)
	glass.ZIndex = 3
	gradient(glass, T.dusk, T.night, 90)

	for index = 1, 5 do
		local mullion = newFrame(parent, "Mullion", T.inkSoft, 0.1)
		mullion.Size = UDim2.fromScale(0.006, 0.6)
		mullion.Position = UDim2.fromScale(0.04 + index * 0.153, 0.1)
		mullion.ZIndex = 4
	end

	local desk = newFrame(parent, "Desk", T.ink)
	desk.Size = UDim2.fromScale(0.4, 0.05)
	desk.Position = UDim2.fromScale(0.3, 0.66)
	desk.ZIndex = 5

	local chair = newFrame(parent, "Chair", T.inkSoft)
	chair.Size = UDim2.fromScale(0.1, 0.24)
	chair.Position = UDim2.fromScale(0.55, 0.44)
	chair.ZIndex = 5
end

builders.vault = function(parent, seed, quality)
	sky(parent, T.ink, T.inkSoft)

	local room = newFrame(parent, "VaultRoom", T.panelRaised)
	room.Size = UDim2.fromScale(0.94, 0.86)
	room.Position = UDim2.fromScale(0.03, 0.07)
	room.ZIndex = 2
	gradient(room, T.panel, T.ink, 90)

	local door = newFrame(parent, "VaultDoor", T.panelBorder)
	door.Size = UDim2.fromScale(0.3, 0.62)
	door.Position = UDim2.fromScale(0.05, 0.2)
	door.ZIndex = 3

	local wheel = newFrame(parent, "Wheel", T.goldDark)
	wheel.Size = UDim2.fromScale(0.09, 0.16)
	wheel.Position = UDim2.fromScale(0.155, 0.42)
	wheel.ZIndex = 4
	local wheelCorner = Instance.new("UICorner")
	wheelCorner.CornerRadius = UDim.new(1, 0)
	wheelCorner.Parent = wheel

	-- Shelves of bonds and a very small shoebox.
	local random = rng(seed + 19)
	for shelf = 1, 3 do
		local y = 0.35 + (shelf - 1) * 0.16
		local board = newFrame(parent, "Shelf", T.panelBorder, 0.1)
		board.Size = UDim2.fromScale(0.5, 0.01)
		board.Position = UDim2.fromScale(0.42, y)
		board.ZIndex = 4

		for item = 1, math.floor(6 * quality) do
			local bond = newFrame(parent, "Bond", T.gold, 0.35)
			bond.Size = UDim2.fromScale(0.012, 0.045)
			bond.Position = UDim2.fromScale(0.44 + (item - 1) * 0.07 + random:NextNumber(0, 0.02), y - 0.048)
			bond.ZIndex = 5
		end
	end

	local box = newFrame(parent, "Shoebox", T.paper, 0.1)
	box.Size = UDim2.fromScale(0.08, 0.05)
	box.Position = UDim2.fromScale(0.78, 0.52)
	box.ZIndex = 5
end

builders.roof = function(parent, seed, quality)
	sky(parent, T.night, T.violet:Lerp(T.night, 0.6))
	moon(parent)
	skyline(parent, seed + 23, 1, quality)
	ground(parent, T.roof, 0.2)

	local random = rng(seed + 29)
	for index = 1, math.floor(8 * quality) do
		local unit = newFrame(parent, "ACUnit", T.inkSoft)
		unit.Size = UDim2.fromScale(random:NextNumber(0.06, 0.11), random:NextNumber(0.05, 0.09))
		unit.Position = UDim2.fromScale(random:NextNumber(0.05, 0.88), random:NextNumber(0.7, 0.78))
		unit.ZIndex = 5
	end
end

builders.stairs = function(parent, seed, quality)
	sky(parent, T.ink, T.inkSoft)

	local random = rng(seed + 31)
	for index = 1, 14 do
		local step = newFrame(parent, "Step", T.brickLit:Lerp(T.ink, random:NextNumber(0, 0.5)))
		step.Size = UDim2.fromScale(0.7, 0.02)
		step.Position = UDim2.fromScale(0.15, 0.12 + index * 0.06)
		step.ZIndex = 3
	end

	local rail = newFrame(parent, "Rail", T.panelBorder, 0.15)
	rail.Size = UDim2.fromScale(0.005, 0.84)
	rail.Position = UDim2.fromScale(0.86, 0.12)
	rail.ZIndex = 4

	-- One dead light at the top, one at the bottom.
	for _, y in ipairs({ 0.16, 0.82 }) do
		local lamp = newFrame(parent, "Lamp", T.windowGlow, 0.5)
		lamp.Size = UDim2.fromScale(0.03, 0.02)
		lamp.Position = UDim2.fromScale(0.1, y)
		lamp.ZIndex = 4
	end
end

builders.lobby = function(parent, seed, quality)
	sky(parent, T.nightSoft, T.dusk)
	moon(parent)
	skyline(parent, seed + 37, 0.7, quality)
	ground(parent, T.paper, 0.25)

	-- Marble floor sheen.
	local sheen = newFrame(parent, "Sheen", T.paper, 0.85)
	sheen.Size = UDim2.fromScale(1, 0.18)
	sheen.Position = UDim2.fromScale(0, 0.82)
	sheen.ZIndex = 4
	gradient(sheen, T.paper, T.inkSoft, 90)

	-- Revolving door.
	local door = newFrame(parent, "RevolvingDoor", T.windowGlow, 0.65)
	door.Size = UDim2.fromScale(0.2, 0.3)
	door.Position = UDim2.fromScale(0.4, 0.52)
	door.ZIndex = 5
	local doorCorner = Instance.new("UICorner")
	doorCorner.CornerRadius = UDim.new(1, 0)
	doorCorner.Parent = door

	pillars(parent, 5, T.paper, 0.3, 0.25)
end

builders.alley = function(parent, seed, quality)
	sky(parent, T.night, T.ink)

	-- Two buildings forming a canyon.
	local left = newFrame(parent, "LeftWall", T.brick)
	left.Size = UDim2.fromScale(0.3, 1)
	left.Position = UDim2.fromScale(0, 0)
	left.ZIndex = 3
	gradient(left, T.brick, T.ink, 0)

	local right = newFrame(parent, "RightWall", T.brick)
	right.Size = UDim2.fromScale(0.3, 1)
	right.Position = UDim2.fromScale(0.7, 0)
	right.ZIndex = 3
	gradient(right, T.brick, T.ink, 180)

	local random = rng(seed + 41)
	for index = 1, math.floor(7 * quality) do
		local brick = newFrame(left, "Brick", T.brickLit, 0.5)
		brick.Size = UDim2.fromScale(0.3, 0.01)
		brick.Position = UDim2.fromScale(random:NextNumber(0, 0.6), random:NextNumber(0, 1))
		brick.ZIndex = 4
	end

	-- The door that isn't on any plan.
	local door = newFrame(parent, "WarmDoor", T.windowGlow, 0.55)
	door.Size = UDim2.fromScale(0.1, 0.22)
	door.Position = UDim2.fromScale(0.45, 0.6)
	door.ZIndex = 5

	local light = newFrame(parent, "DoorLight", T.windowGlow, 0.85)
	light.Size = UDim2.fromScale(0.16, 0.22)
	light.Position = UDim2.fromScale(0.42, 0.52)
	light.ZIndex = 4

	ground(parent, T.alley, 0.14)
end

-- ---------------------------------------------------------------------------
-- Animated art layers
-- ---------------------------------------------------------------------------

type Tick = (dt: number) -> ()

local artLayers: { [string]: (parent: Frame, quality: number, motion: boolean) -> Tick? } = {}

artLayers.rain = function(parent: Frame, quality: number, motion: boolean): Tick?
	local count = math.floor(60 * quality)
	if count <= 0 then
		return nil
	end

	local drops: { Frame } = {}
	for index = 1, count do
		local drop = newFrame(parent, "Rain", T.paper, 0.72)
		drop.Size = UDim2.new(0, 1, 0.024, 0)
		drop.Position = UDim2.fromScale(math.random(), math.random())
		drop.ZIndex = 20
		drop.Rotation = 8
		table.insert(drops, drop)
	end

	if not motion then
		return nil
	end

	local random = Random.new(99)
	local speed: { number } = {}
	for index in ipairs(drops) do
		speed[index] = random:NextNumber(0.9, 1.8)
	end

	return function(dt: number)
		for index, drop in ipairs(drops) do
			local y = drop.Position.Y.Scale + speed[index] * dt * 0.9
			if y > 1.02 then
				y = -0.04
				drop.Position = UDim2.fromScale(math.random(), y)
			else
				drop.Position = UDim2.fromScale(drop.Position.X.Scale, y)
			end
		end
	end
end

artLayers.fog = function(parent: Frame, quality: number, motion: boolean): Tick?
	local count = math.floor(5 * quality)
	local wisps: { Frame } = {}
	for index = 1, count do
		local wisp = newFrame(parent, "Fog", T.paper, 0.93)
		wisp.Size = UDim2.fromScale(0.4, 0.16)
		wisp.Position = UDim2.fromScale((index / count) * 0.9 - 0.2, 0.62 + (index % 3) * 0.07)
		wisp.ZIndex = 15
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = wisp
		local fade = Instance.new("UIGradient")
		fade.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0.88),
			NumberSequenceKeypoint.new(1, 1),
		})
		fade.Parent = wisp
		table.insert(wisps, wisp)
	end

	if not motion then
		return nil
	end

	local random = Random.new(17)
	local speeds: { number } = {}
	for index in ipairs(wisps) do
		speeds[index] = random:NextNumber(0.008, 0.02)
	end

	return function(dt: number)
		for index, wisp in ipairs(wisps) do
			local x = wisp.Position.X.Scale + speeds[index] * dt
			if x > 1 then
				x = -0.4
			end
			wisp.Position = UDim2.fromScale(x, wisp.Position.Y.Scale)
		end
	end
end

artLayers.policeLights = function(parent: Frame, _quality: number, motion: boolean): Tick?
	local red = newFrame(parent, "RedWash", T.danger, 0.72)
	red.Size = UDim2.fromScale(1, 1)
	red.ZIndex = 18

	local blue = newFrame(parent, "BlueWash", T.cyan, 0.72)
	blue.Size = UDim2.fromScale(1, 1)
	blue.ZIndex = 19

	if not motion then
		red.BackgroundTransparency = 0.8
		blue.BackgroundTransparency = 0.85
		return nil
	end

	local clock = 0
	return function(dt: number)
		clock += dt
		local phase = math.sin(clock * 2.6)
		red.BackgroundTransparency = 0.72 + math.max(0, phase) * 0.22
		blue.BackgroundTransparency = 0.72 + math.max(0, -phase) * 0.22
	end
end

artLayers.spotlight = function(parent: Frame, _quality: number, motion: boolean): Tick?
	local beam = newFrame(parent, "SpotBeam", T.spot, 0.88)
	beam.Size = UDim2.fromScale(0.5, 1)
	beam.Position = UDim2.fromScale(0.25, 0)
	beam.ZIndex = 17
	local g = Instance.new("UIGradient")
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.82),
		NumberSequenceKeypoint.new(1, 1),
	})
	g.Rotation = 90
	g.Parent = beam

	if not motion then
		return nil
	end
	local clock = 0
	return function(dt: number)
		clock += dt
		beam.Position = UDim2.fromScale(0.22 + math.sin(clock * 0.4) * 0.06, 0)
	end
end

artLayers.crane = function(parent: Frame, quality: number, _motion: boolean): Tick?
	if quality < 0.5 then
		return nil
	end
	local mast = newFrame(parent, "CraneMast", T.panelBorder, 0.05)
	mast.Size = UDim2.fromScale(0.012, 0.9)
	mast.Position = UDim2.fromScale(0.9, 0.05)
	mast.ZIndex = 6

	local arm = newFrame(parent, "CraneArm", T.panelBorder, 0.05)
	arm.Size = UDim2.fromScale(0.55, 0.02)
	arm.Position = UDim2.fromScale(0.62, 0.08)
	arm.ZIndex = 6

	local cable = newFrame(parent, "CraneCable", T.inkSoft, 0.1)
	cable.Size = UDim2.new(0, 1, 0.28, 0)
	cable.Position = UDim2.fromScale(0.36, 0.09)
	cable.ZIndex = 6

	return nil
end

artLayers.crowd = function(parent: Frame, quality: number, _motion: boolean): Tick?
	local random = Random.new(61)
	for index = 1, math.floor(7 * quality) do
		local person = newFrame(parent, "CrowdFigure", T.ink, 0.15)
		person.Size = UDim2.new(0, 5, 0.1, 0)
		person.Position = UDim2.fromScale(0.1 + index * 0.1 + random:NextNumber(-0.02, 0.02), 0.66)
		person.ZIndex = 7

		local head = newFrame(person, "Head", T.ink)
		head.Size = UDim2.new(0, 9, 0, 9)
		head.Position = UDim2.fromScale(0.5, -0.35)
		head.AnchorPoint = Vector2.new(0.5, 0.5)
		head.ZIndex = 7
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = head
	end
	return nil
end

artLayers.cat = function(parent: Frame, _quality: number, motion: boolean): Tick?
	local cat = newFrame(parent, "AlleyCat", T.ink)
	cat.Size = UDim2.new(0, 26, 0, 12)
	cat.Position = UDim2.fromScale(0.72, 0.86)
	cat.ZIndex = 8

	local head = newFrame(cat, "CatHead", T.ink)
	head.Size = UDim2.new(0, 12, 0, 12)
	head.Position = UDim2.fromScale(0.92, -0.4)
	head.AnchorPoint = Vector2.new(0.5, 0.5)
	head.ZIndex = 8
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = head

	-- Two eyes. That is the whole cat. It is enough.
	for _, x in ipairs({ 0.85, 0.99 }) do
		local eye = newFrame(head, "Eye", T.windowGlow)
		eye.Size = UDim2.new(0, 2, 0, 2)
		eye.Position = UDim2.fromScale(x, 0.35)
		eye.ZIndex = 9
	end

	if not motion then
		return nil
	end
	local clock = 0
	return function(dt: number)
		clock += dt
		head.Rotation = math.sin(clock * 0.7) * 9
	end
end

artLayers.guards = function(parent: Frame, quality: number, _motion: boolean): Tick?
	local random = Random.new(73)
	for index = 1, math.floor(2 * quality) do
		local guard = newFrame(parent, "Guard", T.inkSoft, 0.1)
		guard.Size = UDim2.new(0, 7, 0.12, 0)
		guard.Position = UDim2.fromScale(0.2 + index * 0.5 + random:NextNumber(-0.03, 0.03), 0.66)
		guard.ZIndex = 7

		local head = newFrame(guard, "Head", T.inkSoft)
		head.Size = UDim2.new(0, 12, 0, 12)
		head.Position = UDim2.fromScale(0.5, -0.3)
		head.AnchorPoint = Vector2.new(0.5, 0.5)
		head.ZIndex = 7
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = head
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Public API
-- ---------------------------------------------------------------------------

export type Set = {
	root: Frame,
	tick: Tick?,
	destroy: () -> (),
}

--[[
	Builds a full set into `parent` (which should be the backdrop layer).
	Returns the root frame and an optional per-frame tick callback.
]]
function SetBuilder.build(parent: GuiObject, location: string, art: { string }?, options: any?): Set
	local opts = options or {}
	local quality = opts.quality or 1
	local motion = opts.motion ~= false
	local seed = hashString(location)

	local root = Instance.new("Frame")
	root.Name = "Set_" .. location
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.ClipsDescendants = true
	root.Parent = parent

	local builder = builders[location] or builders.plaza
	builder(root, seed, quality)

	local ticks: { Tick } = {}
	if art then
		for _, name in ipairs(art) do
			local layer = artLayers[name]
			if layer then
				local tick = layer(root, quality, motion)
				if tick then
					table.insert(ticks, tick)
				end
			end
		end
	end

	local set: Set = {
		root = root,
		destroy = function()
			root:Destroy()
		end,
	}

	if #ticks > 0 then
		set.tick = function(dt: number)
			for _, tick in ipairs(ticks) do
				tick(dt)
			end
		end
	end

	return set
end

function SetBuilder.knownLocations(): { string }
	local out = {}
	for name in pairs(builders) do
		table.insert(out, name)
	end
	table.sort(out)
	return out
end

function SetBuilder.knownArt(): { string }
	local out = {}
	for name in pairs(artLayers) do
		table.insert(out, name)
	end
	table.sort(out)
	return out
end

return SetBuilder
