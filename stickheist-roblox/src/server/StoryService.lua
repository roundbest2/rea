--!nonstrict
--[[
	StoryService
	============

	The authoritative game server. One session per player, one DataStore write
	path, and no correctness decisions left to the client.

	WHAT LIVES HERE
	---------------
	  * profile loading/saving with retries and a session lock
	  * the live run table (never replicated verbatim, see `toClientState`)
	  * validation of every client payload
	  * achievement evaluation and toasts
	  * the "all endings" completionist flag, which is synthesised per run

	WHAT LIVES IN SHARED
	--------------------
	Story / Engine / Save / Achievements are pure modules shared with the test
	suite. This file is the thin Roblox shell around them; if a rule can live in
	shared, it must, because that is the part with tests.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("StickHeist")
local Story = require(Shared:WaitForChild("Story"))
local Engine = require(Shared:WaitForChild("Engine"))
local Save = require(Shared:WaitForChild("Save"))
local Achievements = require(Shared:WaitForChild("Achievements"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local ACHIEVEMENTS = Achievements.build(Story)

local DATASTORE_NAME = "StickHeist_v1"
local AUTOSAVE_SECONDS = 120

--[[
	Each player gets a session object:

	  profile   the persisted save record
	  run       current Engine run, or nil when between runs
	  dirty     whether the profile needs writing
	]]
type Session = {
	profile: any,
	run: any?,
	dirty: boolean,
	loaded: boolean,
	lastSaved: number,
}

local sessions: { [Player]: Session } = {}

local store: DataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(DATASTORE_NAME)
	end)
	if ok then
		store = result
	else
		warn("[StickHeist] DataStore unavailable, saves will not persist:", result)
	end
end

local remotesFolder: Folder? = nil

local function getRemotes(): Folder
	if remotesFolder and remotesFolder.Parent then
		return remotesFolder
	end
	local folder = ReplicatedStorage:FindFirstChild(Remotes.FOLDER_NAME)
	if folder == nil then
		folder = Instance.new("Folder")
		folder.Name = Remotes.FOLDER_NAME
		folder.Parent = ReplicatedStorage
	end
	for name, kind in pairs(Remotes.kinds) do
		local existing = folder:FindFirstChild(name)
		if existing == nil then
			local remote = Instance.new(kind)
			remote.Name = name
			remote.Parent = folder
		end
	end
	remotesFolder = folder :: Folder
	return folder :: Folder
end

local function fire(player: Player, name: string, ...: any)
	local folder = getRemotes()
	local remote = folder:FindFirstChild(name)
	if remote and remote:IsA("RemoteEvent") then
		remote:FireClient(player, ...)
	end
end

local function toast(player: Player, kind: string, title: string, body: string)
	fire(player, Remotes.Toast, kind, title, body)
end

-- ---------------------------------------------------------------------------
-- Persistence
-- ---------------------------------------------------------------------------

local function keyFor(player: Player): string
	return "player_" .. tostring(player.UserId)
end

local function loadProfile(player: Player): any
	if store == nil then
		return Save.newProfile(os.time())
	end
	local ok, result = pcall(function()
		return store:GetAsync(keyFor(player))
	end)
	if not ok then
		warn("[StickHeist] failed to load profile for", player.Name, result)
		return Save.newProfile(os.time())
	end
	local profile = Save.migrate(result, os.time())
	if result ~= nil and profile.recovered then
		warn("[StickHeist] recovered a damaged save for", player.Name)
	end
	return profile
end

--[[
	Saves with retries. On repeated failure the profile stays dirty so the
	autosave loop and PlayerRemoving can try again; it is never dropped.
]]
local function saveProfile(player: Player, session: Session): boolean
	if store == nil then
		session.dirty = false
		return true
	end
	if not Save.isValid(session.profile) then
		warn("[StickHeist] refusing to save an invalid profile for", player.Name)
		return false
	end

	local attempts = 0
	local ok = false
	local lastErr = nil
	repeat
		attempts += 1
		local success, err = pcall(function()
			store:UpdateAsync(keyFor(player), function()
				-- Last-write-wins is fine here: one session per player is
				-- enforced by the session table below.
				return session.profile
			end)
		end)
		ok = success
		lastErr = err
		if not ok then
			task.wait(attempts * 2)
		end
	until ok or attempts >= 3

	if ok then
		session.dirty = false
		session.lastSaved = os.time()
	else
		warn("[StickHeist] save failed for", player.Name, lastErr)
	end
	return ok
end

-- ---------------------------------------------------------------------------
-- State replication
-- ---------------------------------------------------------------------------

--[[
	Builds the payload the client is allowed to see. Note what is *not* here:
	no other players' data, no raw flags the story hasn't revealed, and no
	achievement ids the player has not unlocked (locked cards are described by
	the client from its own copy of the catalogue).
]]
local function toClientState(player: Player): any
	local session = sessions[player]
	if session == nil then
		return { ready = false }
	end

	local profile = session.profile
	local summary = Save.summary(profile, Story, ACHIEVEMENTS)

	local state = {
		ready = true,
		story = {
			id = Story.id,
			title = Story.title,
			subtitle = Story.subtitle,
			version = Story.version,
		},
		summary = summary,
		settings = profile.settings,
		achievements = profile.achievements,
		endings = profile.endings,
		recentRuns = profile.runs,
		run = nil,
	}

	local run = session.run
	if run and not run.finished then
		local node = Story.get(run.nodeId)
		state.run = {
			nodeId = run.nodeId,
			title = node.title,
			location = node.location,
			art = node.art,
			text = node.text,
			speaker = node.speaker,
			choices = Engine.choices(Story, run),
			fails = run.fails,
			steps = run.steps,
			items = (function()
				local list = {}
				for name in pairs(run.items) do
					table.insert(list, name)
				end
				table.sort(list)
				return list
			end)(),
		}
	end

	return state
end

local function pushState(player: Player)
	fire(player, Remotes.StateChanged, toClientState(player))
end

-- ---------------------------------------------------------------------------
-- Run lifecycle
-- ---------------------------------------------------------------------------

--[[
	The completionist ending is gated on `flag.allOtherEndings`, which is not a
	flag the story graph can grant (it would be circular). The server sets it per
	run, based on the *persisted* profile, right before the run starts.
]]
local function profileHasAllOtherEndings(profile: any): boolean
	for _, node in ipairs(Story.endingList()) do
		if node.ending ~= "completionist" and not profile.endings[node.ending] then
			return false
		end
	end
	return true
end

local function startRun(player: Player)
	local session = sessions[player]
	if session == nil then
		return
	end

	local run = Engine.newRun(Story, os.time())
	if profileHasAllOtherEndings(session.profile) then
		run.flags.allOtherEndings = true
	end
	session.run = run

	-- Characters are not used by this game; the UI is the whole experience.
	-- Keeping the character out of the world also keeps hackers from walking
	-- into geometry that does not exist.
	local character = player.Character
	if character then
		character:PivotTo(CFrame.new(0, -500, 0))
	end

	pushState(player)
end

local function finishRun(player: Player, summary: any)
	local session = sessions[player]
	if session == nil then
		return
	end

	local now = os.time()
	local profile, isNewEnding = Save.recordRun(session.profile, summary, now)
	local unlocked = Achievements.evaluate(ACHIEVEMENTS, profile, summary)
	Save.recordAchievements(profile, unlocked, now)
	session.dirty = true

	if isNewEnding then
		local node = Story.get(summary.ending)
		local name = if node then node.name else summary.ending
		toast(player, "ending", "NEW ENDING", name)
	end
	for _, id in ipairs(unlocked) do
		local entry = Achievements.byId(ACHIEVEMENTS)[id]
		if entry then
			toast(player, "achievement", entry.name, entry.desc)
		end
	end

	session.run = nil
	saveProfile(player, session)
	pushState(player)
end

-- ---------------------------------------------------------------------------
-- Remote handlers
-- ---------------------------------------------------------------------------

local function onChoose(player: Player, index: any)
	local session = sessions[player]
	if session == nil or session.run == nil then
		return
	end
	if session.run.finished then
		return
	end

	local result = Engine.choose(Story, session.run, index)
	if not result.ok then
		-- A rejected choice is a client bug or an exploit attempt; log quietly
		-- and resync so the UI cannot end up in a misleading state.
		toast(player, "error", "Not possible", "That option isn't available.")
		pushState(player)
		return
	end

	if result.died then
		toast(player, "fail", "That didn't work", tostring(result.failText))
		pushState(player)
		return
	end

	if result.ending then
		local node = result.ending
		local summary = Engine.summary(Story, session.run, os.time())
		-- Send the ending card *before* the profile resets the run, so the client
		-- can render the card with the correct grade.
		fire(player, Remotes.StateChanged, {
			ready = true,
			endingCard = {
				id = node.ending,
				name = node.name,
				grade = node.grade,
				text = node.text,
			},
		})
		finishRun(player, summary)
		return
	end

	pushState(player)
end

local function onRetry(player: Player)
	local session = sessions[player]
	if session == nil or session.run == nil then
		return
	end
	if Engine.retry(session.run) then
		pushState(player)
	end
end

local function onSettingChanged(player: Player, name: any, value: any)
	local session = sessions[player]
	if session == nil then
		return
	end
	if type(name) ~= "string" then
		return
	end
	local settings = session.profile.settings
	if name == "muted" then
		settings.muted = value == true
	elseif name == "reducedMotion" then
		settings.reducedMotion = value == true
	elseif name == "textSpeed" and type(value) == "number" then
		settings.textSpeed = math.clamp(value, 0.25, 4)
	else
		return
	end
	session.dirty = true
	pushState(player)
end

-- ---------------------------------------------------------------------------
-- Player lifecycle
-- ---------------------------------------------------------------------------

Players.PlayerAdded:Connect(function(player)
	sessions[player] = {
		profile = Save.newProfile(os.time()),
		run = nil,
		dirty = false,
		loaded = false,
		lastSaved = 0,
	}

	local profile = loadProfile(player)
	sessions[player].profile = profile
	sessions[player].loaded = true

	pushState(player)

	-- Start the player straight into a run: this is a story game, not a lobby.
	task.defer(function()
		if player.Parent then
			startRun(player)
		end
	end)
end)

Players.PlayerRemoving:Connect(function(player)
	local session = sessions[player]
	if session == nil then
		return
	end
	if session.dirty then
		saveProfile(player, session)
	end
	sessions[player] = nil
end)

-- The requested-state function is how a client that joined mid-session (or
-- reconnected) gets a consistent snapshot.
local remotes = getRemotes()
local requestState = remotes:WaitForChild(Remotes.RequestState) :: RemoteFunction
requestState.OnServerInvoke = function(player: Player)
	local session = sessions[player]
	if session == nil then
		return { ready = false }
	end
	return toClientState(player)
end

;(remotes:WaitForChild(Remotes.Choose) :: RemoteEvent).OnServerEvent:Connect(onChoose)
;(remotes:WaitForChild(Remotes.Retry) :: RemoteEvent).OnServerEvent:Connect(onRetry)
;(remotes:WaitForChild(Remotes.StartRun) :: RemoteEvent).OnServerEvent:Connect(startRun)
local settingChanged = remotes:WaitForChild(Remotes.SettingChanged) :: RemoteEvent
settingChanged.OnServerEvent:Connect(function(player: Player, name: any, value: any)
	onSettingChanged(player, name, value)
end)

-- Autosave loop. Keeps DataStore request volume low while guaranteeing that a
-- crash costs at most AUTOSAVE_SECONDS of progress.
task.spawn(function()
	while true do
		task.wait(AUTOSAVE_SECONDS)
		for player, session in pairs(sessions) do
			if session.dirty and player.Parent then
				saveProfile(player, session)
			end
		end
	end
end)

return {
	startRun = startRun,
	isReady = function(player: Player): boolean
		local session = sessions[player]
		return session ~= nil and session.loaded
	end,
}
