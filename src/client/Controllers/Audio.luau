--!nonstrict
--[[
	Every sound in the game. Until somebody uploads the recordings in assets/audio, each one is layered out of sounds that
	ship with the engine: pitched, cut short, filtered and sent through a room.

	What this file adds to a plain sound: it rings in the room it was made in and comes through the door it came through
	(World/Acoustics), the player has a body that breathes, the building settles, and sometimes everything stops.
]]
local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local MapKit = require(Shared.MapKit)
local Modifiers = require(Shared.Modifiers)
local Signal = require(Shared.Signal)
local Acoustics = require(script.Parent.Parent.World.Acoustics)
local Quality = require(script.Parent.Parent.World.Quality)

local Audio = {
	Hush = 0, -- 0 to 1: how completely the background has dropped out
	Murmured = Signal.new(), -- (name, position?) the building or your own body made a sound nobody else gets
	Lies = 0, -- steps this round that nobody took
}

-- Paste asset ids here after uploading assets/audio. 0 keeps the layered version.
Audio.Uploaded = {
	drone = 0, heartbeat = 0, clap = 0, step_tile = 0, step_carpet = 0, step_metal = 0, step_glass = 0, step_water = 0,
	step_wood = 0, bottle = 0, scream = 0, bell = 0, piano = 0, cymbal = 0, drum = 0, hum = 0, strike = 0, elim = 0,
	ui_tick = 0, ui_confirm = 0, sting_win = 0, sting_lose = 0, breath = 0, snore = 0, flare = 0,
	click = 0, listener_step = 0, drag = 0, turn = 0, pipe = 0, settle = 0, far_door = 0, locker = 0, drip = 0,
	cloth = 0, scuff = 0, pant = 0, loom = 0, rain = 0, thunder = 0, hinge = 0, chain = 0,
	tune = 0, answer = 0, stand = 0, above = 0,
}
-- Recordings that hold several takes, one every TAKE seconds, so that no two steps in a row are the same step.
Audio.Takes = {
	step_tile = 4, step_carpet = 4, step_metal = 4, step_glass = 4, step_water = 4, step_wood = 4,
	listener_step = 4, click = 4, hinge = 3, drip = 3, cloth = 4, scuff = 3, pant = 4,
}
local TAKE = 1.25

--[[
	Layers: { file, speed, volume, cut = seconds until it is stopped, at = seconds until it starts, low, mid, high = decibels }.
	room: "Monster" for the Listener's own voice, "Hall" for sounds that are not in the world but should still ring. Whatever
	has a place rings in the room it is in. gain: overall loudness. upload: key in Audio.Uploaded when it differs from the name.
]]
local STEP, LAND, SNAP = "action_footsteps_plastic.mp3", "action_jump_land.mp3", "snap.mp3"
local PING, THUD, CLICK, SWITCH = "electronicpingshort.wav", "collide.wav", "clickfast.wav", "switch.wav"
local WATER, BASS, GHOST, THUNDER, GROAN = "impact_water.mp3", "bass.wav", "HalloweenGhost.wav", "HalloweenThunder.wav", "uuhhh.mp3"
local RASP = "unsheath.wav"

Audio.Sounds = {
	step_tile = { { STEP, 1.12, 0.7, cut = 0.2 }, { CLICK, 0.7, 0.1, high = -8 } },
	step_carpet = { { LAND, 0.8, 0.4, cut = 0.22, mid = -8, high = -30 } },
	step_metal = { { STEP, 1.4, 0.5, cut = 0.18 }, { THUD, 1.7, 0.4, low = -14, high = 4 }, { PING, 0.62, 0.07, low = -20 } },
	step_glass = { { SNAP, 1.9, 0.34, high = 4 }, { SWITCH, 2.3, 0.3, at = 0.03, high = 5 }, { CLICK, 1.5, 0.25, at = 0.07 } },
	step_water = { { WATER, 1.6, 0.4, cut = 0.4 }, { "action_swim.mp3", 1.5, 0.22, cut = 0.3, at = 0.04 } },
	step_wood = { { STEP, 0.78, 0.75, cut = 0.24, low = 4, high = -6 }, { "Kerplunk.wav", 0.7, 0.12, high = -12 } },
	clap = { { SNAP, 0.86, 1 }, { "flashbulb.wav", 1.5, 0.35, low = -10 }, { "hit.wav", 1.3, 0.3, high = -4 } },
	bottle = { { SNAP, 1.6, 0.9, high = 4 }, { THUD, 2.4, 0.4, low = -20 }, { SWITCH, 2.1, 0.45, at = 0.05, high = 6 }, { CLICK, 1.7, 0.4, at = 0.12 }, { CLICK, 2.2, 0.3, at = 0.21 } },
	strike = { { "swordslash.wav", 0.8, 0.7 }, { "swordlunge.wav", 1.15, 0.35, high = -6 } },
	elim = { { "splat.wav", 0.6, 0.7, high = -8 }, { BASS, 0.7, 0.9, high = -20 }, { "Rocket shot.wav", 0.5, 0.35, high = -24 } },
	scream = { { GHOST, 1.7, 1, low = -10 }, { GROAN, 0.42, 0.9 }, { THUNDER, 1.1, 0.5, high = -10 }, room = "Monster", gain = 1.3 },
	listener_step = { { THUD, 0.36, 0.9, low = 6, high = -20 }, { LAND, 0.5, 0.6, high = -14 }, { RASP, 0.42, 0.12, at = 0.08, low = -20 }, room = "Monster" },
	snore = { { GROAN, 0.3, 0.5, low = 4, high = -24 }, room = "Monster" },
	flare = { { "victory.wav", 0.42, 0.6, cut = 1.6 }, { "Rocket shot.wav", 0.75, 0.6 }, { THUNDER, 1.5, 0.3 }, gain = 1.2 },
	heartbeat = { { THUD, 0.42, 0.9, low = 8, mid = -18, high = -60 }, { THUD, 0.36, 0.6, at = 0.2, low = 8, mid = -18, high = -60 } },
	bell = { { PING, 0.5, 0.7 }, { PING, 0.756, 0.4 }, { PING, 1.19, 0.2, at = 0.01 } },
	piano = { { PING, 0.42, 0.5, high = -12 }, { PING, 0.445, 0.45, at = 0.03, high = -12 }, { PING, 0.63, 0.35, at = 0.05, high = -12 }, { BASS, 1.4, 0.5 } },
	cymbal = { { RASP, 0.8, 0.7, low = -20, high = 6 }, { "flashbulb.wav", 0.6, 0.5, low = -20 } },
	drum = { { BASS, 0.6, 1, high = -20 }, { THUD, 0.6, 0.6, high = -10 } },
	locker = { { THUD, 0.8, 0.7 }, { THUD, 1.45, 0.4, at = 0.09, low = -10 }, { RASP, 0.6, 0.15, at = 0.05 } },
	drip = { { WATER, 2.4, 0.3, cut = 0.2 }, { PING, 2.1, 0.06, at = 0.04 } },
	hum = { { PING, 0.31, 0.16, low = 4, high = -20 } },
	breath = { { GHOST, 0.6, 0.12, cut = 0.9, low = -20, high = -8 }, room = "Monster" },

	-- What the Listener does between steps. Learn these.
	click = { { SNAP, 1.5, 0.5, low = -12 }, { CLICK, 0.62, 0.5, at = 0.09 }, { SNAP, 1.42, 0.45, at = 0.17, low = -12 }, { CLICK, 0.58, 0.45, at = 0.24 }, { CLICK, 0.55, 0.4, at = 0.29 }, room = "Monster" },
	drag = { { RASP, 0.36, 0.3, low = -24, high = 3 }, { THUD, 1.5, 0.16, at = 0.18, low = -12 }, { THUD, 1.42, 0.16, at = 0.52, low = -12 }, room = "Monster" },
	loom = { { GROAN, 0.26, 0.9, low = 5, high = -18 }, { GHOST, 0.5, 0.4, at = 0.15, low = -14 }, room = "Monster", gain = 1.2 },
	-- One note of what he used to teach. The tune is made of these (see TUNE), so it can stop anywhere.
	tune = { { GROAN, 0.62, 0.3, cut = 0.75, low = 2, high = -24 }, { PING, 0.21, 0.1, high = -30 }, room = "Monster" },
	answer = { { SNAP, 0.52, 1 }, { "hit.wav", 0.62, 0.6, high = -10 }, { THUD, 0.6, 0.5, at = 0.01, high = -12 }, room = "Monster", gain = 1.3 },
	stand = { { BASS, 0.42, 0.9, low = 6, high = -30 }, { GHOST, 0.3, 0.25, low = -10, high = -14 }, room = "Hall" },
	above = { { RASP, 0.3, 0.22, low = -24, high = 2 }, { GHOST, 0.5, 0.16, at = 0.5, cut = 1.1, low = -20, high = -6 }, room = "Monster" },
	rain = { { WATER, 0.5, 0.35, low = -20, high = 4 }, { WATER, 0.62, 0.3, at = 0.4, low = -20, high = 4 }, room = "Hall" },
	thunder = { { THUNDER, 0.7, 0.8, high = -6 }, room = "Hall" },
	hinge = { { "Kerplunk.wav", 0.34, 0.18, high = -4 }, { RASP, 0.3, 0.08, at = 0.1, low = -20 } },
	door = { { "Kerplunk.wav", 0.34, 0.5, high = -2 }, { RASP, 0.3, 0.25, at = 0.1, low = -16 }, { "Kerplunk.wav", 0.42, 0.3, at = 0.4, high = -4 }, upload = "hinge", gain = 1.9 },
	chain = { { SWITCH, 0.7, 0.16 }, { CLICK, 0.9, 0.1, at = 0.18 }, { SWITCH, 0.66, 0.1, at = 0.42 } },
	turn = { { "Kerplunk.wav", 0.42, 0.35, low = -10 }, { CLICK, 0.5, 0.3, at = 0.2 }, room = "Monster" },

	-- The building.
	pipe = { { THUD, 1.1, 0.5, high = -16 }, { PING, 0.24, 0.1, high = -14 }, { THUD, 1.06, 0.35, at = 0.33, high = -16 } },
	settle = { { GROAN, 0.22, 0.3, low = 4, high = -30 }, { "Kerplunk.wav", 0.5, 0.25, at = 0.45, high = -16 } },
	far_door = { { "Kerplunk.wav", 0.36, 0.2, high = -10 }, { THUD, 0.55, 0.8, at = 0.5, low = 5, high = -18 } },

	-- You.
	cloth = { { "action_swim.mp3", 2.6, 0.05, cut = 0.14, low = -30, high = 4 } },
	scuff = { { RASP, 2.2, 0.16, cut = 0.12, low = -30 }, { STEP, 0.9, 0.3, cut = 0.16 } },
	pant = { { GHOST, 1.15, 0.07, cut = 0.42, low = -30, high = 2 }, { GHOST, 0.86, 0.09, at = 0.5, cut = 0.5, low = -24, high = -6 } },

	-- Steps cosmetics, laid over whatever the floor says.
	Shoe = { { STEP, 1.2, 0.5, cut = 0.18 }, upload = "step_tile" },
	Squeak = { { STEP, 1.3, 0.35, cut = 0.16 }, { RASP, 2.6, 0.12, cut = 0.09, low = -30 } },
	Boot = { { LAND, 0.72, 0.6, cut = 0.3, low = 5 }, { STEP, 0.7, 0.4, cut = 0.24 } },
	Claw = { { CLICK, 1.5, 0.3 }, { CLICK, 1.8, 0.24, at = 0.03 }, { CLICK, 2, 0.2, at = 0.055 } },
	Wood = { { "Kerplunk.wav", 1.1, 0.3 }, { SWITCH, 0.8, 0.25 }, upload = "step_wood" },
	Coin = { { PING, 2.1, 0.12 }, { PING, 2.8, 0.1, at = 0.05 }, { CLICK, 2.4, 0.15 } },
	Drip = { { WATER, 2.2, 0.35, cut = 0.22 } },
	Tick = { { CLICK, 1.5, 0.24 }, upload = "ui_tick" },
	Hum = { { PING, 0.4, 0.2, high = -18 }, upload = "hum" },

	-- Interface
	Hover = { { CLICK, 2.3, 0.07 } },
	Press = { { SWITCH, 1.25, 0.3 }, { CLICK, 0.8, 0.15 }, upload = "ui_confirm" },
	Open = { { RASP, 1.4, 0.1 }, { SWITCH, 0.8, 0.25 } },
	Close = { { SWITCH, 0.65, 0.25 } },
	Level = { { PING, 1, 0.3 }, { PING, 1.26, 0.3, at = 0.09 }, { PING, 1.5, 0.35, at = 0.18 }, room = "Hall" },
	Win = { { PING, 0.5, 0.4 }, { PING, 0.75, 0.4, at = 0.14 }, { PING, 1, 0.4, at = 0.28 }, { BASS, 1, 0.5 }, upload = "sting_win", room = "Hall" },
	Lose = { { BASS, 0.5, 0.7 }, { GROAN, 0.6, 0.25, high = -16 }, upload = "sting_lose", room = "Hall" },
	Banner = { { BASS, 0.8, 0.4, high = -16 }, { "flashbulb.wav", 0.7, 0.12 }, room = "Hall" },
	Focus = { { THUNDER, 0.55, 0.45, high = -14 }, { BASS, 0.4, 0.8 }, room = "Hall" },
	LightsOn = { { SWITCH, 0.6, 0.7 }, { "flashbulb.wav", 0.9, 0.4, at = 0.08 }, { CLICK, 0.6, 0.35, at = 0.3 }, { "flashbulb.wav", 1.2, 0.25, at = 0.55 }, room = "Hall" },
}
local SOUNDS = Audio.Sounds
SOUNDS.ui_tick, SOUNDS.ui_confirm = SOUNDS.Tick, SOUNDS.Press
SOUNDS.sting_win, SOUNDS.sting_lose = SOUNDS.Win, SOUNDS.Lose

local KIND = Config.Noise
local NOISES = {
	[KIND.Clap] = { "clap", 1 },
	[KIND.Bottle] = { "bottle", 0.9 },
	[KIND.Strike] = { "strike", 0.9 },
	[KIND.Elim] = { "elim", 1 },
	[KIND.Flare] = { "flare", 1 },
	[KIND.ListenerStep] = { "listener_step", 1 },
	[KIND.Scream] = { "scream", 1 },
	[KIND.Hum] = { "hum", 0.6 },
	[KIND.Heartbeat] = { "heartbeat", 0.8 },
	[KIND.Snore] = { "snore", 0.8 },
}
local FLOORS = {
	Tile = "step_tile", Concrete = "step_tile", Wood = "step_wood", Carpet = "step_carpet",
	Metal = "step_metal", Glass = "step_glass", Water = "step_water",
}
local TELLS = { Click = { "click", 0.85 }, Drag = { "drag", 0.8 }, Turn = { "turn", 0.75 }, Breath = { "breath", 0.8 }, Loom = { "loom", 1 },
	Tune = { "tune", 0.75 }, Answer = { "answer", 1 }, Stand = { "stand", 0.8 }, Above = { "above", 0.85 } } -- `f` of a ListenerStep
-- Semitones. A minor scale going up, thinking better of it, and coming down again to the note before the last one.
local TUNE = { 0, 2, 3, 7, 5, 3, 2 }
local LOST = 2.5 -- seconds after which it starts again from the beginning
local DEEPENS = 0.035 -- how much lower its voice is for each person it has taken
local HAZARDS = { Piano = "piano", Cymbal = "cymbal", Drum = "drum", Bell = "bell", Locker = "locker", Drip = "drip", Door = "door" }
local LOUDNESS = { [0] = 0.3, 0.28, 0.6, 0.95 } -- footsteps by stance

local VOICES = { 14, 22, 30 } -- by quality level
local SPACES = 6 -- rooms that can ring at the same time
local LATEST = 0.45 -- the wave can take longer than this; the ear should not have to
local LIVE = { Hunt = true, Silence = true, Overtime = true }
local HOUSE = { { "pipe", 0.5 }, { "settle", 0.6 }, { "far_door", 0.5 }, { "pipe", 0.35 }, { "settle", 0.4 } }
local WAKE_HUSH = 2.6 -- seconds of nothing before it wakes

local S
local holder
local groups = {}
local master
local spaces = {} -- { instance, reverb, room, busyUntil, usedAt }
local rooms = {} -- [name] = Acoustics room
local paths, heardMap
local voices = {}
local waiting = {} -- layers that start later
local drones = {}
local droneAsked, droneLevel = 0, 0
local clock, nextBeat = 0, 0
local note, notedAt = 0, -100
local effort, panting, scuffed, topSpeed = 0, 0, 0, 0
local nextCreak, nextLie, noiseAt = 0, math.huge, 0
local wakesAt -- server time, or nil
local rng = Random.new()
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include

function Audio:Init(services)
	S = services
end

local function source(file: string): string
	return "rbxasset://sounds/" .. file
end

local function group(name: string, volume: number, effects)
	local instance = Instance.new("SoundGroup")
	instance.Name = name
	instance.Volume = volume
	for class, props in effects do
		local effect = Instance.new(class)
		for key, value in props do
			effect[key] = value
		end
		effect.Parent = instance
	end
	instance.Parent = master
	groups[name] = { instance = instance, volume = volume }
	return instance
end

local function shapeSpace(entry, room)
	entry.room = room.name
	local reverb = entry.reverb
	reverb.DecayTime, reverb.WetLevel, reverb.Density, reverb.Diffusion = room.decay, room.wet, room.density, room.diffusion
end

-- The mixer group that sounds like this room. A few are shared out, and one that is still ringing keeps its walls.
local function spaceFor(room)
	local free, nearest
	for _, entry in spaces do
		if entry.room == room.name then
			free = entry
			break
		elseif clock >= entry.busyUntil then
			if not free or entry.usedAt < free.usedAt then
				free = entry
			end
		elseif not nearest or math.abs(entry.reverb.DecayTime - room.decay) < math.abs(nearest.reverb.DecayTime - room.decay) then
			nearest = entry
		end
	end
	local entry = free or nearest
	if free and free.room ~= room.name then
		shapeSpace(free, room)
	end
	entry.usedAt = clock
	entry.busyUntil = clock + room.decay + 1.5
	return entry.instance
end

-- The room at a position, as the ear knows it.
local function roomAt(position: Vector3)
	local data = S.World and S.World.Data
	if data ~= heardMap then
		heardMap = data
		rooms, paths = {}, nil
	end
	local name = data and MapKit.RoomAt(data, position)
	if not name then
		return Acoustics.Outside
	end
	if not next(rooms) then
		rooms = Acoustics.Rooms(data)
	end
	return rooms[name] or Acoustics.Outside
end
Audio.Room = function(_, position)
	return roomAt(position)
end

local function buildVoices(count: number)
	while #voices < count do
		local attachment = Instance.new("Attachment")
		local sound = Instance.new("Sound")
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		local filter = Instance.new("EqualizerSoundEffect")
		filter.LowGain, filter.MidGain, filter.HighGain = 0, 0, 0
		filter.Parent = sound
		sound.Parent = attachment
		attachment.Parent = holder
		table.insert(voices, { attachment = attachment, sound = sound, filter = filter, startedAt = -100, stopAt = nil, weight = 0 })
	end
	while #voices > count do
		local voice = table.remove(voices)
		voice.sound:Destroy()
		voice.attachment:Destroy()
	end
end

local function refreshVolume()
	local volume = math.clamp(tonumber(S.State.Settings.volume) or 1, 0, 1)
	master.Volume = volume -- groups are nested, so only the outermost one may know about the setting
end

local function start(layer, options)
	local voice
	for _, candidate in voices do
		if not candidate.sound.Playing then
			voice = candidate
			break
		elseif not voice or candidate.weight * math.exp(candidate.startedAt - clock) < voice.weight * math.exp(voice.startedAt - clock) then
			voice = candidate -- the quietest, oldest one
		end
	end
	if not voice then
		return
	end
	local sound, filter = voice.sound, voice.filter
	sound:Stop()
	sound.SoundId = layer.id or source(layer[1])
	sound.SoundGroup = options.group
	sound.PlaybackSpeed = layer[2] * options.pitch
	sound.Volume = layer[3] * options.volume
	filter.LowGain = layer.low or 0
	filter.MidGain = math.max(-80, (layer.mid or 0) + options.mid)
	filter.HighGain = math.max(-80, (layer.high or 0) + options.high)
	if options.pos then
		sound.Parent = voice.attachment
		voice.attachment.Position = options.pos
		sound.RollOffMinDistance = options.near
		sound.RollOffMaxDistance = options.far
	else
		sound.Parent = SoundService -- outside the 3D world, so it is the same in both ears
	end
	voice.weight = sound.Volume
	voice.startedAt = clock
	voice.stopAt = if layer.cut then clock + layer.cut else nil
	sound.TimePosition = 0
	if layer.takes then
		local take = rng:NextInteger(1, layer.takes - 1)
		layer.last = (layer.last + take) % layer.takes -- never the same one twice running
		sound.TimePosition = layer.last * TAKE
		voice.stopAt = clock + (TAKE - 0.04) / sound.PlaybackSpeed
	end
	sound:Play()
end

local uploads = {}

local function layersOf(name: string)
	local entry = SOUNDS[name]
	local id = Audio.Uploaded[entry.upload or name]
	if id and id ~= 0 then
		local key = entry.upload or name
		if not uploads[key] then
			uploads[key] = { { "", 1, 0.8, id = "rbxassetid://" .. id, takes = Audio.Takes[key], last = 0 } }
		end
		return uploads[key]
	end
	return entry
end

-- options: pos (Vector3), volume, pitch, delay, parent (a part or attachment to play at), radius, mid, high (decibels),
-- at (where it really is, when `pos` is only where it is heard from)
function Audio:Play(name: string, options)
	local entry = SOUNDS[name]
	if not entry or not holder then
		return
	end
	options = options or {}
	local position = options.pos
	local parent = options.parent
	if not position and parent then
		position = if parent:IsA("Attachment") then parent.WorldPosition elseif parent:IsA("BasePart") then parent.Position else nil
	end
	local radius = options.radius or 60
	local output
	if entry.room == "Monster" then
		-- There is only one of it, so its voice can walk from room to room.
		-- A recording of it is wrong enough already. Only the stock sounds need dressing up.
		output = groups[if layersOf(name)[1].id then "Throat" else "Monster"].instance
		output.Parent = spaceFor(roomAt(options.at or position or workspace.CurrentCamera.CFrame.Position))
	elseif position then
		output = spaceFor(roomAt(options.at or position))
	else
		output = groups[entry.room or "Dry"].instance
	end
	local prepared = {
		pos = position,
		volume = (options.volume or 1) * (entry.gain or 1),
		pitch = options.pitch or 1,
		mid = options.mid or 0,
		high = options.high or 0,
		near = math.max(4, radius * 0.14),
		far = math.max(24, radius * 1.35),
		group = output,
	}
	for _, layer in ipairs(layersOf(name)) do
		local at = (options.delay or 0) + (layer.at or 0)
		if at <= 0 then
			start(layer, prepared)
		elseif #waiting < 60 then
			table.insert(waiting, { at = clock + at, layer = layer, options = prepared })
		end
	end
end

function Audio:UI(name: string)
	self:Play(if SOUNDS[name] then name else "Tick", nil)
end

local function ear(): Vector3
	local character = S.Character
	if character and character.Active then
		return character.Position
	end
	return workspace.CurrentCamera.CFrame.Position
end

-- The route a sound takes to the ear, or nil where there is no map to ask.
local function route(from: Vector3)
	local world = S.World
	if not world or not world.Folder or not world.Data then
		return nil
	end
	roomAt(from) -- forgets the old map if this is a new one
	paths = paths or Acoustics.Paths(world.Data, Audio.Blocked)
	return paths:Hear(ear(), from, clock)
end

local function behindWall(from: Vector3, to: Vector3): boolean
	local map = S.World and S.World.Folder
	local ray = to - from
	if not map or ray.Magnitude < 2 then
		return false
	end
	rayParams.FilterDescendantsInstances = { map }
	return workspace:Raycast(from, ray, rayParams) ~= nil
end
Audio.Blocked = behindWall

-- Something that sounds from a place without being a noise in the game: no light, no ring, nobody to hear it but you.
local function murmur(name: string, position: Vector3, volume: number, pitch: number?)
	Audio.Murmured:Fire(name, position)
	local way = route(position)
	Audio:Play(name, {
		pos = if way then way.pos else position,
		at = position,
		volume = volume * (if way then way.gain else 1),
		pitch = pitch or rng:NextNumber(0.9, 1.08),
		radius = 110,
		mid = way and way.mid,
		high = way and way.high,
	})
end

-- A noise from the network, or a `soft` one from the replay.
function Audio:Noise(event)
	local name, volume, pitch, overlay
	if event.k == KIND.Step then
		name = FLOORS[event.f or ""] or "step_tile"
		volume = LOUDNESS[event.s or 2] or 0.6
		pitch = rng:NextNumber(0.93, 1.07)
		local value = event.st and S.Echo:Cosmetic(event.st)
		if value and value.sound ~= "Shoe" and SOUNDS[value.sound] then
			overlay = value
		end
	elseif event.k == KIND.Hazard then
		name, volume, pitch = HAZARDS[event.f or ""] or "locker", 0.9, rng:NextNumber(0.97, 1.03)
	elseif event.k == KIND.ListenerStep and TELLS[event.f or ""] then
		local tell = TELLS[event.f]
		name, volume, pitch = tell[1], tell[2], rng:NextNumber(0.94, 1.05)
		if event.f == "Tune" then
			note = if clock - notedAt > LOST then 0 else note + 1
			notedAt = clock
			pitch = 2 ^ (TUNE[note % #TUNE + 1] / 12) * rng:NextNumber(0.985, 1.01) -- he can no longer hear that it is out of tune
		end
	else
		local entry = NOISES[event.k]
		if not entry then
			return
		end
		name, volume, pitch = entry[1], entry[2], rng:NextNumber(0.96, 1.04)
	end
	if event.c == 13 and S.Listener then
		pitch *= 1 - DEEPENS * math.min(5, S.Listener.Taken or 0)
	end
	local position = event.p + Vector3.new(0, if event.f == "Above" and event.c == 13 then 9 else 1.2, 0)
	local listener = ear()
	local way = if event.w or event.soft then nil else route(position)
	if way then
		volume *= way.gain
	end
	noiseAt = clock
	if S.State.Settings.gentle and event.c == 13 then
		volume *= if event.k == KIND.Scream then 0.35 else 0.75
	end
	if event.soft then
		volume *= 0.45
		pitch *= 0.55 + 0.45 * S.Echo.TimeScale -- slow motion drags the sound down with it
	end
	local options = {
		pos = if way then way.pos else position,
		at = position,
		volume = volume,
		pitch = pitch,
		mid = way and way.mid,
		high = way and way.high,
		radius = if event.soft then 120 else event.r,
		-- It arrives with the wave.
		delay = if event.w or event.soft then 0 else math.min(LATEST, (position - listener).Magnitude / Config.Echo.WaveSpeed),
	}
	self:Play(name, options)
	if overlay then
		options.pitch = pitch * (overlay.pitch or 1)
		options.volume = volume * 0.8
		self:Play(overlay.sound, options)
	end
	if event.w and event.k == KIND.Step then
		self:Play("cloth", { volume = if event.s == Config.Stance.Crouch then 0.55 else 0.35, pitch = rng:NextNumber(0.85, 1.15) })
	end
end

-- Extra dread from outside, 0 to 1. The Listener and the closing circle add their own.
function Audio:SetDrone(level: number)
	droneAsked = math.clamp(level, 0, 1)
end

local function loop(file: string, speed: number, share: number, props)
	local sound = Instance.new("Sound")
	sound.Name = "Drone"
	sound.Looped = true
	sound.Volume = 0
	sound.PlaybackSpeed = speed
	sound.SoundId = file
	sound.SoundGroup = groups.Drone.instance
	local filter = Instance.new("EqualizerSoundEffect")
	for key, value in props do
		filter[key] = value
	end
	filter.Parent = sound
	sound.Parent = SoundService
	table.insert(drones, { sound = sound, speed = speed, share = share })
end

function Audio:Start()
	holder = Instance.new("Part")
	holder.Name = "Voices"
	holder.Size = Vector3.new(0.05, 0.05, 0.05)
	holder.Transparency = 1
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.CastShadow = false
	holder.CFrame = CFrame.identity -- so attachment positions are world positions
	holder.Parent = workspace

	master = Instance.new("SoundGroup")
	master.Name = "Master"
	master.Parent = SoundService
	group("Dry", 0.8, {})
	group("Hall", 1, { ReverbSoundEffect = { DecayTime = 3.2, Density = 1, Diffusion = 1, DryLevel = 0, WetLevel = -9 } })
	for index = 1, SPACES do
		local instance = group("Space" .. index, 1, { ReverbSoundEffect = { DryLevel = 0 } })
		spaces[index] = { instance = instance, reverb = instance:FindFirstChildOfClass("ReverbSoundEffect"), busyUntil = 0, usedAt = 0 }
		shapeSpace(spaces[index], Acoustics.Outside)
	end
	group("Monster", 1.1, {
		PitchShiftSoundEffect = { Octave = 0.72, Priority = 3 },
		DistortionSoundEffect = { Level = 0.32, Priority = 2 },
	})
	group("Throat", 1.1, {})
	group("Drone", 1, { TremoloSoundEffect = { Depth = 0.35, Duty = 0.5, Frequency = 0.6 } })
	self.Groups = groups
	buildVoices(VOICES[Quality.Level])
	Quality.Changed:Connect(function()
		buildVoices(VOICES[Quality.Level])
	end)
	if Audio.Uploaded.drone ~= 0 then
		loop("rbxassetid://" .. Audio.Uploaded.drone, 1, 1, { LowGain = 0, MidGain = 0, HighGain = 0 })
	else
		loop(source(BASS), 0.33, 0.8, { LowGain = 6, MidGain = -12, HighGain = -50 })
		loop(source(GHOST), 0.24, 0.3, { LowGain = 0, MidGain = -6, HighGain = -30 })
	end
	refreshVolume()
	S.State.SettingsChanged:Connect(refreshVolume)
	S.State.NoiseHeard:Connect(function(event)
		self:Noise(event)
	end)
	S.State.RoundChanged:Connect(function(round, previous)
		if round.phase == previous then
			return
		end
		wakesAt = nil
		if round.phase == "Hunt" then
			wakesAt = round.endsAt - Config.Phase.Hunt + Config.Listener.SleepTime * Modifiers.Resolve(round.modifier).listenerSleep
			self.Lies = 0
			nextLie = clock + rng:NextNumber(Config.Dread.LieAfter[1], Config.Dread.LieAfter[2])
			nextCreak = clock + rng:NextNumber(4, 12)
		end
	end)

	task.spawn(function()
		local seen, sounds = {}, {}
		for _, entry in SOUNDS do
			for _, layer in ipairs(entry) do
				if not seen[layer[1]] then
					seen[layer[1]] = true
					table.insert(sounds, source(layer[1]))
				end
			end
		end
		pcall(function()
			ContentProvider:PreloadAsync(sounds)
		end)
	end)
end

function Audio:Stats()
	local playing = 0
	for _, voice in voices do
		if voice.sound.Playing then
			playing += 1
		end
	end
	return { voices = #voices, playing = playing, waiting = #waiting, drone = droneLevel, effort = effort }
end

-- The moment everything stops. The background goes when the Listener, having been near and noisy, is not; and just
-- before it wakes. It says nothing the player could not have noticed, but now they notice.
function Audio:_listen(dt: number, live: boolean)
	local wanted = 0
	if live then
		wanted = S.Listener.Silence or 0
		local left = wakesAt and wakesAt - S.State.Now()
		if left and left > -0.4 and left < WAKE_HUSH then
			wanted = 1
		end
	end
	self.Hush += (wanted - self.Hush) * (1 - math.exp(-dt * (if wanted > self.Hush then 9 else 1.6)))
end

-- The same, for the things in World/House that move.
function Audio:Murmur(name: string, position: Vector3, volume: number, pitch: number?)
	murmur(name, position, volume, pitch)
end

-- Breath after a run, a shoe that skids, all of it only in your own ears.
function Audio:_body(dt: number, live: boolean)
	local character = S.Character
	local speed = if live and character and character.Active then character.Speed or 0 else 0
	local running = speed > Config.Move.Speed[2] + 3
	effort = math.clamp(effort + (if running then dt / 7 else -dt / 9), 0, 1)
	if not live then
		effort = 0
	end
	topSpeed = math.max(speed, topSpeed - dt * 45)
	if speed < 1 and topSpeed > 10 and clock > scuffed then
		scuffed, topSpeed = clock + 1.5, 0
		self:Play("scuff", { volume = 0.4, pitch = rng:NextNumber(0.92, 1.1) })
	end
	if effort > 0.3 and clock >= panting then
		panting = clock + 1.75 - 0.75 * effort
		if effort > 0.6 then
			self.Murmured:Fire("pant")
		end
		self:Play("pant", { volume = 0.12 + 0.5 * effort ^ 1.5, pitch = 0.92 + 0.16 * effort })
	end
end

-- The building, when nothing else is speaking.
function Audio:_house(live: boolean)
	if clock < nextCreak then
		return
	end
	nextCreak = clock + rng:NextNumber(Config.Dread.HouseEvery[1], Config.Dread.HouseEvery[2])
	local data = S.World and S.World.Data
	if not live or self.Hush > 0.2 or S.Listener.Proximity > 0.3 or not data or not data.nodes or #data.nodes == 0 then
		return
	end
	local here = ear()
	for _ = 1, 6 do
		local place = data.nodes[rng:NextInteger(1, #data.nodes)]
		local away = (place - here).Magnitude
		if away > 30 and away < 90 then
			local pick = HOUSE[rng:NextInteger(1, #HOUSE)]
			murmur(pick[1], place + Vector3.new(0, 3, 0), pick[2])
			return
		end
	end
end

--[[
	The one lie the game tells: two soft steps behind you that nobody took. Never more than Config.Dread.Lies in a round,
	never while anything real can be heard, and never drawn. The light does not lie.
]]
function Audio:_lie()
	if clock < nextLie then
		return
	end
	nextLie = clock + 2
	local character = S.Character
	if self.Lies >= Config.Dread.Lies or S.State.Settings.gentle or S.State.Round.phase ~= "Hunt" or not character or not character.Active then
		return
	end
	if clock - noiseAt < Config.Dread.LieQuiet or S.Listener.Proximity > 0.02 or self.Hush > 0.1 then
		return
	end
	local look = workspace.CurrentCamera.CFrame.LookVector
	local back = Vector3.new(-look.X, 0, -look.Z)
	if back.Magnitude < 0.1 then
		return
	end
	local here = ear()
	local place = here + back.Unit * rng:NextNumber(9, 13)
	if behindWall(here, place) then
		return
	end
	self.Lies += 1
	nextLie = clock + rng:NextNumber(Config.Dread.LieAfter[1], Config.Dread.LieAfter[2])
	local data = S.World.Data
	local name = data and FLOORS[MapKit.SurfaceAt(data, place - Vector3.new(0, Config.Body.RootHeight, 0))] or "step_tile"
	for step = 0, 1 do
		self:Play(name, { pos = place - back.Unit * step * 3, volume = 0.3 - 0.06 * step, pitch = rng:NextNumber(0.88, 0.96), radius = 40, delay = step * 0.62 })
	end
end

function Audio:Step(dt)
	clock += dt
	for index = #waiting, 1, -1 do
		local entry = waiting[index]
		if clock >= entry.at then
			table.remove(waiting, index)
			start(entry.layer, entry.options)
		end
	end
	for _, voice in voices do
		if voice.stopAt and clock >= voice.stopAt then
			voice.stopAt = nil
			voice.sound:Stop()
		end
	end

	local live = LIVE[S.State.Round.phase] and S.State.Me.state == "Alive"
	self:_listen(dt, live)
	self:_body(dt, live)
	self:_house(live)
	self:_lie()
	local loud = 1 - self.Hush
	local dread = S.Listener.Proximity
	local closing = if S.Zone.Active then 0.25 + 0.35 * S.Zone.Pressure + 0.4 * S.Zone.Outside else 0
	local goal = math.clamp(math.max(droneAsked, if live then math.max(0.16, dread, closing) else 0), 0, 1) * loud
	droneLevel += (goal - droneLevel) * (1 - math.exp(-dt * (if goal > droneLevel then 2.5 elseif loud < 0.5 then 12 else 0.8)))
	for _, entry in drones do
		local volume = droneLevel * entry.share
		if volume < 0.004 then
			if entry.sound.Playing then
				entry.sound:Stop()
			end
		else
			if not entry.sound.Playing then
				entry.sound:Play()
			end
			if math.abs(entry.sound.Volume - volume) > 0.01 then
				entry.sound.Volume = volume
				entry.sound.PlaybackSpeed = entry.speed * (1 + 0.22 * droneLevel)
			end
		end
	end

	-- Your own heart, once there is a reason for it.
	local fear = if live then math.max(dread, if S.Zone.Active then S.Zone.Outside else 0) else 0
	if fear > 0.14 and loud > 0.4 and clock >= nextBeat then
		nextBeat = clock + 1.15 - 0.7 * fear
		self:Play("heartbeat", { volume = 0.25 + 0.7 * fear })
	end
end

return Audio
