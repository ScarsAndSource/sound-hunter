--!nonstrict
-- The client's single copy of what the server has told it. Controllers and UI read from here and never from remotes.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Signal = require(Shared.Signal)
local Palette = require(Shared.Palette)

local State = {
	-- RoundState: phase, endsAt, modifier, alive, total, roster, zone
	Round = { phase = "Loading", endsAt = 0, modifier = "None", alive = 0, total = 0, roster = {} },
	-- Who I am right now. state: "Loading" | "Lobby" | "Alive" | "Ghost" | "Tutorial"
	Me = { id = 0, state = "Loading", colour = 1 },
	-- SelfState: private to this player
	Self = { bottles = 0, item = nil, itemUntil = 0, clapReadyAt = 0, strikeReadyAt = 0, fakes = 0, predicted = nil, outside = 0 },
	Profile = nil,
	Zone = nil,
	-- Applied settings. Profile.settings overwrites these when it arrives.
	Settings = {
		palette = "Normal", -- Normal | Deutan | Protan | Tritan
		soundCompass = false, -- on-screen direction arcs for players without audio
		reducedFlash = false,
		gentle = false, -- frightens less: see docs/art-direction.md
		captions = false, -- what there is to hear, in words
		cameraShake = 1, -- 0 to 1
		volume = 1,
		sensitivity = 1,
		quality = "Auto", -- Auto | High | Low
	},

	RoundChanged = Signal.new(), -- (round, previousPhase)
	MeChanged = Signal.new(), -- (me, placeMessage?)
	SelfChanged = Signal.new(), -- (self)
	ProfileChanged = Signal.new(), -- (profile)
	SettingsChanged = Signal.new(), -- (settings)
	ZoneChanged = Signal.new(), -- (zone or nil)
	NoiseHeard = Signal.new(), -- (NoiseEvent) once per event, including your own (event.w)
	Eliminated = Signal.new(), -- ({ id, by, cause, alive })
	ReplayReady = Signal.new(), -- ({ finalKill, nearMiss })
	ResultsReady = Signal.new(), -- (ResultsMessage)
	Toast = Signal.new(), -- ({ kind, title, body })
	LobbyPing = Signal.new(), -- (actorId)
	Snapshot = Signal.new(), -- (packed buffer), ghosts only
	Corrected = Signal.new(), -- (Vector3)
}

function State.Now(): number
	return workspace:GetServerTimeNow()
end

function State.RosterEntry(id: number?)
	for _, entry in State.Round.roster do
		if entry.id == id then
			return entry
		end
	end
	return nil
end

function State.SetSetting(key: string, value: any)
	State.Settings[key] = value
	if key == "palette" then
		Palette.Mode = value
	end
	State.SettingsChanged:Fire(State.Settings)
	Net.Fire("Act", "Settings", State.Settings)
end

-- Lets the tutorial, which runs entirely on the client, drive the same screens as a real round.
function State.SetMe(partial, message)
	for key, value in partial do
		State.Me[key] = value
	end
	State.MeChanged:Fire(State.Me, message)
end

function State.MergeSelf(partial)
	for key, value in partial do
		-- `false` clears an optional field, because nil cannot survive inside a table.
		State.Self[key] = if value == false then nil else value
	end
	State.SelfChanged:Fire(State.Self)
end

function State:Init() end

function State:Start()
	Net.On("Round", function(round)
		local previous = State.Round.phase
		State.Round = round
		State.RoundChanged:Fire(round, previous)
	end)
	Net.On("Place", function(message)
		State.SetMe({ id = message.id, state = message.state, colour = message.colour }, message)
	end)
	Net.On("Noise", function(events)
		for _, event in events do
			State.NoiseHeard:Fire(event)
		end
	end)
	Net.On("Self", State.MergeSelf)
	Net.On("Zone", function(zone)
		State.Zone = zone
		State.ZoneChanged:Fire(zone)
	end)
	Net.On("Profile", function(profile)
		local first = State.Profile == nil
		State.Profile = profile
		if first and profile.settings then
			for key, value in profile.settings do
				State.Settings[key] = value
			end
			Palette.Mode = State.Settings.palette
			State.SettingsChanged:Fire(State.Settings)
		end
		State.ProfileChanged:Fire(profile)
	end)
	for remote, signal in
		{
			Elim = State.Eliminated,
			Replay = State.ReplayReady,
			Results = State.ResultsReady,
			Toast = State.Toast,
			LobbyPing = State.LobbyPing,
			Snapshot = State.Snapshot,
			Correct = State.Corrected,
		}
	do
		Net.On(remote, function(...)
			signal:Fire(...)
		end)
	end
end

return State
