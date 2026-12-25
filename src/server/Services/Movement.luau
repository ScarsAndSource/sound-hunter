--!nonstrict
-- Decides where everybody really is. Clients propose; this file disposes, and turns distance walked into footsteps.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local Movement = {}

local STILL, CROUCH, WALK, SPRINT = 0, 1, 2, 3
local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)

local MAX_GAP = 0.35 -- seconds of missing packets that still earn walking distance
local SPEED_WINDOW = 0.3 -- long enough that one late packet does not look like a sprint
local SPEED_SLACK = 0.5
local STILL_AFTER = 0.2
local TINY = 0.02 -- studs per packet that count as standing still
local STEP_UP = 1.2 -- feet this close to a floor are on it
local SLOPE = 0.95 -- rise per stud walked, a little over 40 degrees
local AIR_TIME = 1 -- nobody falls for longer than this in a two-storey school
local LOUD_FALL = 8
local CORRECT_EVERY = 0.25
local SKIN = 0.3 -- keeps the centre of a body this far out of every wall
local SHIN = Vector3.new(0, 1.5, 0)
local CHEST = Vector3.new(0, 4.5, 0)
local BOT_TURN = 10 -- radians per second

local S

local function now(): number
	return workspace:GetServerTimeNow()
end

local function finite(value): boolean
	return type(value) == "number" and value == value and math.abs(value) < 1e5
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

function Movement:Init(services)
	S = services
end

function Movement:Start() end

function Movement:Reset(actor)
	local time = now()
	actor.motion = {
		budget = Config.Move.Burst,
		refilledAt = time,
		stride = 0.5, -- fraction of the way to the next footfall
		samples = { { t = time, d = 0 } },
		walked = 0,
		movedAt = -math.huge,
		correctedAt = -math.huge,
		groundY = actor.pos.Y - Config.Body.RootHeight,
		airSince = nil,
	}
end

local function reject(actor): boolean
	local motion = actor.motion
	local time = now()
	if actor.player and time - motion.correctedAt >= CORRECT_EVERY then
		motion.correctedAt = time
		Net.Send(actor.player, "Correct", actor.pos)
	end
	return false
end

-- A straight walk from one pair of feet to another, tested at shin and chest height.
local function legBlocked(from: Vector3, to: Vector3): boolean
	local delta = to - from
	if delta.Magnitude < 1e-4 then
		return false
	end
	local reach = delta + delta.Unit * SKIN
	for _, height in { SHIN, CHEST } do
		local hit = S.Map:Cast(from + height, reach)
		-- Clipping the crest of a ramp is fine. Going through a floor on the way down is not.
		if hit and not (hit.Normal.Y > 0.6 and math.abs(hit.Position.Y - to.Y) < 2) then
			return true
		end
	end
	return false
end

-- When packets are lost a corner looks like a wall, so try walking round it both ways before saying no.
local function pathBlocked(from: Vector3, to: Vector3): boolean
	if not legBlocked(from, to) then
		return false
	end
	if (to - from).Magnitude < 0.5 then
		return true
	end
	for _, corner in {
		Vector3.new(from.X, to.Y, from.Z), -- up onto a chair, then along
		Vector3.new(to.X, from.Y, to.Z), -- off a ledge, then down
		Vector3.new(to.X, from.Y, from.Z),
		Vector3.new(from.X, from.Y, to.Z),
	} do
		if (corner - from).Magnitude > 0.05 and not legBlocked(from, corner) and not legBlocked(corner, to) then
			return false
		end
	end
	return true
end

function Movement:StepRadius(stance: number, surface: string): number
	return Config.Move.StepRadius[stance] * (Config.Surface[surface] or 1) * S.Rules.Current.stepRadius
end

local function footfall(actor, stance: number)
	if now() < actor.bootsUntil then
		return
	end
	local surface = S.Map:SurfaceAt(actor.pos - ROOT)
	S.Noise:Emit({
		kind = Config.Noise.Step,
		pos = actor.pos - ROOT,
		radius = Movement:StepRadius(stance, surface),
		colour = actor.colour,
		actor = actor,
		yaw = actor.yaw,
		stance = stance,
		surface = surface,
	})
end

-- Speed over the last fraction of a second. Pauses in the packets do not dilute it for long.
local function measure(motion, time: number): number
	local samples = motion.samples
	table.insert(samples, { t = time, d = motion.walked })
	while #samples >= 2 and time - samples[2].t >= SPEED_WINDOW do
		table.remove(samples, 1)
	end
	local base = samples[1]
	return (motion.walked - base.d) / math.clamp(time - base.t, SPEED_WINDOW, SPEED_WINDOW * 2)
end

local function impliedStance(speed: number): number
	for stance = CROUCH, WALK do
		if speed <= Config.Move.Speed[stance] * Config.Move.Tolerance + SPEED_SLACK then
			return stance
		end
	end
	return SPRINT
end

-- Shared by people and bots: everything that follows from having moved `distance` studs.
local function advance(actor, distance: number, claimed: number)
	local motion = actor.motion
	local time = now()
	motion.walked += distance
	local speed = measure(motion, time)
	if distance <= TINY then
		if time - motion.movedAt > STILL_AFTER then
			actor.stance = STILL
			actor.speed = 0
		end
		return
	end
	motion.movedAt = time

	-- Bots move by the server's own clock, so only people need their claim checked.
	local stance = math.max(claimed, CROUCH)
	if actor.player then
		stance = math.max(stance, impliedStance(speed))
	end
	actor.stance = stance
	actor.speed = speed
	actor.stats.distance += distance
	if stance == SPRINT then
		actor.stats.sprinted = true
	end

	motion.stride += distance / Config.Move.Stride[stance]
	if motion.stride >= 1 then
		motion.stride %= 1 -- a lag spike makes one footfall, not a drum roll
		footfall(actor, stance)
	end
end

local function land(actor, feetY: number)
	local motion = actor.motion
	local drop = motion.groundY - feetY
	motion.groundY = feetY
	motion.airSince = nil
	if drop > LOUD_FALL then
		motion.stride = 0
		footfall(actor, SPRINT)
	end
end

-- Returns whether the move was believed.
function Movement:Submit(actor, pos: Vector3, yaw: number, stance: number): boolean
	if not S.Round.Live then
		return false -- everybody is held at their spawn during the drop, whatever their client says
	end
	if actor.state ~= "Alive" or typeof(pos) ~= "Vector3" or not finite(yaw) or not Config.Move.Speed[stance] then
		return false
	end
	if not (finite(pos.X) and finite(pos.Y) and finite(pos.Z)) then
		return reject(actor)
	end

	local motion = actor.motion
	local time = now()
	local topSpeed = Config.Move.Speed[if S.Rules.Current.crouchOnly then CROUCH else SPRINT]
	local elapsed = math.clamp(time - motion.refilledAt, 0, MAX_GAP)
	motion.refilledAt = time
	motion.budget = math.min(motion.budget, Config.Move.Burst) + topSpeed * Config.Move.Tolerance * elapsed

	local from = actor.pos - ROOT
	local feet = pos - ROOT
	local distance = flat(feet - from).Magnitude
	if distance > motion.budget or not S.Map:InBounds(feet) then
		return reject(actor)
	end

	local floor = S.Map:FloorAt(feet)
	if not floor then
		return reject(actor)
	end
	local grounded = feet.Y - floor <= STEP_UP
	if grounded then
		feet = Vector3.new(feet.X, floor, feet.Z)
	else
		-- Furniture is not a floor in the map data, but people do land on it.
		local hit = S.Map:Cast(pos, Vector3.new(0, -(Config.Body.RootHeight + 0.6), 0))
		if hit and hit.Normal.Y > 0.6 then
			grounded = true
			feet = Vector3.new(feet.X, hit.Position.Y, feet.Z)
		end
	end

	local forced = false
	if grounded then
		if feet.Y - from.Y > distance * SLOPE + STEP_UP then
			return reject(actor)
		end
	else
		local ceiling = if motion.airSince then from.Y + 0.05 else motion.groundY + 0.6
		if feet.Y > ceiling then
			return reject(actor)
		end
		motion.airSince = motion.airSince or time
		if time - motion.airSince > AIR_TIME then
			local hit = S.Map:Cast(pos, Vector3.new(0, -200, 0))
			feet = Vector3.new(feet.X, if hit then hit.Position.Y else floor, feet.Z)
			grounded = true
			forced = true
		end
	end

	if pathBlocked(from, feet) then
		return reject(actor)
	end

	motion.budget -= distance
	actor.yaw = yaw % (2 * math.pi)
	if distance > 1e-3 or math.abs(feet.Y - from.Y) > 1e-3 then
		actor.pos = feet + ROOT
	else
		distance = 0
	end
	if grounded then
		land(actor, feet.Y)
	end
	advance(actor, distance, if grounded then stance else math.max(stance, CROUCH))
	if forced then
		reject(actor) -- accepted, but the client still has to be told where the floor is
	end
	return true
end

-- Walks a bot in a straight line towards a floor-level point. Returns reached, blocked.
function Movement:MoveBot(actor, target: Vector3, stance: number, dt: number): (boolean, boolean)
	local from = actor.pos - ROOT
	local offset = flat(target - from)
	local distance = offset.Magnitude
	if S.Rules.Current.crouchOnly then
		stance = math.min(stance, CROUCH)
	end
	local travel = math.min(distance, Config.Move.Speed[stance] * dt)
	if distance < 0.05 or travel <= 0 then
		advance(actor, 0, stance)
		return distance < 0.3, false
	end

	local heading = offset.Unit
	local wanted = math.atan2(-heading.X, -heading.Z)
	local turn = (wanted - actor.yaw + math.pi) % (2 * math.pi) - math.pi
	actor.yaw += math.clamp(turn, -BOT_TURN * dt, BOT_TURN * dt)

	local to = from + heading * travel
	local floor = S.Map:FloorAt(to)
	if not floor or S.Map:Cast(from + CHEST, heading * (travel + SKIN)) then
		advance(actor, 0, stance)
		return false, true
	end
	actor.pos = Vector3.new(to.X, floor, to.Z) + ROOT
	land(actor, floor)
	advance(actor, travel, stance)
	return distance - travel < 0.3, false
end

function Movement:Step()
	local time = now()
	for _, actor in S.Actors:Alive() do
		-- Silence from a client means it is standing still, not that it has vanished.
		if time - actor.motion.movedAt > STILL_AFTER then
			actor.stance = STILL
			actor.speed = 0
		end
	end
end

return Movement
