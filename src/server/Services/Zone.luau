--!nonstrict
-- Final silence. The safe area shrinks, every heart is audible, and nobody gets to sit it out in a cupboard.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local Zone = {
	State = nil, -- { c, r0, r1, t0, t1 }
	Collapsing = false,
}

local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)
local NOT_ON = 14 -- a centre this close to somebody would be a gift
local CHOICES = 3
local RECOVER = 0.5 -- the outside timer refills at half speed
local LAST_CALL = 0.15 -- settle it here, by distance, before Round has to settle it by the clock
local TELL_EVERY = 0.25

local S
local rng = Random.new()
local silenceStart = 0
local beats = {} -- [actor] = time of the next heartbeat
local told = {} -- [actor] = { value, at }

local function now(): number
	return workspace:GetServerTimeNow()
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

function Zone:Init(services)
	S = services
end

function Zone:Start()
	-- Somebody who joins or reconnects during the silence still needs to see the circle.
	S.Actors.Added:Connect(function(actor)
		if Zone.State and actor.player then
			Net.Send(actor.player, "Zone", Zone.State)
		end
	end)
	S.Actors.Removed:Connect(function(actor)
		beats[actor] = nil
		told[actor] = nil
	end)
end

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- Fair to everybody left, and picked from a few candidates so that the centre does not betray where people are.
function Zone:PickCentre(): Vector3
	local alive = S.Actors:Alive()
	local ranked = {}
	for _, centre in S.Map.Data.circles do
		local total, nearest = 0, math.huge
		for _, actor in alive do
			local distance = flatDistance(actor.pos, centre)
			total += distance
			nearest = math.min(nearest, distance)
		end
		local mean = total / math.max(1, #alive)
		table.insert(ranked, { centre = centre, cost = mean + if nearest < NOT_ON then 1000 else 0 })
	end
	table.sort(ranked, function(a, b)
		return a.cost < b.cost
	end)
	return ranked[rng:NextInteger(1, math.min(CHOICES, #ranked))].centre
end

function Zone:Begin()
	local time = now()
	silenceStart = time
	beats = {}
	told = {}
	Zone.Collapsing = false
	Zone.State = {
		c = Zone:PickCentre(),
		r0 = Config.Silence.StartRadius,
		r1 = Config.Silence.EndRadius,
		t0 = time,
		t1 = time + Config.Phase.Silence,
	}
	for _, actor in S.Actors:Alive() do
		beats[actor] = time + rng:NextNumber(0.3, Config.Silence.HeartbeatEvery[1])
	end
	Net.Broadcast("Zone", Zone.State)
end

function Zone:End()
	if Zone.State then
		Net.Broadcast("Zone", nil)
	end
	Zone.State = nil
	Zone.Collapsing = false
	beats = {}
	told = {}
end

-- Overtime: no safe area at all by the end of it.
function Zone:Collapse()
	if not Zone.State then
		Zone:Begin()
	end
	local time = now()
	Zone.State = {
		c = Zone.State.c,
		r0 = Zone:RadiusAt(time),
		r1 = 0,
		t0 = time,
		t1 = time + Config.Phase.Overtime,
	}
	Zone.Collapsing = true
	Net.Broadcast("Zone", Zone.State)
end

function Zone:RadiusAt(time: number): number
	local state = Zone.State
	if not state then
		return math.huge
	end
	return lerp(state.r0, state.r1, math.clamp((time - state.t0) / (state.t1 - state.t0), 0, 1))
end

function Zone:Inside(pos: Vector3): boolean
	return not Zone.State or flatDistance(pos, Zone.State.c) <= Zone:RadiusAt(now())
end

local function heartbeat(actor, progress: number, time: number)
	local every, radius = Config.Silence.HeartbeatEvery, Config.Silence.HeartbeatRadius
	beats[actor] = time + lerp(every[1], every[2], progress)
	S.Noise:Emit({
		kind = Config.Noise.Heartbeat,
		pos = actor.pos - ROOT,
		radius = lerp(radius[1], radius[2], progress),
		colour = actor.colour,
		actor = actor,
		yaw = actor.yaw,
		stance = actor.stance,
	})
end

local function tellOutside(actor, time: number)
	local last = told[actor]
	if last and (last.value == actor.outside or (time - last.at < TELL_EVERY and actor.outside > 0)) then
		return
	end
	if last or actor.outside > 0 then
		told[actor] = { value = actor.outside, at = time }
		S.Actors:SendSelf(actor, { outside = actor.outside })
	end
end

function Zone:Step(dt: number)
	if not Zone.State or not S.Round.Live then
		return
	end
	local time = now()
	local centre = Zone.State.c
	local progress = math.clamp((time - silenceStart) / Config.Phase.Silence, 0, 1)
	local alive = S.Actors:Alive()
	local overdue = {}

	for _, actor in alive do
		if time >= (beats[actor] or 0) then
			heartbeat(actor, progress, time)
		end
		if Zone:Inside(actor.pos) then
			actor.outside = math.max(0, actor.outside - dt * RECOVER)
		else
			actor.outside = math.min(Config.Silence.OutsideGrace, actor.outside + dt)
			if actor.outside >= Config.Silence.OutsideGrace then
				table.insert(overdue, actor)
			end
		end
		tellOutside(actor, time)
	end

	-- When the circle has closed completely, grace is over: everyone goes, farthest first.
	if Zone.Collapsing and time >= Zone.State.t1 - LAST_CALL then
		overdue = alive
	end
	table.sort(overdue, function(a, b)
		return flatDistance(a.pos, centre) > flatDistance(b.pos, centre)
	end)
	for _, actor in overdue do
		S.Combat:Eliminate(actor, nil, "Circle") -- refuses the last one standing
	end
end

return Zone
