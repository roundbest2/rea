--!strict
--[[
	Palette
	=======

	One place for every colour in the game. Keeping colours here (instead of
	scattered through screen code) means the whole UI can be re-themed by editing
	a single table, and it keeps the "night heist" look consistent between the
	world, the HUD and the ending gallery.

	Deliberately *not* a dependency of Story/Save/Achievements: those modules must
	stay pure so they can be unit-tested without Roblox APIs.
]]

local Palette = {}

Palette.theme = {
	-- Backdrop / night sky
	night = Color3.fromRGB(11, 15, 28),
	nightSoft = Color3.fromRGB(18, 24, 42),
	dusk = Color3.fromRGB(38, 30, 56),
	alley = Color3.fromRGB(22, 22, 28),
	brick = Color3.fromRGB(46, 38, 40),
	brickLit = Color3.fromRGB(62, 50, 52),
	roof = Color3.fromRGB(30, 32, 44),

	-- Light
	windowGlow = Color3.fromRGB(255, 214, 128),
	streetlamp = Color3.fromRGB(255, 236, 186),
	moon = Color3.fromRGB(226, 232, 255),
	spot = Color3.fromRGB(255, 255, 240),

	-- Ink (stick figures + outlines)
	ink = Color3.fromRGB(12, 12, 16),
	inkSoft = Color3.fromRGB(40, 40, 48),
	paper = Color3.fromRGB(242, 240, 232),

	-- Accents
	gold = Color3.fromRGB(250, 196, 64),
	goldDark = Color3.fromRGB(176, 126, 24),
	cyan = Color3.fromRGB(96, 214, 232),
	danger = Color3.fromRGB(232, 74, 74),
	safe = Color3.fromRGB(96, 200, 128),
	violet = Color3.fromRGB(150, 118, 232),
	orange = Color3.fromRGB(240, 138, 64),

	-- UI surfaces
	panel = Color3.fromRGB(16, 20, 34),
	panelRaised = Color3.fromRGB(26, 32, 52),
	panelBorder = Color3.fromRGB(58, 68, 96),
	text = Color3.fromRGB(236, 238, 246),
	textMuted = Color3.fromRGB(150, 158, 180),
	textDim = Color3.fromRGB(104, 112, 136),
}

-- Ending "grade" colours, keyed by the flourish used in the story data.
Palette.grade = {
	success = Palette.theme.gold,
	fail = Palette.theme.danger,
	secret = Palette.theme.violet,
	joke = Palette.theme.cyan,
}

-- Per-character ink colours for the three leads. These are *our* characters,
-- not anyone else's: a burglar in black, a safecracker in teal, a driver in amber.
Palette.character = {
	Rook = Color3.fromRGB(28, 28, 34),
	Juno = Color3.fromRGB(46, 120, 140),
	Pike = Color3.fromRGB(150, 92, 40),
}

return Palette
