--!nonstrict
-- The parts of the school that make noise when you blunder into them, and a few that do not need the help.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)
local Signal = require(Shared.Signal)

local Hazards = {
	Tripped = Signal.new(), -- (hazard, actor?)
}

local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)
local REACH_UP = 5 -- storeys are independent
local SHOVED = 1.6 -- a door you run into is this much louder than one you walk into

local S
local rng = Random.new()
local armed = {} -- { hazard, readyAt, soundsAt? }

function Hazards:Init(services)
	S = services
end

function Hazards:Begin()
	local time = workspace:GetServerTimeNow()
	armed = {}
	for _, hazard in S.Map.Data.hazards do
		table.insert(armed, {
			hazard = hazard,
			readyAt = time,
			soundsAt = if hazard.every then time + rng:NextNumber(hazard.every[1], hazard.every[2]) else nil,
		})
	end
end

function Hazards:End()
	armed = {}
end

local function sound(entry, actor, time: number)
	local hazard = entry.hazard
	entry.readyAt = time + hazard.cooldown
	S.Noise:Emit({
		kind = Config.Noise.Hazard,
		pos = hazard.pos,
		radius = hazard.noise * (if hazard.kind == "Door" and actor and actor.stance == Config.Stance.Sprint then SHOVED else 1),
		colour = Palette.HazardIndex,
		owner = actor, -- whoever tripped it takes the credit, but nobody is told
		surface = hazard.kind,
	})
	Hazards.Tripped:Fire(hazard, actor)
end

local function tripper(hazard, alive)
	-- A door does not mind being opened slowly.
	local quietest = if hazard.kind == "Door" then Config.Stance.Walk else Config.Stance.Crouch
	local nearest, closest = nil, math.huge
	for _, actor in alive do
		if actor.stance >= quietest then
			local offset = actor.pos - ROOT - hazard.pos
			local away = Vector3.new(offset.X, 0, offset.Z).Magnitude
			if math.abs(offset.Y) <= REACH_UP and away <= hazard.trigger and away < closest then
				nearest, closest = actor, away
			end
		end
	end
	return nearest
end

function Hazards:Step()
	if #armed == 0 or not S.Round.Live then
		return
	end
	local time = workspace:GetServerTimeNow()
	local alive = S.Actors:Alive()
	for _, entry in armed do
		local hazard = entry.hazard
		if entry.soundsAt and time >= entry.soundsAt then
			entry.soundsAt = time + rng:NextNumber(hazard.every[1], hazard.every[2])
			sound(entry, nil, time)
		elseif hazard.trigger > 0 and time >= entry.readyAt then
			local actor = tripper(hazard, alive)
			if actor then
				sound(entry, actor, time)
			end
		end
	end
end

return Hazards
