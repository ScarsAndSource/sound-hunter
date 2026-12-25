--!nonstrict
-- Strikes, claps, bottles and dying. Every one of them makes a noise first and asks questions later.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Signal = require(Shared.Signal)

local Combat = {
	Eliminated = Signal.new(), -- (actor, by, cause)
}

local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)
local UP = Vector3.new(0, 1, 0)
local LEEWAY = 0.05 -- seconds of clock disagreement forgiven on a cooldown
local STRIKE_HEIGHT = 5 -- no hitting people on the storey above
local TOO_CLOSE_TO_MISS = 1.5
local LOBBY_PING_EVERY = 0.4
local BOUNCE = 0.42 -- speed kept after hitting a wall
local HAND = UP * 1.5

local S
local bottles = {} -- in flight: { pos, velocity, bounced, thrownAt, actor }

local function now(): number
	return workspace:GetServerTimeNow()
end

local function canAct(actor): boolean
	return S.Round.Live and actor.state == "Alive"
end

function Combat:Init(services)
	S = services
end

-- Pure, so that tests and bots can ask the same question the server does.
function Combat:InCone(actor, yaw: number, target: Vector3): boolean
	local offset = target - actor.pos
	if math.abs(offset.Y) > STRIKE_HEIGHT then
		return false
	end
	local across = Vector3.new(offset.X, 0, offset.Z)
	local distance = across.Magnitude
	if distance > Config.Strike.Reach then
		return false
	elseif distance <= TOO_CLOSE_TO_MISS then
		return true
	end
	local facing = Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
	return facing:Dot(across.Unit) >= math.cos(math.rad(Config.Strike.HalfAngle))
end

function Combat:Strike(actor, yaw: number): boolean
	local time = now()
	if not canAct(actor) or time < actor.strikeReadyAt - LEEWAY then
		return false
	end
	actor.yaw = yaw
	actor.strikeReadyAt = time + Config.Strike.Cooldown
	S.Actors:SendSelf(actor, { strikeReadyAt = actor.strikeReadyAt })
	S.Noise:Emit({
		kind = Config.Noise.Strike,
		pos = actor.pos - ROOT,
		radius = Config.Strike.Radius,
		colour = actor.colour,
		actor = actor,
		yaw = yaw,
		stance = actor.stance,
	})

	local victim, nearest
	for _, other in S.Actors:Alive() do
		if other ~= actor and Combat:InCone(actor, yaw, other.pos) then
			local distance = (other.pos - actor.pos).Magnitude
			if (not nearest or distance < nearest) and S.Map:SeesBody(actor.pos, other.pos) then
				victim, nearest = other, distance
			end
		end
	end
	if victim then
		Combat:Eliminate(victim, actor, "Strike")
	end
	return true
end

function Combat:Clap(actor): boolean
	local time = now()
	if actor.state == "Lobby" then
		if time < (actor.lobbyPingAt or 0) then
			return false
		end
		actor.lobbyPingAt = time + LOBBY_PING_EVERY
		Net.Broadcast("LobbyPing", actor.id)
		return true
	end
	if not canAct(actor) or time < actor.clapReadyAt - LEEWAY then
		return false
	end
	actor.clapReadyAt = time + Config.Clap.Cooldown * S.Rules.Current.clapCooldown
	actor.stats.claps += 1
	S.Actors:SendSelf(actor, { clapReadyAt = actor.clapReadyAt })

	-- Only what is moving, near and in plain sight answers. Freezing always works.
	local echoes = {}
	for _, other in S.Actors:Alive() do
		if
			other ~= actor
			and other.stance ~= Config.Stance.Still
			and (other.pos - actor.pos).Magnitude <= Config.Clap.EchoRadius
			and S.Map:SeesBody(actor.pos, other.pos)
		then
			table.insert(echoes, { p = other.pos, y = other.yaw, s = other.stance, c = other.colour })
		end
	end
	local monster = S.Listener
	if
		monster:IsMoving()
		and (monster.Pos - actor.pos).Magnitude <= Config.Clap.EchoRadius
		and S.Map:SeesBody(actor.pos, monster.Pos)
	then
		table.insert(echoes, { p = monster.Pos, y = monster.Yaw, s = monster.Stance, c = 13 })
	end

	S.Noise:Emit({
		kind = Config.Noise.Clap,
		pos = actor.pos - ROOT,
		radius = Config.Clap.Radius,
		colour = actor.colour,
		actor = actor,
		yaw = actor.yaw,
		stance = actor.stance,
		echoes = echoes,
	})
	return true
end

-- velocity = (aim + (0, Lift, 0)).Unit * Speed, from 1.5 studs above the root centre.
function Combat:Throw(actor, direction: Vector3): boolean
	local time = now()
	if not canAct(actor) or actor.bottles <= 0 or time < actor.throwReadyAt - LEEWAY then
		return false
	end
	local aim = direction + UP * Config.Bottle.Lift
	if aim.Magnitude < 1e-3 then
		return false
	end
	actor.throwReadyAt = time + Config.Bottle.Cooldown
	actor.bottles -= 1
	actor.stats.throws += 1
	S.Actors:SendSelf(actor, { bottles = actor.bottles })

	-- It leaves from the middle of the body, never from an outstretched hand that might be inside a wall.
	table.insert(bottles, {
		pos = if S.Map:Cast(actor.pos, HAND) then actor.pos else actor.pos + HAND,
		velocity = aim.Unit * Config.Bottle.Speed,
		bounced = false,
		thrownAt = time,
		from = actor.pos - ROOT,
		actor = actor,
	})
	return true
end

local function smash(bottle, pos: Vector3)
	local floor = S.Map:FloorAt(pos)
	S.Noise:Emit({
		kind = Config.Noise.Bottle,
		pos = Vector3.new(pos.X, floor or pos.Y, pos.Z),
		radius = Config.Bottle.Radius,
		colour = 0,
		actor = bottle.actor,
		from = bottle.from,
	})
end

-- Advances one bottle. Returns where it broke, or nil while it is still flying.
local function fly(bottle, dt: number): Vector3?
	local left = dt
	for _ = 1, 3 do
		local displacement = bottle.velocity * left
		local hit = S.Map:Cast(bottle.pos, displacement)
		if not hit then
			bottle.pos += displacement
			return nil
		end
		local clear = hit.Position + hit.Normal * 0.1
		if hit.Normal.Y > 0.6 or (bottle.bounced and hit.Normal.Y > -0.6) then
			return clear
		end
		if hit.Normal.Y > -0.6 then
			bottle.bounced = true -- ceilings do not count as the one bounce
		end
		left *= 1 - math.clamp((hit.Position - bottle.pos).Magnitude / displacement.Magnitude, 0, 1)
		bottle.pos = clear
		bottle.velocity = (bottle.velocity - hit.Normal * (2 * bottle.velocity:Dot(hit.Normal))) * BOUNCE
		if left < 1e-3 then
			return nil
		end
	end
	return nil
end

function Combat:Step(dt: number)
	if #bottles == 0 then
		return
	end
	if not S.Round.Live then
		table.clear(bottles)
		return
	end
	local time = now()
	for index = #bottles, 1, -1 do
		local bottle = bottles[index]
		bottle.velocity -= UP * (Config.Bottle.Gravity * dt)
		local broke = fly(bottle, dt)
		if not broke and time - bottle.thrownAt > Config.Bottle.MaxTime then
			broke = bottle.pos
		end
		if broke then
			table.remove(bottles, index)
			smash(bottle, broke)
		elseif bottle.pos.Y < S.Map.Data.bounds.min.Y - 10 then
			table.remove(bottles, index)
		end
	end
end

-- Returns false when nothing happened: wrong moment, already dead, or the last one standing.
function Combat:Eliminate(actor, by, cause: string): boolean
	if not canAct(actor) then
		return false
	end
	local before = #S.Actors:Alive()
	if before <= 1 and cause ~= "Left" then
		return false
	end
	actor.diedAt = now()
	actor.placement = before
	actor.item = nil
	actor.mimic = false
	actor.bootsUntil = 0
	if by and by ~= actor then
		by.elims += 1
	else
		by = nil
	end

	S.Noise:Emit({
		kind = Config.Noise.Elim,
		pos = actor.pos - ROOT,
		radius = Config.Strike.ElimRadius,
		colour = actor.colour,
	})
	S.Actors:SetState(actor, "Ghost")
	S.Actors:SendSelf(actor, { item = false, itemUntil = 0, outside = 0 })
	Net.Broadcast("Elim", {
		id = actor.id,
		by = by and by.id,
		cause = cause,
		alive = before - 1,
		title = by and by.title,
		effect = by and by.effect,
	})
	Combat.Eliminated:Fire(actor, by, cause)
	return true
end

return Combat
