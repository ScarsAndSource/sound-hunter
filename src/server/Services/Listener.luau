--!nonstrict
--[[
	The thing that lives in the boiler room. It cannot see. It does not need to.

	What it does, and what it sounds like while it does it, because every one of these can be learned:
	  Prowl   walks its rounds, mostly to places where it has heard somebody before. Steps, now and then a click
	  Heard   stops dead. Not a sound. It has heard something, and this is the moment to stop moving
	  Hunt    goes to where the noise was, not to who made it
	  Listen  stands there, clicking, and hears better than usual. You can be two metres away if you are still
	  Search  tries a few places round about
	  Check   stands in front of a cupboard and takes its time. Nails down the side, breath, one click. It looks into empty ones too
	  Follow  walks behind somebody, stepping when they step and stopping just after they stop
	  Loom    has reached somebody, and stands over them. Whoever does not move is left alone. Whoever moves is not
	  Feed    stays with whoever it took, breathing. It is not interested in you, unless you come close
	  Lurk    goes to a doorway and stands behind it, or hangs over it. Its breath is all there is to hear

	And a few things it does only because it has been alone for so long. None of them hurts anybody, and all of them give it away:
	  it hums on its rounds, and stops in the middle when it hears something; it claps back; when lightning strikes it is standing
	  there, looking at you; and when it has let you go it stops after a few steps, and turns its head.
]]
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local MapKit = require(Shared.MapKit)
local Palette = require(Shared.Palette)

local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)

local Listener = {
	Pos = ROOT, -- root centre, like every other body
	Yaw = 0,
	Stance = Config.Stance.Still,
	State = "Gone", -- "Asleep" | "Prowl" | "Heard" | "Hunt" | "Listen" | "Search" | "Check" | "Follow" | "Loom" | "Lurk" | "Feed" | "Linger" | "Gone"
}

local FRESH = 3.2 -- seconds a noise counts as "just now" for the final rush, its own hesitation included
local RUSH = 1.6 -- seconds it can keep that up
local LOUD = 20 -- radius of a noise worth running for. Anything fainter it only walks to
local MISHEARS = 0.05 -- studs of error per stud of distance, so the last place you were heard is not quite where you are
local GIVEN_AWAY = 1.2 -- seconds after a noise in which standing still does not help yet
local BESIDE_YOU = 9 -- studs from somebody within which a noise they caused gives them away
local SAME_PLACE = 8 -- studs: noises this close together are one thing to investigate
local BETTER = 1.2 -- a new noise must beat the current one by this much, or it dithers
local REPLAN_EVERY = 0.25
local ARRIVE = 1.5
local TURN = 7 -- radians per second
local STUCK_AFTER = 1.5
local STUCK_MOVE = 0.75
local PROWL_PAUSE = 1
local SETTLE = 0.9 -- seconds between arriving and the first click
local ALONG = 3.7 -- how far a hand reaches
local HAUNTS = 10 -- places it remembers somebody having been
local CURIOUS = 0.6 -- share of its rounds that go past one of them
local ENRAGED = 1.15
local MAX_MEMORY = 24

local S
local rng = Random.new()
local noises = {} -- { pos, radius, time, credit, kind, from?, trick? }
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
local pauseUntil, listenUntil, waitUntil, rushUntil = 0, 0, 0, 0
local clickAt, dragAt, breathAt = 0, 0, 0
local searches, searchAround = 0, Vector3.zero
local soft = false -- it is putting its feet down carefully
local fooled = 0 -- bottles it has walked to and found nobody
local haunts = {} -- { pos, time, weight }
local loudAt = {} -- [actor] = when they last made a noise
local prey -- the actor it is following or standing over
local preyAt, preyPos, followUntil = 0, Vector3.zero, 0
local loomFrom, loomUntil = 0, 0
local meddler -- somebody who made a noise beside it while it was standing over somebody else
local met, followed, spared = {}, {}, {} -- [actor] = times stood over, times followed, left alone until
local cupboard -- the hide it is on its way to, or standing in front of
local known, looked = {}, {} -- [hide] = times it heard somebody in there, when it last looked in
local checkUntil, scratchAt, peekAt = 0, 0, 0
local notes, noteAt = 0, 0 -- left of the tune, and when the next one is due
local answerDue, answerAt = nil, 0 -- when it claps back, and when it may do so again
local glanceAt, glancePos = nil, Vector3.zero -- when it stops and looks back, and at what
local hanging = false -- it is waiting on the ceiling
local wet = false
local doors -- nodes beside a doorway: { pos, towards }

local IGNORED = {
	[Config.Noise.ListenerStep] = true,
	[Config.Noise.Scream] = true,
	[Config.Noise.Snore] = true,
	[Config.Noise.Hum] = true,
}

local BUSY = { Check = true, Heard = true, Hunt = true, Listen = true, Search = true, Follow = true, Loom = true }
local QUIET_ENOUGH = 40 -- radius: walkers get followed, runners get chased
local ONE_TOO_MANY = 0.62 -- seconds it goes on walking after you have stopped
local LURES = { [Config.Noise.Bottle] = true, [Config.Noise.Hazard] = true, [Config.Noise.Flare] = true }

-- Loud and deliberate enough to call it away. A door is neither: somebody only walked through it.
local function lures(spec): boolean
	return LURES[spec.kind] == true and spec.surface ~= "Door"
end

local ANSWERS = { Prowl = true, Lurk = true, Linger = true, Search = true, Listen = true, Heard = true, Hunt = true }
local OCCUPIED = { Asleep = true, Gone = true, Loom = true, Check = true } -- lightning does not turn its head then
local SHARP = { Check = true, Listen = true, Lurk = true, Heard = true }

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
	local actor = spec.actor
	-- A bottle breaking down the corridor says nothing about where the arm is now.
	local present = actor ~= nil and (spec.pos - (actor.pos - ROOT)).Magnitude < BESIDE_YOU
	if present then
		loudAt[actor] = time
	end
	if actor and spec.kind == Config.Noise.Step and time < (spared[actor] or 0) then
		return
	end
	if Listener.State == "Loom" then
		local beside = (spec.pos - feet()).Magnitude <= Config.Listener.Beside
		if present and actor ~= prey and not spec.fake and spec.radius >= LOUD and time >= loomFrom and beside then
			meddler = actor -- dealt with in its own step, not in the middle of theirs
			return
		end
		-- Otherwise only one person matters now. A bottle in the next room still might.
		if not lures(spec) or time < loomFrom or beside then
			return
		end
	elseif Listener.State == "Follow" then
		if actor == prey and not spec.fake then
			preyAt, preyPos = time, spec.pos
			if spec.radius < QUIET_ENOUGH then
				return -- as long as you walk, it walks
			end
		elseif not lures(spec) and not (actor and spec.radius >= QUIET_ENOUGH and (spec.pos - feet()).Magnitude <= Config.Listener.Distract) then
			return -- it has made its choice
		end
	end
	if spec.kind == Config.Noise.Clap and actor and not spec.fake and not enraged and ANSWERS[Listener.State] and time >= answerAt and rng:NextNumber() < Config.Listener.AnswerChance then
		answerAt = time + Config.Listener.AnswerEvery
		answerDue = time + rng:NextNumber(Config.Listener.AnswerAfter[1], Config.Listener.AnswerAfter[2])
	end
	if Listener.State == "Feed" and (spec.pos - feet()).Magnitude > Config.Listener.FeedEars then
		return
	end
	if Listener.State == "Lurk" and not enraged and not lures(spec) and (spec.pos - feet()).Magnitude > Config.Listener.Patient then
		return -- it has decided to wait for somebody to come to it
	end
	local sharp = if SHARP[Listener.State] then Config.Listener.SharpEars else 1
	if (spec.pos - feet()).Magnitude > Listener:Earshot(spec.radius) * sharp * S.Director:Ears() then
		return
	end
	if BUSY[Listener.State] and not enraged and not lures(spec) and (spec.pos - feet()).Magnitude > Config.Listener.Focus then
		return
	end
	local pos, trick = spec.pos, false
	if spec.from and fooled >= Config.Listener.Learns then
		-- It has walked to enough broken bottles. This time it goes to where the arm was.
		pos, trick = spec.from, true
	end
	local hide = S.Map:HideAt(pos)
	if hide then
		pos = hide.front -- it will not fold itself into a cupboard. It will stand outside
	else
		local error = math.min(4, (pos - feet()).Magnitude * MISHEARS)
		pos += Vector3.new(rng:NextNumber(-error, error), 0, rng:NextNumber(-error, error))
	end
	table.insert(noises, { pos = pos, radius = spec.radius, time = time, credit = spec.owner or spec.actor, maker = if spec.fake then nil else spec.actor, kind = spec.kind, trick = trick, hide = hide })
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
			if noise.maker and score > 0 then
				score *= S.Director:Interest(noise.maker)
			end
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

-- A sound it makes on purpose, or cannot help. On the wire it is one of its steps with a name instead of a floor.
local function tell(name: string, radius: number)
	S.Noise:Emit({
		kind = Config.Noise.ListenerStep,
		pos = feet(),
		radius = radius,
		colour = Palette.ListenerIndex,
		yaw = Listener.Yaw,
		stance = Listener.Stance,
		surface = name,
		tell = true,
	})
end

local function between(range): number
	return rng:NextNumber(range[1], range[2])
end

local function click(time: number)
	if time >= clickAt then
		clickAt = time + between(Config.Listener.ClickEvery)
		tell("Click", Config.Listener.ClickRadius)
	end
end

-- The next note of the tune.
local function hum(time: number)
	notes -= 1
	noteAt = time + Config.Listener.NoteEvery
	tell("Tune", Config.Listener.TuneRadius)
end

local function remember(pos: Vector3, weight: number, time: number)
	for _, haunt in haunts do
		if (haunt.pos - pos).Magnitude < 14 then
			haunt.pos, haunt.time, haunt.weight = pos, time, math.min(120, haunt.weight * 0.8 + weight)
			return
		end
	end
	table.insert(haunts, { pos = pos, time = time, weight = weight })
	if #haunts > HAUNTS then
		table.remove(haunts, 1)
	end
end

-- Somewhere it has heard people before, that it is not standing in already.
local function haunt(time: number): Vector3?
	local total, choices = 0, {}
	for _, entry in haunts do
		if (entry.pos - feet()).Magnitude > 24 then
			local weight = entry.weight / (1 + (time - entry.time) / 40)
			total += weight
			table.insert(choices, { pos = entry.pos, weight = weight })
		end
	end
	local pick = rng:NextNumber() * total
	for _, choice in choices do
		pick -= choice.weight
		if pick <= 0 then
			return choice.pos
		end
	end
	return nil
end

-- Beside every doorway, just inside: the last place anybody looks.
local function doorways()
	if doors then
		return doors
	end
	doors = {}
	local nav, data = S.Map.Nav, S.Map.Data
	for _, pair in nav.links do
		local a, b = nav.nodes[pair[1]], nav.nodes[pair[2]]
		local one, other = MapKit.RoomAt(data, a + ROOT), MapKit.RoomAt(data, b + ROOT)
		-- A point in the doorway itself belongs to no room, and nobody waits in a doorway.
		if one ~= other and math.abs(a.Y - b.Y) < 1 then
			if one then
				table.insert(doors, { pos = a, towards = b })
			end
			if other then
				table.insert(doors, { pos = b, towards = a })
			end
		end
	end
	return doors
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
	local time = now()
	Listener.State = "Prowl"
	target, lure = nil, nil
	notes = 0
	local place = S.Director:Stage() or S.Director:Where() or (if rng:NextNumber() < CURIOUS then haunt(time) else nil)
	prey = nil
	soft = place ~= nil and not enraged and rng:NextNumber() < 0.4
	clickAt = time + rng:NextNumber(1.2, 3)
	plan(place or S.Map.Nav:RandomPoint(rng))
end

local function halt()
	Listener.Stance = Config.Stance.Still
	sweep = if rng:NextNumber() < 0.5 then -1 else 1
	path = {}
	pathIndex = 1
end

local function linger(time: number, seconds: number)
	Listener.State = "Linger"
	lingerUntil = time + if enraged then seconds * 0.4 else seconds
	halt()
end

-- It stands where the noise was, and now it is the one keeping quiet enough to hear you.
local function listen(time: number, seconds: number)
	Listener.State = "Listen"
	listenUntil = time + seconds
	clickAt = time + SETTLE
	halt()
	tell("Turn", Config.Listener.TurnRadius)
end

-- Another place to look, near where the noise was.
local function search()
	local from = feet()
	local best, bestScore
	for _, node in S.Map.Nav.nodes do
		local away = (node - searchAround).Magnitude
		if away < 30 and math.abs(node.Y - searchAround.Y) < 4 and (node - from).Magnitude > 8 then
			local score = rng:NextNumber(0, 24) - away * 0.5
			if not best or score > bestScore then
				best, bestScore = node, score
			end
		end
	end
	if not best then
		return false
	end
	Listener.State = "Search"
	soft = false
	plan(best)
	return true
end

-- It would rather you came to it.
local function lurk(time: number): boolean
	local from = feet()
	local best, bestScore
	for _, door in doorways() do
		local away = (door.pos - from).Magnitude
		if away > 6 and away < 42 and math.abs(door.pos.Y - from.Y) < 4 then
			local low = S.Map:Cast(door.pos + ROOT, Vector3.new(0, Config.Listener.HangHeight, 0)) ~= nil
			local score = rng:NextNumber(0, 20) - away * 0.3 + (if low then 8 else 0)
			if not best or score > bestScore then
				best, bestScore = door, score
			end
		end
	end
	if not best then
		return false
	end
	Listener.State = "Lurk"
	soft = true
	waitUntil = 0 -- set on arrival
	searchAround = best.towards
	plan(best.pos)
	return true
end

local function approach(hide)
	Listener.State = "Check"
	cupboard, checkUntil = hide, 0
	soft = false
	plan(hide.front)
end

-- Goes to look into a cupboard near where the noise was. Any cupboard: it does not know who is in it, and neither do you.
local function visit(time: number): boolean
	local best, nearest
	for _, hide in S.Map.Data.hides or {} do
		local away = (hide.pos - searchAround).Magnitude
		if away < Config.Listener.CheckNear and math.abs(hide.pos.Y - feet().Y) < 4 and time - (looked[hide] or -math.huge) > 40 then
			if not nearest or away < nearest then
				best, nearest = hide, away
			end
		end
	end
	if not best then
		return false
	end
	approach(best)
	return true
end

local function giveUp(time: number)
	if rng:NextNumber() < Config.Listener.CheckChance and visit(time) then
		return
	end
	if searches > 0 then
		searches -= 1
		if search() then
			return
		end
	end
	if rng:NextNumber() < 0.45 and lurk(time) then
		return
	end
	prowl()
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

local function spare(actor, time: number)
	local first, more, most = table.unpack(Config.Listener.Spared)
	spared[actor] = time + math.min(most, first + more * math.max(0, (met[actor] or 0) - 1))
end

local function hunt(noise, time: number)
	local lockedOn = Listener.State ~= "Hunt"
	target, lure = noise, noise
	plannedAt = time
	Listener.State = "Hunt"
	soft = false
	plan(noise.pos)
	if noise.radius >= LOUD and time - noise.time <= FRESH and (noise.pos - feet()).Magnitude <= Config.Listener.RageRange then
		rushUntil = time + RUSH
		if lockedOn then
			scream(time)
		end
	end
end

-- The first thing it does about a noise is nothing at all.
local function notice(noise, time: number)
	remember(noise.pos, noise.radius, time)
	if Listener.State == "Loom" and prey then
		spare(prey, time) -- called off. Whoever it was standing over has earned the time
		prey = nil
	end
	if Listener.State == "Heard" then
		target, lure = noise, noise
	elseif enraged or Listener.State == "Hunt" then
		hunt(noise, time)
	else
		target, lure = noise, noise
		plannedAt = time
		Listener.State = "Heard"
		pauseUntil = time + between(Config.Listener.Pause)
		if answerDue then
			pauseUntil = math.max(pauseUntil, answerDue + 0.9) -- it waits to see whether you do it again
		end
		halt()
		if noise.trick then
			tell("Turn", Config.Listener.TurnRadius) -- the head goes round, away from the glass
		end
	end
end

local function follow(noise, time: number)
	prey = noise.maker
	target, lure = nil, noise
	table.clear(noises)
	Listener.State = "Follow"
	soft = false
	followed[prey] = (followed[prey] or 0) + 1
	preyAt, preyPos = time, if noise.hide then noise.hide.pos else noise.pos
	followUntil = time + between(Config.Listener.FollowTime)
	plannedAt = 0
	breathAt = time + 2
	path, pathIndex = {}, 1
end

-- Somebody walking gets company. Somebody running gets chased.
local function worthFollowing(noise): boolean
	local maker = noise.maker
	if not maker or maker.state ~= "Alive" or noise.kind ~= Config.Noise.Step or noise.radius >= QUIET_ENOUGH then
		return false
	end
	local away = (noise.pos - feet()).Magnitude
	return away > 7 and away < Config.Listener.Focus and rng:NextNumber() < 0.9 / (1 + 0.5 * (followed[maker] or 0))
end

-- How long somebody has to stop moving. The order to stop has to reach them and the news that they did has to come back.
function Listener:Grace(actor): number
	local lag = 0
	if actor.player then
		local ok, ping = pcall(function()
			return actor.player:GetNetworkPing()
		end)
		lag = if ok and type(ping) == "number" and ping == ping then math.clamp(ping, 0, Config.Listener.MaxLag) else 0
	end
	return Config.Listener.LoomGrace + lag
end

local function loom(actor, time: number)
	prey = actor
	target, meddler = nil, nil
	table.clear(noises)
	Listener.State = "Loom"
	met[actor] = (met[actor] or 0) + 1
	loomFrom = time + Listener:Grace(actor)
	loomUntil = loomFrom + between(Config.Listener.LoomTime)
	breathAt = loomFrom
	halt()
	local offset = actor.pos - Listener.Pos
	if Vector3.new(offset.X, 0, offset.Z).Magnitude > 0.2 then
		Listener.Yaw = math.atan2(-offset.X, -offset.Z) % (2 * math.pi)
	end
	tell("Loom", Config.Listener.LoomRadius)
end

-- Standing in front of a cupboard, in no hurry at all.
local function look(hide, time: number)
	Listener.State = "Check"
	cupboard, looked[hide] = hide, time
	checkUntil = time + between(Config.Listener.CheckTime)
	scratchAt, breathAt, peekAt = time + 0.5, time + 1.9, checkUntil - 1.4
	halt()
end

-- Nobody within a few steps of a broken bottle: it has been had.
local function arrive(time: number)
	local noise = target
	target = nil
	forget(noise.time, noise.pos)
	if noise.kind == Config.Noise.Bottle and not noise.trick then
		local somebody = false
		for _, actor in S.Actors:Alive() do
			somebody = somebody or (actor.pos - Listener.Pos).Magnitude < 12
		end
		if not somebody then
			fooled += 1
		end
	end
	if enraged then
		linger(time, Config.Listener.LingerTime)
		return
	end
	if noise.hide then
		known[noise.hide] = (known[noise.hide] or 0) + 1
		searches = 0
		look(noise.hide, time)
		return
	end
	searchAround = noise.pos
	searches = rng:NextInteger(Config.Listener.Searches[1], Config.Listener.Searches[2])
	listen(time, Config.Listener.ListenTime)
end

local function speedNow(time: number): number
	local speed = Config.Listener.Prowl
	if Listener.State == "Hunt" then
		speed = if time < rushUntil then Config.Listener.Rage elseif target and (target.radius < LOUD or (target.pos - feet()).Magnitude > Config.Listener.Far) then Config.Listener.Prowl else Config.Listener.Hunt
	elseif Listener.State ~= "Prowl" then
		speed = Config.Listener.Search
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

local function footfall(radius: number)
	S.Noise:Emit({
		kind = Config.Noise.ListenerStep,
		pos = feet(),
		radius = radius,
		colour = Palette.ListenerIndex,
		yaw = Listener.Yaw,
		stance = if Listener.Stance == Config.Stance.Still then Config.Stance.Walk else Listener.Stance,
		surface = S.Map:SurfaceAt(feet()),
	})
end

local function faceAtOnce(at: Vector3)
	local offset = at - Listener.Pos
	if Vector3.new(offset.X, 0, offset.Z).Magnitude > 0.2 then
		Listener.Yaw = math.atan2(-offset.X, -offset.Z) % (2 * math.pi)
	end
end

-- Stops where it is, turned towards something, at once.
local function lingerAt(at: Vector3, time: number, seconds: number)
	Listener.State = "Linger"
	lingerUntil = time + seconds
	halt()
	sweep = 0
	faceAtOnce(at)
end

-- The first stroke of lightning. Whoever it could see, if it could see, sees it.
local function lightning(time: number)
	local before = wet
	wet = S.Director:Raining()
	if not wet or before or enraged or OCCUPIED[Listener.State] then
		return
	end
	local someone, nearest
	for _, actor in S.Actors:Alive() do
		local away = (actor.pos - Listener.Pos).Magnitude
		if away < Config.Listener.StandRadius and (not nearest or away < nearest) and S.Map:Sees(Listener.Pos, actor.pos) then
			someone, nearest = actor, away
		end
	end
	if someone then
		if Listener.State == "Feed" then
			faceAtOnce(someone.pos) -- it does not get up
		else
			target = nil
			lingerAt(someone.pos, time, Config.Listener.StandTime)
		end
		tell("Stand", Config.Listener.StandRadius)
	end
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
			footfall(if soft then Config.Listener.SoftStep elseif Listener.State == "Follow" then Config.Listener.FollowStep else Config.Listener.StepRadius)
		end
	end
	return pathIndex > #path
end

-- Passing a row of lockers, it lets its nails run along them.
local function trail(time: number)
	if soft or time < dragAt then
		return
	end
	dragAt = time + 0.3
	local right = Vector3.new(math.cos(Listener.Yaw), 0, -math.sin(Listener.Yaw)) * ALONG
	for _, side in { right, -right } do
		local hit = S.Map:Cast(Listener.Pos, side)
		if hit and hit.Instance:GetAttribute("Surface") == "Metal" then
			dragAt = time + rng:NextNumber(1.5, 2)
			tell("Drag", Config.Listener.DragRadius)
			return
		end
	end
end

-- In a cupboard, not moving, and quiet for a moment: there is nobody there. In overtime there is.
function Listener:Hidden(actor, time: number): boolean
	return actor.stance == Config.Stance.Still
		and time - (loudAt[actor] or -math.huge) >= GIVEN_AWAY
		and S.Map:HideAt(actor.pos - ROOT) ~= nil
end

-- It takes whoever it can still hear. Somebody who has frozen it has to walk into.
function Listener:Reach(actor, time: number): number
	if time < (spared[actor] or 0) and not enraged then
		return 0
	elseif Listener.State == "Feed" then
		return Config.Listener.StillReach
	elseif not enraged and Listener:Hidden(actor, time) then
		return 0
	elseif enraged or actor.stance ~= Config.Stance.Still or time - (loudAt[actor] or -math.huge) < GIVEN_AWAY then
		return Config.Listener.Radius
	end
	return Config.Listener.StillReach
end

local function face(pos: Vector3, dt: number)
	local offset = pos - feet()
	if Vector3.new(offset.X, 0, offset.Z).Magnitude > 0.5 then
		turnTowards(math.atan2(-offset.X, -offset.Z), dt)
	end
end

local function take(actor, time: number): boolean
	local credit = lure and lure.credit
	if not S.Combat:Eliminate(actor, nil, "Listener") then
		return false
	end
	if credit and credit ~= actor then
		credit.stats.luredElims += 1
	end
	target, prey = nil, nil
	table.clear(noises) -- the scream it just caused is not news, and nothing before it matters now
	if enraged then
		linger(time, Config.Listener.LingerTime)
	else
		Listener.State = "Feed"
		waitUntil = time + between(Config.Listener.Feed)
		breathAt = time + 2.5
		notes, noteAt = if rng:NextNumber() < Config.Listener.Lullaby then Config.Listener.Notes else 0, time + 3.6
		halt()
	end
	return true
end

-- Reaching somebody is not the end of them. Not the first time, and never if they stand still.
local function touch(time: number)
	if Listener.State == "Loom" then
		return
	end
	-- The nearest, not whoever happens to be first on the list.
	local actor, nearest
	for _, other in S.Actors:Alive() do
		local away = (other.pos - Listener.Pos).Magnitude
		if (not nearest or away < nearest) and away <= Listener:Reach(other, time) and S.Map:SeesBody(Listener.Pos, other.pos) then
			actor, nearest = other, away
		end
	end
	if not actor then
		return
	end
	local merciful = (met[actor] or 0) < Config.Listener.Mercy or actor.stance == Config.Stance.Still or (actor.isBot and S.Director:Ahead())
	if not enraged and merciful then
		loom(actor, time)
	else
		take(actor, time)
	end
end

-- It has let you go. You are nearly sure.
local function lookBack(time: number, at: Vector3)
	if not enraged and rng:NextNumber() < Config.Listener.LookBackChance then
		glanceAt, glancePos = time + between(Config.Listener.LookBack), at
	end
end

local function standOver(time: number, dt: number)
	if meddler then
		local other = meddler
		meddler = nil
		if other.state == "Alive" then
			if prey and prey.state == "Alive" then
				spare(prey, time)
			end
			lure = nil
			loom(other, time)
			return
		end
	end
	if not prey or prey.state ~= "Alive" then
		prowl()
		return
	end
	face(prey.pos - ROOT, dt)
	if time >= breathAt then
		breathAt = time + 1.5
		tell("Breath", Config.Listener.LoomRadius)
	end
	if time >= loomFrom and (prey.stance ~= Config.Stance.Still or (loudAt[prey] or -math.huge) > loomFrom) then
		if not (prey.isBot and S.Director:Ahead()) and take(prey, time) then
			return
		end
	end
	if time >= loomUntil then
		spare(prey, time)
		local at = prey.pos
		prowl()
		lookBack(time, at)
	end
end

local function lookInto(time: number, dt: number)
	face(cupboard.pos, dt)
	if time >= scratchAt then
		scratchAt = math.huge
		tell("Drag", Config.Listener.DragRadius)
	elseif time >= peekAt then
		peekAt = math.huge
		if (known[cupboard] or 0) > Config.Listener.Trust then
			-- It has heard somebody in here once too often.
			for _, actor in S.Actors:Alive() do
				if S.Map:HideAt(actor.pos - ROOT) == cupboard then
					known[cupboard] = 0
					loom(actor, time)
					return
				end
			end
		end
		tell("Click", Config.Listener.ClickRadius)
	elseif time >= breathAt then
		breathAt = time + 1.8
		tell("Breath", Config.Listener.BreathRadius)
	end
	if time >= checkUntil then
		local at = cupboard.pos + ROOT
		giveUp(time)
		lookBack(time, at)
	end
end

-- Two sets of footsteps that are nearly one.
local function trailPrey(time: number, dt: number)
	if not prey or prey.state ~= "Alive" then
		prowl()
		return
	end
	local away = (preyPos - feet()).Magnitude
	if time - preyAt > Config.Listener.Loses then
		searchAround, searches = preyPos, 1
		local hide = S.Map:HideAt(preyPos)
		if hide then
			-- The steps went in there and did not come out.
			known[hide] = (known[hide] or 0) + 1
			approach(hide)
			return
		end
		listen(time, Config.Listener.ListenTime)
	elseif time >= followUntil and time - preyAt < 1 then
		if (followed[prey] or 0) > 1 and S.Director.Mood ~= "Calm" then
			hunt({ pos = preyPos, radius = LOUD, time = time, credit = prey, maker = prey, kind = Config.Noise.Step }, time)
		else
			-- And then there is only one set again.
			spare(prey, time)
			if not lurk(time) then
				prowl()
			end
		end
	elseif time - preyAt < ONE_TOO_MANY and away > Config.Listener.Gap then
		if time - plannedAt > 0.4 then
			plannedAt = time
			plan(preyPos)
		end
		walk(if away > Config.Listener.Gap + 7 then Config.Listener.Hunt else 10, dt)
	else
		if Listener.Stance ~= Config.Stance.Still then
			halt()
		end
		face(preyPos, dt * 0.6)
		if time - preyAt > 1.4 and time >= breathAt then
			breathAt = time + 2.4
			tell("Breath", Config.Listener.BreathRadius)
		end
	end
end

local function wake(time: number)
	scream(time, true)
	table.clear(noises) -- it was asleep: only what happens from now on counts
	prowl()
end

-- Who it is after, if it is after somebody. For the director and for tests.
function Listener:Subject()
	if Listener.State == "Loom" or Listener.State == "Follow" then
		return prey
	elseif Listener.State == "Heard" or Listener.State == "Hunt" then
		return target and target.maker
	end
	return nil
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
	fooled, searches, soft = 0, 0, false
	haunts, loudAt = {}, {}
	met, followed, spared, prey, meddler = {}, {}, {}, nil, nil
	pauseUntil, listenUntil, waitUntil, rushUntil = 0, 0, 0, 0
	cupboard, checkUntil = nil, 0
	known, looked = {}, {}
	notes, noteAt, answerDue, answerAt, glanceAt, hanging, wet = 0, 0, nil, 0, nil, false, false
	clickAt, dragAt, breathAt = 0, 0, 0
	wakeAt = time + Config.Listener.SleepTime * S.Rules.Current.listenerSleep
	snoreAt = time + 1
	screamAt = 0
end

function Listener:End()
	Listener.State = "Gone"
	Listener.Stance = Config.Stance.Still
	noises = {}
	target, lure = nil, nil
	loudAt, haunts = {}, {}
	met, followed, spared, prey, meddler = {}, {}, {}, nil, nil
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
		if Listener.State ~= "Hunt" then
			prowl() -- no more standing about
		end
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

-- Every state in which it is on its feet and going somewhere.
local function go(time: number, dt: number)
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
			arrive(time)
			return
		end
	else
		trail(time)
		if Listener.State == "Prowl" and not soft and not enraged then
			if notes > 0 then
				if time >= noteAt then
					hum(time)
					clickAt = time + rng:NextNumber(4, 7)
				end
			elseif time >= clickAt then
				clickAt = time + rng:NextNumber(4, 7)
				if rng:NextNumber() < Config.Listener.TuneChance then
					notes, noteAt = Config.Listener.Notes, time
				else
					tell("Click", Config.Listener.ClickRadius)
				end
			end
		end
		if ended then
			if Listener.State == "Search" then
				listen(time, Config.Listener.ListenTime * 0.55)
			elseif Listener.State == "Check" then
				if (cupboard.front - feet()).Magnitude < 3 then
					look(cupboard, time)
				else
					prowl()
				end
			elseif Listener.State == "Lurk" then
				waitUntil = time + between(Config.Listener.WaitTime)
				breathAt = time + 1.5
				halt()
				local above = S.Map:Cast(Listener.Pos, Vector3.new(0, Config.Listener.HangHeight, 0))
				if above and above.Position.Y - feet().Y > 12 and rng:NextNumber() < Config.Listener.HangChance then
					hanging = true
					breathAt = time + 0.5
				end
			else
				linger(time, PROWL_PAUSE)
			end
			return
		end
	end

	if (Listener.Pos - stuckPos).Magnitude > STUCK_MOVE then
		stuckPos, stuckAt = Listener.Pos, time
	elseif time - stuckAt > STUCK_AFTER then
		forget(time, feet())
		prowl()
	end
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
			notice(best, time)
		end
	end

	lightning(time)
	if answerDue and time >= answerDue then
		answerDue = nil
		if Listener.State == "Heard" or Listener.State == "Hunt" then
			tell("Answer", Config.Listener.AnswerRadius)
		end
	end
	if glanceAt and time >= glanceAt then
		glanceAt = nil
		if Listener.State == "Prowl" then
			lingerAt(glancePos, time, 1.7)
			tell("Turn", Config.Listener.TurnRadius)
		end
	end

	local state = Listener.State
	if state == "Linger" then
		turnTowards(Listener.Yaw + sweep * 1.4, dt * 0.35)
		if time >= lingerUntil then
			prowl()
		end
	elseif state == "Heard" then
		face(target.pos, dt * 0.5)
		if time >= pauseUntil then
			if worthFollowing(target) then
				follow(target, time)
			else
				hunt(target, time)
			end
		end
	elseif state == "Check" and checkUntil > 0 then
		lookInto(time, dt)
	elseif state == "Follow" then
		trailPrey(time, dt)
	elseif state == "Loom" then
		standOver(time, dt)
	elseif state == "Listen" then
		turnTowards(Listener.Yaw + sweep * 1.4, dt * 0.2)
		click(time)
		if time >= listenUntil then
			giveUp(time)
		end
	elseif state == "Feed" or (state == "Lurk" and waitUntil > 0) then
		if state == "Lurk" then
			face(searchAround, dt * 0.4)
		end
		if state == "Feed" and notes > 0 and time >= noteAt then
			hum(time)
			breathAt = math.max(breathAt, time + 2.2)
		elseif time >= breathAt then
			breathAt = time + between(Config.Listener.BreathEvery)
			tell(if hanging then "Above" else "Breath", Config.Listener.BreathRadius)
		end
		if time >= waitUntil and not (state == "Feed" and rng:NextNumber() < Config.Listener.Digests and lurk(time)) then
			prowl()
		end
	else
		go(time, dt)
	end

	touch(time)
	if hanging and Listener.State ~= "Lurk" then
		hanging = false
		if Listener.State ~= "Loom" then
			footfall(Config.Listener.StepRadius) -- it lets go
		end
	end
end

return Listener
