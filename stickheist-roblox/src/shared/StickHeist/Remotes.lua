--!strict
--[[
	Remotes
	=======

	The single place that names the client/server channels, so a typo can never
	silently create a second, orphaned remote.

	TRUST MODEL
	-----------
	The client is a dumb terminal. It sends *intent* — "choose option 2", "retry",
	"start a new run" — and the server decides everything: which scene, what the
	inventory is, which endings exist, which achievements fired. Every payload the
	server accepts is validated in Server/StoryService.lua. Nothing the client
	sends is persisted without the server having computed it itself.

	CHANNELS
	--------
	RemoteFunction  RequestState   -> full state (profile summary, current scene)
	RemoteEvent     Choose         (index)
	RemoteEvent     Retry          ()
	RemoteEvent     StartRun       ()
	RemoteEvent     SettingChanged (settingName, value)
	RemoteEvent     StateChanged   (state)     server -> client, authoritative
	RemoteEvent     Toast          (kind, title, body)
]]

local Remotes = {}

Remotes.FOLDER_NAME = "StickHeistRemotes"

Remotes.RequestState = "RequestState"
Remotes.Choose = "Choose"
Remotes.Retry = "Retry"
Remotes.StartRun = "StartRun"
Remotes.SettingChanged = "SettingChanged"
Remotes.StateChanged = "StateChanged"
Remotes.Toast = "Toast"

-- Which names are RemoteEvents and which are RemoteFunctions. Server creates,
-- client waits; keeping the kinds in one table means they cannot disagree.
Remotes.kinds = {
	[Remotes.RequestState] = "RemoteFunction",
	[Remotes.Choose] = "RemoteEvent",
	[Remotes.Retry] = "RemoteEvent",
	[Remotes.StartRun] = "RemoteEvent",
	[Remotes.SettingChanged] = "RemoteEvent",
	[Remotes.StateChanged] = "RemoteEvent",
	[Remotes.Toast] = "RemoteEvent",
}

return Remotes
