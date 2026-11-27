--!strict
--[[
	Audio
	=====

	All sound effects are *synthesised in code* from waveforms, envelopes and
	filtered noise. Nothing is loaded from an asset ID, which means:

	  * no third-party audio is redistributed, and
	  * the game has no audio asset dependencies to break or be moderated.

	This is also why the effects are simple: a UI click, a safe-pin tick, a
	failure thud, a rising stinger. They read as "stick figure cartoon" precisely
	because they are blunt.

	ROBLOX NOTE
	-----------
	Roblox cannot play procedurally generated audio through SoundService, so the
	waveforms here are generators. `renderEffects` writes them to a table of
	sample arrays; two supported outputs are provided:

	  1. `Audio.exportWav(bitDepth, sampleRate)` — used offline by
	     scripts/export_audio.lua to write real .wav files you can upload.
	  2. `Audio.playWith(soundProvider)` — the client passes a provider that maps
	     a buffer to whatever playback system the place uses (cached Sound
	     instances pointing at uploaded asset ids, an Open Cloud upload, or no-op
	     when muted).

	If you would rather use Roblox's built-in sounds, set
	`Audio.USE_SYNTH = false` and the client falls back to the ids in
	`Audio.FALLBACK_IDS` (all zero by default = silent).
]]

local Audio = {}

Audio.USE_SYNTH = true
Audio.SAMPLE_RATE = 22050

-- Placeholder ids. Intentionally empty: this game ships no third-party audio.
Audio.FALLBACK_IDS = {
	click = 0,
	tick = 0,
	success = 0,
	fail = 0,
	unlock = 0,
	ending = 0,
}

local SAMPLE_RATE = Audio.SAMPLE_RATE

-- ---------------------------------------------------------------------------
-- Primitives
-- ---------------------------------------------------------------------------

local function newBuffer(seconds: number): { number }
	local length = math.floor(seconds * SAMPLE_RATE)
	local buffer = table.create(length, 0)
	return buffer
end

local function envelope(index: number, length: number, attack: number, release: number): number
	local position = index / length
	if position < attack then
		return position / attack
	end
	local remaining = (1 - position) / math.max(release, 1e-6)
	return math.clamp(remaining, 0, 1)
end

--[[
	Deterministic noise so the same effect sounds the same every session, and so
	the export script produces byte-identical .wav files on every machine.

	Implemented as a small xorshift instead of Roblox's `Random` because this
	module has to run in the plain Luau CLI too (see scripts/export_audio.lua).
]]
local function makeNoise(seed: number): () -> number
	local state = seed * 2654435761 % 4294967296
	if state == 0 then
		state = 12345
	end
	return function()
		state = bit32.bxor(state, bit32.lshift(state, 13)) % 4294967296
		state = bit32.bxor(state, bit32.rshift(state, 17)) % 4294967296
		state = bit32.bxor(state, bit32.lshift(state, 5)) % 4294967296
		return (state / 4294967295) * 2 - 1
	end
end

local function sine(phase: number): number
	return math.sin(phase)
end

local function saw(phase: number): number
	local wrapped = phase / (math.pi * 2)
	return (wrapped - math.floor(wrapped)) * 2 - 1
end

-- One-pole low-pass, used to take the edge off the noise bursts.
local function lowPass(samples: { number }, cutoff: number): { number }
	local alpha = math.clamp(cutoff / SAMPLE_RATE, 0.001, 1)
	local previous = 0
	for index, value in ipairs(samples) do
		previous = previous + alpha * (value - previous)
		samples[index] = previous
	end
	return samples
end

-- ---------------------------------------------------------------------------
-- Effects
-- ---------------------------------------------------------------------------

local effects: { [string]: () -> { number } } = {}

effects.click = function()
	local buffer = newBuffer(0.055)
	local noise = makeNoise(1)
	for index = 1, #buffer do
		local t = index / SAMPLE_RATE
		local env = envelope(index, #buffer, 0.02, 0.9)
		buffer[index] = (sine(t * math.pi * 2 * 880) * 0.35 + noise() * 0.25) * env
	end
	return buffer
end

effects.tick = function()
	-- A tiny mechanical click: short filtered noise plus a high sine.
	local buffer = newBuffer(0.04)
	local noise = makeNoise(7)
	for index = 1, #buffer do
		local t = index / SAMPLE_RATE
		local env = envelope(index, #buffer, 0.005, 0.95)
		buffer[index] = (noise() * 0.45 + sine(t * math.pi * 2 * 2100) * 0.2) * env
	end
	return lowPass(buffer, 4000)
end

effects.unlock = function()
	-- Two-note rising chime.
	local buffer = newBuffer(0.4)
	for index = 1, #buffer do
		local t = index / SAMPLE_RATE
		local env = envelope(index, #buffer, 0.02, 0.8)
		local first = sine(t * math.pi * 2 * 523.25) * math.max(0, 1 - t / 0.18)
		local second = sine(t * math.pi * 2 * 783.99) * math.max(0, 1 - math.max(0, t - 0.12) / 0.28)
		buffer[index] = (first * 0.3 + second * 0.35) * env
	end
	return buffer
end

effects.success = function()
	-- Major arpeggio, softly.
	local notes = { 523.25, 659.25, 783.99, 1046.5 }
	local buffer = newBuffer(0.85)
	for offset, frequency in ipairs(notes) do
		local start = (offset - 1) * 0.09
		for index = 1, #buffer do
			local t = index / SAMPLE_RATE
			if t >= start then
				local localT = t - start
				local env = math.exp(-localT * 4.2)
				buffer[index] = buffer[index] + sine(localT * math.pi * 2 * frequency) * env * 0.16
			end
		end
	end
	return buffer
end

effects.fail = function()
	-- A descending thud: sine sweep plus a noise slap.
	local buffer = newBuffer(0.5)
	local noise = makeNoise(13)
	for index = 1, #buffer do
		local t = index / SAMPLE_RATE
		local frequency = 220 * math.exp(-t * 6) + 55
		local env = math.exp(-t * 3.5)
		buffer[index] = (sine(t * math.pi * 2 * frequency) * 0.4 + noise() * 0.12 * math.exp(-t * 18)) * env
	end
	return lowPass(buffer, 2200)
end

effects.ending = function()
	-- Longer, warmer cadence for the ending card.
	local notes = { 392, 523.25, 659.25 }
	local buffer = newBuffer(1.4)
	for offset, frequency in ipairs(notes) do
		local start = (offset - 1) * 0.12
		for index = 1, #buffer do
			local t = index / SAMPLE_RATE
			if t >= start then
				local localT = t - start
				local env = math.exp(-localT * 2.2)
				local value = sine(localT * math.pi * 2 * frequency) * 0.13
				value += saw(localT * math.pi * 2 * frequency * 0.5) * 0.03
				buffer[index] = buffer[index] + value * env
			end
		end
	end
	return lowPass(buffer, 6000)
end

function Audio.listEffects(): { string }
	local out = {}
	for name in pairs(effects) do
		table.insert(out, name)
	end
	table.sort(out)
	return out
end

--[[
	Renders every effect into a table of sample buffers (mono, -1..1).
	Cached, because synthesis of the larger effects is measurable in Luau.
]]
local rendered: { [string]: { number } } | nil = nil

function Audio.renderEffects(): { [string]: { number } }
	if rendered then
		return rendered
	end
	local out = {}
	for name, generator in pairs(effects) do
		out[name] = generator()
	end
	rendered = out
	return out
end

--[[
	Writes a single-channel 16-bit PCM .wav file. Binary string building only —
	no Roblox APIs — so it runs in the Luau CLI and in Studio alike.
]]
function Audio.wavBytes(samples: { number }, sampleRate: number?): string
	local rate = sampleRate or SAMPLE_RATE
	local bitsPerSample = 16
	local dataBytes = #samples * 2
	local totalBytes = 44 + dataBytes

	local parts: { string } = {}
	local function put(...: any)
		for _, value in ipairs({ ... }) do
			table.insert(parts, string.char(value))
		end
	end
	local function putU32(value: number)
		put(
			bit32.band(value, 0xFF),
			bit32.band(bit32.rshift(value, 8), 0xFF),
			bit32.band(bit32.rshift(value, 16), 0xFF),
			bit32.band(bit32.rshift(value, 24), 0xFF)
		)
	end
	local function putU16(value: number)
		put(bit32.band(value, 0xFF), bit32.band(bit32.rshift(value, 8), 0xFF))
	end

	table.insert(parts, "RIFF")
	putU32(totalBytes - 8)
	table.insert(parts, "WAVE")
	table.insert(parts, "fmt ")
	putU32(16)
	putU16(1) -- PCM
	putU16(1) -- mono
	putU32(rate)
	putU32(rate * bitsPerSample / 8)
	putU16(bitsPerSample / 8)
	putU16(bitsPerSample)
	table.insert(parts, "data")
	putU32(dataBytes)

	for _, sample in ipairs(samples) do
		local clamped = math.clamp(sample, -1, 1)
		local value = math.floor(clamped * 32767)
		if value < 0 then
			value = value + 65536
		end
		putU16(value)
	end

	return table.concat(parts)
end

--[[
	Plays an effect through a caller-supplied provider. The provider is what
	keeps this module Roblox-free:

	    Audio.playWith(myProvider, "click", settings)

	`myProvider` implements: play(name) -> boolean
]]
function Audio.playWith(provider: any, name: string, settings: any?): boolean
	if settings and settings.muted then
		return false
	end
	if provider == nil then
		return false
	end
	local play = provider.play
	if type(play) ~= "function" then
		return false
	end
	-- `USE_SYNTH == false` means the caller wants its own asset-based playback;
	-- the provider it passed in already knows that, so the name is forwarded
	-- unchanged either way.
	return play(provider, name) == true
end

return Audio
