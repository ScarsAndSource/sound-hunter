--!nonstrict
-- The thing that lives in the boiler room. It cannot see. It does not need to.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)

local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)

local Listener = {
	Pos = ROOT, -- root centre, like every other body
	Yaw = 0,
	Stance = Config.Stance.Still,
	State = "Gone", -- "Asleep" | "Prowl" | "Hunt" | "Linger" | "Gone"
}

local FRESH = 1.6 -- seconds a noise counts as "just now" for the final rush
local SAME_PLACE = 8 -- studs: noises this close together are one thing to investigate
local BETTER = 1.2 -- a new noise must beat the current one by this much, or it dithers
local REPLAN_EVERY = 0.25
local ARRIVE = 1.5
local TURN = 7 -- radians per second
local STUCK_AFTER = 1.5
local STUCK_MOVE = 0.75
local PROWL_PAUSE = 1
local ENRAGED = 1.15
local MAX_MEMORY = 24

local S
local rng = Random.new()
local noises = {} -- { pos, radius, time, credit }
local target -- the noise being hunted
local lure -- the noise that brought it to where it is now, kept while it lingers
local path = {}
local pathIndex = 1
local lastPoint -- the last waypoint it stood on: always a safe place to turn back to
local wakeAt, snoreAt, screamAt, plannedAt, lingerUntil = 0, 0, 0, 0, 0
local stride = 0
local enraged = false
local stuckPos, stuckAt = Vector3.zero, 0
local sweep = 1

local IGNORED = {
	[Config.Noise.ListenerStep] = true,
	[Config.Noise.Scream] = true,
	[Config.Noise.Snore] = true,
	[Config.Noise.Hum] = true,
}

local function now(): number
	return workspace:GetServerTimeNow()
end

local function feet(): Vector3
	return Listener.Pos - ROOT
end

function Listener:Init(services)
	S = services
end

function Listener:Start()
	Listener.Pos = S.Map.Data.den + ROOT
	S.Noise.Made:Connect(function(spec, time)
		Listener:Hear(spec, time)
	end)
end

-- How far away it notices a noise. Loud things carry disproportionately; a crouched step has to be right beside it.
function Listener:Earshot(radius: number): number
	return radius * math.clamp(radius / 16, 1, 4)
end

function Listener:Score(noise, time: number): number
	return noise.radius / (1 + math.max(0, time - noise.time)) - (noise.pos - feet()).Magnitude * 0.15
end

function Listener:Hear(spec, time: number)
	if Listener.State == "Gone" or IGNORED[spec.kind] or spec.colour == Palette.ListenerIndex then
		return
	end
	if (spec.pos - feet()).Magnitude > Listener:Earshot(spec.radius) then
		return
	end
	table.insert(noises, { pos = spec.pos, radius = spec.radius, time = time, credit = spec.owner or spec.actor })
	if #noises > MAX_MEMORY then
		table.remove(noises, 1)
	end
end

-- The most interesting thing it remembers, or nil.
function Listener:Best(time: number)
	local best, bestScore
	for index = #noises, 1, -1 do
		local noise = noises[index]
		if time - noise.time > Config.Listener.Memory then
			table.remove(noises, index)
		else
			local score = Listener:Score(noise, time)
			if score > 0 and (not bestScore or score > bestScore) then
				best, bestScore = noise, score
			end
		end
	end
	return best, bestScore
end

function Listener:IsMoving(): boolean
	return Listener.State ~= "Gone" and Listener.Stance ~= Config.Stance.Still
end

local function scream(time: number, force: boolean?)
	if not force and time < screamAt then
		return
	end
	screamAt = time + Config.Listener.ScreamCooldown
	S.Noise:Emit({
		kind = Config.Noise.Scream,
		pos = feet(),
		radius = Config.Listener.ScreamRadius,
		colour = Palette.ListenerIndex,
		yaw = Listener.Yaw,
		stance = Listener.Stance,
	})
end

local function walkable(from: Vector3, to: Vector3): boolean
	local lift = Vector3.new(0, 2.5, 0)
	return S.Map:Sees(from + lift, to + lift)
end

local function plan(to: Vector3)
	local from = feet()
	path = S.Map.Nav:Path(from, to)
	pathIndex = 1
	while path[pathIndex] and (path[pathIndex] - from).Magnitude < 0.5 do
		pathIndex += 1
	end
	-- Changing its mind halfway along a corridor must not send it through the wall.
	local first = path[pathIndex]
	if first and lastPoint and (lastPoint - from).Magnitude > 0.5 and not walkable(from, first) then
		pathIndex = 1
		path = { lastPoint, table.unpack(S.Map.Nav:Path(lastPoint, to)) }
	end
	stuckPos, stuckAt = Listener.Pos, now()
end

local function prowl()
	Listener.State = "Prowl"
	target, lure = nil, nil
	plan(S.Map.Nav:RandomPoint(rng))
end

local function linger(time: number, seconds: number)
	Listener.State = "Linger"
	Listener.Stance = Config.Stance.Still
	lingerUntil = time + if enraged then seconds * 0.4 else seconds
	sweep = if rng:NextNumber() < 0.5 then -1 else 1
	path = {}
	pathIndex = 1
end

-- Whatever was here has been dealt with, and so has everything it heard before setting off.
local function forget(before: number, around: Vector3)
	for index = #noises, 1, -1 do
		local noise = noises[index]
		if noise.time <= before or (noise.pos - around).Magnitude < SAME_PLACE then
			table.remove(noises, index)
		end
	end
end

local function hunt(noise, time: number)
	local lockedOn = target == nil
	target, lure = noise, noise
	plannedAt = time
	Listener.State = "Hunt"
	plan(noise.pos)
	if lockedOn then
		scream(time)
	end
end

local function speedNow(time: number): number
	local speed = Config.Listener.Prowl
	if Listener.State == "Hunt" then
		speed = Config.Listener.Hunt
		if target and time - target.time <= FRESH and (target.pos - feet()).Magnitude <= Config.Listener.RageRange then
			speed = Config.Listener.Rage
		end
	end
	if enraged then
		speed = math.max(speed, Config.Listener.Hunt) * ENRAGED
	end
	return speed * S.Rules.Current.listenerSpeed
end

local function turnTowards(yaw: number, dt: number)
	local turn = (yaw - Listener.Yaw + math.pi) % (2 * math.pi) - math.pi
	Listener.Yaw = (Listener.Yaw + math.clamp(turn, -TURN * dt, TURN * dt)) % (2 * math.pi)
end

-- Follows the path. Returns true at the end of it.
local function walk(speed: number, dt: number): boolean
	local left = speed * dt
	local travelled = 0
	while left > 1e-4 do
		local point = path[pathIndex]
		if not point then
			break
		end
		local from = feet()
		local offset = Vector3.new(point.X - from.X, 0, point.Z - from.Z)
		local distance = offset.Magnitude
		if distance < 0.05 then
			lastPoint = point
			pathIndex += 1
			continue
		end
		local move = math.min(left, distance)
		local heading = offset.Unit
		turnTowards(math.atan2(-heading.X, -heading.Z), dt)
		-- Graph links are known to be clear. Only the last leg, towards the noise itself, can end at a wall.
		if pathIndex == #path and S.Map:Cast(from + Vector3.new(0, 2.5, 0), heading * (move + Config.Body.Radius)) then
			pathIndex = #path + 1
			break
		end
		local to = from + heading * move
		local floor = S.Map:FloorAt(to) or from.Y
		Listener.Pos = Vector3.new(to.X, floor, to.Z) + ROOT
		left -= move
		travelled += move
	end

	if travelled > 0 then
		Listener.Stance = if speed >= Config.Listener.Rage * 0.95 then Config.Stance.Sprint else Config.Stance.Walk
		stride += travelled
		if stride >= Config.Listener.Stride then
			stride %= Config.Listener.Stride
			S.Noise:Emit({
				kind = Config.Noise.ListenerStep,
				pos = feet(),
				radius = Config.Listener.StepRadius,
				colour = Palette.ListenerIndex,
				yaw = Listener.Yaw,
				stance = Listener.Stance,
				surface = S.Map:SurfaceAt(feet()),
			})
		end
	end
	return pathIndex > #path
end

local function touch(time: number)
	for _, actor in S.Actors:Alive() do
		if (actor.pos - Listener.Pos).Magnitude <= Config.Listener.Radius and S.Map:SeesBody(Listener.Pos, actor.pos) then
			local credit = lure and lure.credit
			if S.Combat:Eliminate(actor, nil, "Listener") then
				if credit and credit ~= actor then
					credit.stats.luredElims += 1
				end
				target = nil
				forget(-math.huge, feet()) -- the scream it just caused is not news
				linger(time, Config.Listener.LingerTime)
				return
			end
		end
	end
end

local function wake(time: number)
	scream(time, true)
	table.clear(noises) -- it was asleep: only what happens from now on counts
	prowl()
end

function Listener:Begin()
	local time = now()
	Listener.Pos = S.Map.Data.den + ROOT
	Listener.Yaw = 0
	Listener.Stance = Config.Stance.Still
	Listener.State = "Asleep"
	noises = {}
	target, lure, lastPoint = nil, nil, nil
	path, pathIndex = {}, 1
	stride = 0
	enraged = false
	wakeAt = time + Config.Listener.SleepTime * S.Rules.Current.listenerSleep
	snoreAt = time + 1
	screamAt = 0
end

function Listener:End()
	Listener.State = "Gone"
	Listener.Stance = Config.Stance.Still
	noises = {}
	target, lure = nil, nil
	enraged = false
end

-- Overtime. It stops waiting to be told where you are.
function Listener:Enrage()
	if Listener.State == "Gone" then
		return
	end
	local time = now()
	enraged = true
	if Listener.State == "Asleep" then
		wake(time)
	else
		scream(time, true)
	end
end

local function nearestLiving()
	local nearest, best
	for _, actor in S.Actors:Alive() do
		local distance = S.Map.Nav:Distance(feet(), actor.pos - ROOT)
		if not best or distance < best then
			nearest, best = actor, distance
		end
	end
	return nearest
end

function Listener:Step(dt: number)
	if Listener.State == "Gone" or not S.Round.Live then
		return
	end
	local time = now()
	if S.Round.Phase == "Overtime" and not enraged then
		Listener:Enrage()
	end

	if Listener.State == "Asleep" then
		if time >= wakeAt then
			wake(time)
		elseif time >= snoreAt then
			snoreAt = time + Config.Listener.SnoreEvery
			S.Noise:Emit({
				kind = Config.Noise.Snore,
				pos = feet(),
				radius = Config.Listener.SnoreRadius,
				colour = Palette.ListenerIndex,
			})
		end
		return
	end

	local best, score = Listener:Best(time)
	if best and best ~= target and (not target or time - plannedAt >= REPLAN_EVERY) then
		if not target or score > math.max(0, Listener:Score(target, time)) * BETTER then
			hunt(best, time)
		end
	end

	if Listener.State == "Linger" then
		turnTowards(Listener.Yaw + sweep * 1.4, dt * 0.35)
		if time >= lingerUntil then
			prowl()
		end
	else
		if enraged and not target and time - plannedAt >= 1 then
			plannedAt = time
			local prey = nearestLiving()
			if prey then
				plan(prey.pos - ROOT)
			end
		end
		local ended = walk(speedNow(time), dt)
		if Listener.State == "Hunt" then
			if ended or (target.pos - feet()).Magnitude < ARRIVE then
				forget(target.time, target.pos)
				target = nil
				linger(time, Config.Listener.LingerTime)
			end
		elseif ended then
			linger(time, PROWL_PAUSE)
		end

		if (Listener.Pos - stuckPos).Magnitude > STUCK_MOVE then
			stuckPos, stuckAt = Listener.Pos, time
		elseif time - stuckAt > STUCK_AFTER and Listener.State ~= "Linger" then
			forget(time, feet())
			prowl()
		end
	end

	touch(time)
end

return Listener
