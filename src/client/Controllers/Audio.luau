--!nonstrict
--[[
	Every sound in the game. Until somebody uploads the recordings in assets/audio, each one is layered out of sounds that
	ship with the engine: pitched, cut short, filtered and sent through a room.
]]
local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Quality = require(script.Parent.Parent.World.Quality)

local Audio = {}

-- Paste asset ids here after uploading assets/audio. 0 keeps the layered version.
Audio.Uploaded = {
	drone = 0, heartbeat = 0, clap = 0, step_tile = 0, step_carpet = 0, step_metal = 0, step_glass = 0, step_water = 0,
	step_wood = 0, bottle = 0, scream = 0, bell = 0, piano = 0, cymbal = 0, drum = 0, hum = 0, strike = 0, elim = 0,
	ui_tick = 0, ui_confirm = 0, sting_win = 0, sting_lose = 0, breath = 0, snore = 0, flare = 0,
}

--[[
	Layers: { file, speed, volume, cut = seconds until it is stopped, at = seconds until it starts, low, mid, high = decibels }.
	room: which group it plays through. gain: overall loudness. upload: key in Audio.Uploaded when it differs from the name.
]]
local STEP, LAND, SNAP = "action_footsteps_plastic.mp3", "action_jump_land.mp3", "snap.mp3"
local PING, THUD, CLICK, SWITCH = "electronicpingshort.wav", "collide.wav", "clickfast.wav", "switch.wav"
local WATER, BASS, GHOST, THUNDER, GROAN = "impact_water.mp3", "bass.wav", "HalloweenGhost.wav", "HalloweenThunder.wav", "uuhhh.mp3"
local RASP = "unsheath.wav"

Audio.Sounds = {
	step_tile = { { STEP, 1.12, 0.7, cut = 0.2 }, { CLICK, 0.7, 0.1, high = -8 } },
	step_carpet = { { LAND, 0.8, 0.4, cut = 0.22, mid = -8, high = -30 } },
	step_metal = { { STEP, 1.4, 0.5, cut = 0.18 }, { THUD, 1.7, 0.4, low = -14, high = 4 }, { PING, 0.62, 0.07, low = -20 }, room = "Pipe" },
	step_glass = { { SNAP, 1.9, 0.34, high = 4 }, { SWITCH, 2.3, 0.3, at = 0.03, high = 5 }, { CLICK, 1.5, 0.25, at = 0.07 } },
	step_water = { { WATER, 1.6, 0.4, cut = 0.4 }, { "action_swim.mp3", 1.5, 0.22, cut = 0.3, at = 0.04 } },
	step_wood = { { STEP, 0.78, 0.75, cut = 0.24, low = 4, high = -6 }, { "Kerplunk.wav", 0.7, 0.12, high = -12 } },
	clap = { { SNAP, 0.86, 1 }, { "flashbulb.wav", 1.5, 0.35, low = -10 }, { "hit.wav", 1.3, 0.3, high = -4 }, room = "Hall" },
	bottle = { { SNAP, 1.6, 0.9, high = 4 }, { THUD, 2.4, 0.4, low = -20 }, { SWITCH, 2.1, 0.45, at = 0.05, high = 6 }, { CLICK, 1.7, 0.4, at = 0.12 }, { CLICK, 2.2, 0.3, at = 0.21 }, room = "Hall" },
	strike = { { "swordslash.wav", 0.8, 0.7 }, { "swordlunge.wav", 1.15, 0.35, high = -6 } },
	elim = { { "splat.wav", 0.6, 0.7, high = -8 }, { BASS, 0.7, 0.9, high = -20 }, { "Rocket shot.wav", 0.5, 0.35, high = -24 }, room = "Hall" },
	scream = { { GHOST, 1.7, 1, low = -10 }, { GROAN, 0.42, 0.9 }, { THUNDER, 1.1, 0.5, high = -10 }, room = "Monster", gain = 1.3 },
	listener_step = { { THUD, 0.36, 0.9, low = 6, high = -20 }, { LAND, 0.5, 0.6, high = -14 }, { RASP, 0.42, 0.12, at = 0.08, low = -20 }, room = "Monster" },
	snore = { { GROAN, 0.3, 0.5, low = 4, high = -24 }, room = "Monster" },
	flare = { { "victory.wav", 0.42, 0.6, cut = 1.6 }, { "Rocket shot.wav", 0.75, 0.6 }, { THUNDER, 1.5, 0.3 }, room = "Hall", gain = 1.2 },
	heartbeat = { { THUD, 0.42, 0.9, low = 8, mid = -18, high = -60 }, { THUD, 0.36, 0.6, at = 0.2, low = 8, mid = -18, high = -60 } },
	bell = { { PING, 0.5, 0.7 }, { PING, 0.756, 0.4 }, { PING, 1.19, 0.2, at = 0.01 }, room = "Pipe" },
	piano = { { PING, 0.42, 0.5, high = -12 }, { PING, 0.445, 0.45, at = 0.03, high = -12 }, { PING, 0.63, 0.35, at = 0.05, high = -12 }, { BASS, 1.4, 0.5 }, room = "Hall" },
	cymbal = { { RASP, 0.8, 0.7, low = -20, high = 6 }, { "flashbulb.wav", 0.6, 0.5, low = -20 }, room = "Pipe" },
	drum = { { BASS, 0.6, 1, high = -20 }, { THUD, 0.6, 0.6, high = -10 }, room = "Hall" },
	locker = { { THUD, 0.8, 0.7 }, { THUD, 1.45, 0.4, at = 0.09, low = -10 }, { RASP, 0.6, 0.15, at = 0.05 }, room = "Pipe" },
	drip = { { WATER, 2.4, 0.3, cut = 0.2 }, { PING, 2.1, 0.06, at = 0.04 }, room = "Pipe" },
	hum = { { PING, 0.31, 0.16, low = 4, high = -20 } },
	breath = { { GHOST, 0.6, 0.12, cut = 0.9, low = -20, high = -8 } },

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
local HAZARDS = { Piano = "piano", Cymbal = "cymbal", Drum = "drum", Bell = "bell", Locker = "locker", Drip = "drip" }
local LOUDNESS = { [0] = 0.3, 0.28, 0.6, 0.95 } -- footsteps by stance

local VOICES = { 14, 22, 30 } -- by quality level
local MUFFLE_HIGH, MUFFLE_MID, MUFFLE_GAIN = -34, -11, 0.62
local LATEST = 0.45 -- the wave can take longer than this; the ear should not have to
local LIVE = { Hunt = true, Silence = true, Overtime = true }

local S
local holder
local groups = {}
local voices = {}
local waiting = {} -- layers that start later
local drones = {}
local droneAsked, droneLevel = 0, 0
local clock, nextBeat = 0, 0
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
	instance.Parent = SoundService
	groups[name] = { instance = instance, volume = volume }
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
	for _, entry in groups do
		entry.instance.Volume = entry.volume * volume
	end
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
	sound.SoundGroup = groups[options.room].instance
	sound.PlaybackSpeed = layer[2] * options.pitch
	sound.Volume = layer[3] * options.volume
	local muffled = options.muffled
	filter.LowGain = layer.low or 0
	filter.MidGain = (layer.mid or 0) + (if muffled then MUFFLE_MID else 0)
	filter.HighGain = math.max(-80, (layer.high or 0) + (if muffled then MUFFLE_HIGH else 0))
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
	sound:Play()
end

local uploads = {}

local function layersOf(name: string)
	local entry = SOUNDS[name]
	local id = Audio.Uploaded[entry.upload or name]
	if id and id ~= 0 then
		local key = entry.upload or name
		if not uploads[key] then
			uploads[key] = { { "", 1, 0.8, id = "rbxassetid://" .. id } }
		end
		return uploads[key]
	end
	return entry
end

-- options: pos (Vector3), volume, pitch, delay, parent (a part or attachment to play at), radius, muffled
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
	local prepared = {
		pos = position,
		volume = (options.volume or 1) * (entry.gain or 1),
		pitch = options.pitch or 1,
		muffled = options.muffled == true,
		near = math.max(4, radius * 0.14),
		far = math.max(24, radius * 1.35),
		room = entry.room or (if position then "Room" else "Dry"),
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

local function behindWall(from: Vector3, to: Vector3): boolean
	local map = S.World and S.World.Folder
	local ray = to - from
	if not map or ray.Magnitude < 2 then
		return false
	end
	rayParams.FilterDescendantsInstances = { map }
	return workspace:Raycast(from, ray, rayParams) ~= nil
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
	else
		local entry = NOISES[event.k]
		if not entry then
			return
		end
		name, volume, pitch = entry[1], entry[2], rng:NextNumber(0.96, 1.04)
	end
	local position = event.p + Vector3.new(0, 1.2, 0)
	local listener = ear()
	local muffled = not event.w and not event.soft and behindWall(listener, position)
	if muffled then
		volume *= MUFFLE_GAIN
	end
	if event.soft then
		volume *= 0.45
		pitch *= 0.55 + 0.45 * S.Echo.TimeScale -- slow motion drags the sound down with it
	end
	local options = {
		pos = position,
		volume = volume,
		pitch = pitch,
		muffled = muffled,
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

	group("Dry", 0.8, {})
	group("Room", 1, { ReverbSoundEffect = { DecayTime = 1.1, Density = 1, Diffusion = 0.8, DryLevel = 0, WetLevel = -14 } })
	group("Hall", 1, { ReverbSoundEffect = { DecayTime = 3.2, Density = 1, Diffusion = 1, DryLevel = 0, WetLevel = -9 } })
	group("Pipe", 1, { ReverbSoundEffect = { DecayTime = 4.5, Density = 0.35, Diffusion = 0.3, DryLevel = 0, WetLevel = -8 }, EqualizerSoundEffect = { LowGain = -8, MidGain = 2, HighGain = 3 } })
	group("Monster", 1.1, {
		PitchShiftSoundEffect = { Octave = 0.72, Priority = 3 },
		DistortionSoundEffect = { Level = 0.32, Priority = 2 },
		ReverbSoundEffect = { DecayTime = 3.8, Density = 1, Diffusion = 1, DryLevel = 0, WetLevel = -7, Priority = 1 },
	})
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
	return { voices = #voices, playing = playing, waiting = #waiting, drone = droneLevel }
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
	local dread = S.Listener.Proximity
	local closing = if S.Zone.Active then 0.25 + 0.35 * S.Zone.Pressure + 0.4 * S.Zone.Outside else 0
	local goal = math.clamp(math.max(droneAsked, if live then math.max(0.16, dread, closing) else 0), 0, 1)
	droneLevel += (goal - droneLevel) * (1 - math.exp(-dt * (if goal > droneLevel then 2.5 else 0.8)))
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
	if fear > 0.14 and clock >= nextBeat then
		nextBeat = clock + 1.15 - 0.7 * fear
		self:Play("heartbeat", { volume = 0.25 + 0.7 * fear })
	end
end

return Audio
