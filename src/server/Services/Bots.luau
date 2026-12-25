--!nonstrict
-- Opponents that hear what a player would hear and nothing more. They learn about the world from Noise.Made within
-- earshot, and from bumping into people. They mishear, hesitate and miss.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)
local Progression = require(Shared.Progression)

local Bots = {}

-- bold: walks towards trouble. patient: waits for it. loud: claps, sprints and throws things.
local CAST = {
	{ name = "Prefect", title = "Reporting You", style = "PlainShoes", bold = 0.75, patient = 0.35, loud = 0.4 },
	{ name = "Truant", title = "Was Never Here", style = "IndoorShoes", bold = 0.2, patient = 0.9, loud = 0.1 },
	{ name = "Dinner Lady", title = "Seconds?", style = "Coins", bold = 0.6, patient = 0.3, loud = 0.75 },
	{ name = "Caretaker", title = "Has the Keys", style = "WorkBoots", bold = 0.5, patient = 0.7, loud = 0.2 },
	{ name = "Supply Teacher", title = "Does Not Know Your Name", style = "PlainShoes", bold = 0.35, patient = 0.4, loud = 0.6 },
	{ name = "Lost Property", title = "Unclaimed Since Easter", style = "Crutch", bold = 0.25, patient = 0.85, loud = 0.2 },
	{ name = "Invigilator", title = "You May Turn Over", style = "Metronome", bold = 0.55, patient = 0.8, loud = 0.1 },
	{ name = "Librarian", title = "Shh", style = "PlainShoes", bold = 0.65, patient = 0.75, loud = 0.05 },
	{ name = "Drama Teacher", title = "Projecting to the Back", style = "Crutch", bold = 0.6, patient = 0.2, loud = 0.95 },
	{ name = "School Nurse", title = "This Will Not Hurt", style = "IndoorShoes", bold = 0.7, patient = 0.5, loud = 0.25 },
	{ name = "Piano Tuner", title = "Slightly Flat", style = "Metronome", bold = 0.3, patient = 0.65, loud = 0.5 },
	{ name = "Exchange Student", title = "Here Until July", style = "IndoorShoes", bold = 0.45, patient = 0.45, loud = 0.45 },
	{ name = "Parent Governor", title = "Visits Twice a Year", style = "PlainShoes", bold = 0.4, patient = 0.55, loud = 0.35 },
	{ name = "Fire Warden", title = "Not a Drill", style = "WorkBoots", bold = 0.8, patient = 0.15, loud = 0.7 },
	{ name = "Class Hamster", title = "Got Out in March", style = "Claws", bold = 0.15, patient = 0.6, loud = 0.3 },
	{ name = "Bus Driver", title = "Not Waiting", style = "WorkBoots", bold = 0.7, patient = 0.1, loud = 0.6 },
	{ name = "PE Teacher", title = "No Note, No Excuse", style = "Ruler", bold = 0.9, patient = 0.1, loud = 0.8 },
	{ name = "Year Seven", title = "Wants to Go Home", style = "IndoorShoes", bold = 0.1, patient = 0.5, loud = 0.55 },
}

local STILL, CROUCH, WALK, SPRINT = 0, 1, 2, 3
local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)
local Kind = Config.Noise

local NEWCOMER_LEVEL = 3 -- anybody below this gets gentler opponents
local SENSE = { [STILL] = 3.6, [CROUCH] = 5, [WALK] = 7, [SPRINT] = 7 } -- studs at which a body in the open is noticed
local STRIKE_FROM = Config.Strike.Reach - 1.2
local PANIC = 11 -- studs at which running away beats sneaking away
local SHUN = 30 -- studs around the last place the Listener was heard that nobody goes to look at
local SHUN_FOR = 20
local PATHS_PER_STEP = 2
local PATH_EVERY = 0.6

-- How much a sound is worth walking towards.
local INTEREST = {
	[Kind.Step] = 1,
	[Kind.Clap] = 1.1,
	[Kind.Flare] = 1.3,
	[Kind.Strike] = 0.9,
	[Kind.Heartbeat] = 0.8,
	[Kind.Bottle] = 0.55,
	[Kind.Elim] = 0.5,
	[Kind.Hazard] = 0.5,
}

local S
local rng = Random.new()
local brains = {} -- [actor] = brain
local running = false
local pathBudget = 0
local graceUntil = 0
local BACK_OFF = 18 -- seconds after any swing at a person in which no other bot tries
local warned = {} -- [actor] = until when they are left in peace. Nobody's first swing lands
local quietUntil = 0 -- until then bots mostly leave each other alone

local function now(): number
	return workspace:GetServerTimeNow()
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function chance(probability: number): boolean
	return rng:NextNumber() < probability
end

local function feet(actor): Vector3
	return actor.pos - ROOT
end

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function yawTo(from: Vector3, to: Vector3): number
	return math.atan2(from.X - to.X, from.Z - to.Z)
end

function Bots:Init(services)
	S = services
end

-- Gives a fresh bot a name, a face and a temper. Round calls this right after Actors:AddBot.
function Bots:Dress(actor)
	local taken = {}
	for _, other in S.Actors:All() do
		if other ~= actor then
			taken[other.name] = true
		end
	end
	local free = {}
	for _, persona in CAST do
		if not taken[persona.name] then
			table.insert(free, persona)
		end
	end
	local persona = if #free > 0 then free[rng:NextInteger(1, #free)] else CAST[1]
	actor.persona = persona
	actor.name = persona.name
	actor.title = persona.title
	actor.style = persona.style
	actor.level = rng:NextInteger(2, 14)
end

-- 0 is hopeless, 1 is unpleasant. Follows the least experienced person in the round.
function Bots.SkillFor(lowestLevel: number): number
	if lowestLevel < NEWCOMER_LEVEL then
		return 0.2
	end
	return math.clamp(lerp(0.4, 0.8, (lowestLevel - NEWCOMER_LEVEL) / 17), 0.4, 0.8)
end

function Bots:Begin()
	table.clear(brains)
	local lowest = math.huge
	for _, actor in S.Actors:Alive() do
		local profile = actor.player and S.Data:Get(actor.player)
		if profile then
			lowest = math.min(lowest, (Progression.Level(profile.xp)))
		end
	end
	if lowest == math.huge then
		lowest = 1
	end
	local base = Bots.SkillFor(lowest)
	local time = now()
	quietUntil = time + 50
	graceUntil = time + if lowest < NEWCOMER_LEVEL then 40 else 12
	table.clear(warned)
	for _, actor in S.Actors:Alive() do
		if actor.isBot then
			local persona = actor.persona or CAST[1]
			brains[actor] = {
				actor = actor,
				skill = math.clamp(base + rng:NextNumber(-0.12, 0.12), 0.1, 0.9),
				bold = persona.bold,
				patient = persona.patient,
				loud = persona.loud,
				mode = "Wander",
				stance = WALK,
				path = nil,
				index = 1,
				goal = nil, -- waiting for a path to here
				pathAt = 0,
				thinkAt = time + rng:NextNumber(0, 0.4),
				waitUntil = time + rng:NextNumber(0.3, 3),
				freezeUntil = 0,
				throwAt = time + rng:NextNumber(15, 50),
				clapAt = time + rng:NextNumber(8, 30),
				itemAt = 0,
				pending = nil, -- a sound heard but not yet reacted to
				clue = nil, -- { pos, at }: where somebody probably is
				threat = nil, -- { pos, at, distance }: where the Listener was
				loot = nil, -- { pos, at }: a pickup that hummed
				sight = nil, -- { target, at }
				wary = 0, -- until then, every body nearby is noticed
				stuck = 0,
				hauntAt = nil,
			}
		end
	end
	running = true
end

function Bots:End()
	running = false
	table.clear(brains)
end

function Bots:Brain(actor)
	return brains[actor]
end

-- Hearing ---------------------------------------------------------------------------------------------------------

local function mishear(brain, pos: Vector3, distance: number): Vector3
	local blur = 0.8 + distance * 0.16 * (1.1 - brain.skill)
	local angle = rng:NextNumber(0, 2 * math.pi)
	local reach = blur * rng:NextNumber()
	return pos + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach)
end

local function hear(brain, spec, time: number)
	local actor = brain.actor
	local kind = spec.kind
	if spec.actor == actor then
		-- The clapper sees what moved, exactly as a player's screen would show it.
		if kind == Kind.Clap and spec.echoes then
			local nearest, nearestDistance
			for _, echo in spec.echoes do
				local distance = (echo.p - actor.pos).Magnitude
				if echo.c == Palette.ListenerIndex then
					brain.threat = { pos = echo.p - ROOT, at = time, distance = distance }
				elseif not nearest or distance < nearestDistance then
					nearest, nearestDistance = echo.p, distance
				end
			end
			if nearest then
				brain.pending = { at = time + lerp(0.9, 0.4, brain.skill), pos = nearest - ROOT, heardAt = time, worth = 1.5 }
			end
		end
		return
	end
	if spec.owner == actor or spec.only then
		return
	end
	local distance = (feet(actor) - spec.pos).Magnitude
	if distance > spec.radius then
		return
	end

	if kind == Kind.Hum then
		if not actor.item and not (brain.loot and time - brain.loot.at < 4) then
			brain.loot = { pos = spec.pos, at = time }
		end
		return
	elseif kind == Kind.ListenerStep or kind == Kind.Scream or kind == Kind.Snore then
		local last = brain.threat
		brain.threat = {
			pos = spec.pos,
			at = time,
			distance = distance,
			closing = last ~= nil and time - last.at < 3 and distance < last.distance,
			asleep = kind == Kind.Snore,
		}
		if spec.surface == "Loom" and distance < 8 then
			-- It is standing over them. Everybody knows what to do. Not everybody can.
			if S.Director:Ahead() or chance(0.5 + 0.45 * brain.skill) then
				brain.freezeUntil = math.max(brain.freezeUntil, time + 5.5)
				brain.sight = nil
				brain.blindUntil = time + 5.5
			end
		end
		return
	end

	local worth = INTEREST[kind]
	if not worth or (spec.colour ~= 0 and spec.colour == actor.colour) then
		return -- nobody is fooled by their own colour
	end
	if kind == Kind.Clap and brain.stance > CROUCH and chance(0.35 + brain.skill * 0.6) then
		brain.freezeUntil = math.max(brain.freezeUntil, time + rng:NextNumber(0.7, 1.8))
	end
	worth -= distance / 120
	local pending = brain.pending
	if pending and pending.worth > worth + 0.35 then
		return
	end
	local delay = lerp(0.85, 0.3, brain.skill) + rng:NextNumber(0, 0.3)
	brain.pending = {
		at = if pending then pending.at else time + delay,
		pos = mishear(brain, spec.pos, distance),
		heardAt = time,
		worth = worth,
	}
end

function Bots:Start()
	S.Noise.Made:Connect(function(spec, time)
		if not running then
			return
		end
		for actor, brain in brains do
			if actor.state == "Alive" then
				hear(brain, spec, time)
			end
		end
	end)
	S.Actors.Removed:Connect(function(actor)
		brains[actor] = nil
	end)
end

-- Deciding --------------------------------------------------------------------------------------------------------

local function go(brain, mode: string, goal: Vector3, stance: number)
	brain.mode = mode
	brain.goal = goal
	brain.stance = stance
	brain.waitUntil = 0
end

local function halt(brain, seconds: number)
	brain.path = nil
	brain.goal = nil
	brain.waitUntil = now() + seconds
end

-- The circle is on every player's screen, so a bot may know it too.
local function circle(ahead: number): (Vector3?, number)
	local zone = S.Zone.State
	if not zone then
		return nil, math.huge
	end
	return zone.c, S.Zone:RadiusAt(now() + ahead)
end

-- Whatever happened over there, the Listener is with it.
local function shunned(brain, pos: Vector3): boolean
	local threat = brain.threat
	return threat ~= nil and now() - threat.at < SHUN_FOR and (pos - threat.pos).Magnitude < SHUN
end

local function somewhere(brain): Vector3
	local actor = brain.actor
	local centre, radius = circle(8)
	if centre then
		local angle = rng:NextNumber(0, 2 * math.pi)
		local reach = math.min(radius * 0.6, 45) * rng:NextNumber()
		local spot = centre + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach)
		return S.Map.Data.nodes[S.Map.Nav:Nearest(spot)] or centre
	end
	-- Of a few random places, the one that is a sensible walk away and not where the Listener is.
	local best, bestScore
	for _ = 1, 4 do
		local spot = S.Map.Nav:RandomPoint(rng)
		local score = -math.abs(flatDistance(spot, feet(actor)) - 45)
		if brain.threat and now() - brain.threat.at < SHUN_FOR then
			score += math.min(60, (spot - brain.threat.pos).Magnitude) * 1.5
		end
		if not best or score > bestScore then
			best, bestScore = spot, score
		end
	end
	return best
end

local function wander(brain)
	local time = now()
	local actor = brain.actor
	if brain.loot and not actor.item and time - brain.loot.at < 40 and not S.Zone.State then
		local pos = brain.loot.pos
		brain.loot = nil
		go(brain, "Wander", pos, if chance(brain.patient) then CROUCH else WALK)
		return
	end
	local stance = WALK
	-- Once the Listener has been heard, most people suddenly remember how to tiptoe.
	local awake = brain.threat ~= nil and not brain.threat.asleep
	if chance(0.15 + brain.patient * 0.4 + if awake then 0.3 else 0) then
		stance = CROUCH
	elseif not awake and chance(brain.loud * brain.bold * 0.25) then
		stance = SPRINT
	end
	go(brain, "Wander", somewhere(brain), stance)
end

local function flee(brain, from: Vector3)
	local best, bestScore
	local here = feet(brain.actor)
	for _ = 1, 5 do
		local spot = S.Map.Nav:RandomPoint(rng)
		local away = (spot - from).Magnitude
		-- Running past the thing you are running from is a popular mistake. Avoid most of it.
		local toward = if (spot - here).Magnitude > 1 and (from - here).Magnitude > 1
			then (spot - here).Unit:Dot((from - here).Unit)
			else 0
		local score = math.min(away, 90) - toward * 40
		if not best or score > bestScore then
			best, bestScore = spot, score
		end
	end
	go(brain, "Flee", best, if (from - here).Magnitude < PANIC then SPRINT else WALK)
end

-- Away from the Listener: it walks to where the noise was, so leave that place without making another.
local function slipAway(brain, time: number)
	flee(brain, brain.threat.pos)
	if brain.stance ~= SPRINT then
		brain.stance = CROUCH
	end
	brain.freezeUntil = 0
	brain.fleeUntil = time + 3
end

-- Into the nearest cupboard, if it is close, empty, and not past the thing they are hiding from.
local function takeCover(brain): boolean
	local here, best, nearest = feet(brain.actor), nil, 20
	for _, hide in S.Map.Data.hides or {} do
		local away = (hide.pos - here).Magnitude
		if away < nearest and math.abs(hide.pos.Y - here.Y) < 3 and (hide.pos - brain.threat.pos).Magnitude > away + 6 then
			local taken = false
			for _, other in S.Actors:Alive() do
				taken = taken or (other ~= brain.actor and S.Map:HideAt(feet(other)) == hide)
			end
			if not taken then
				best, nearest = hide, away
			end
		end
	end
	if not best then
		return false
	end
	go(brain, "Hide", best.pos, CROUCH)
	return true
end

local function ambush(brain)
	brain.mode = "Ambush"
	halt(brain, rng:NextNumber(3, 5) + brain.patient * rng:NextNumber(2, 7))
end

local function tryClap(brain): boolean
	local time = now()
	local threatened = brain.threat and time - brain.threat.at < 8 and not brain.threat.asleep
	if threatened or time < brain.clapAt or time < brain.actor.clapReadyAt then
		return false
	end
	brain.clapAt = time + lerp(35, 12, brain.loud) * rng:NextNumber(0.7, 1.3)
	return S.Combat:Clap(brain.actor)
end

local function tryThrow(brain): boolean
	local time = now()
	local actor = brain.actor
	if actor.bottles <= 0 or time < brain.throwAt or time < actor.throwReadyAt then
		return false
	end
	brain.throwAt = time + rng:NextNumber(18, 45)
	local angle = rng:NextNumber(0, 2 * math.pi)
	local aim = Vector3.new(math.cos(angle), 0, math.sin(angle))
	-- With the Listener about, give it somebody better to visit.
	if brain.clue and time - brain.clue.at < 6 then
		local offset = brain.clue.pos - feet(actor)
		if offset.Magnitude > 8 then
			aim = Vector3.new(offset.X, 0, offset.Z).Unit
		end
	end
	return S.Combat:Throw(actor, aim)
end

local function tryItem(brain)
	local actor = brain.actor
	local time = now()
	if not actor.item then
		brain.itemAt = 0
		return
	elseif brain.itemAt == 0 then
		brain.itemAt = time + rng:NextNumber(4, 10) -- nobody presses it the moment they find it
		return
	elseif time < brain.itemAt then
		return
	end
	local overdue = time - brain.itemAt > 25
	local item = actor.item
	local use = overdue
	if item == "Boots" then
		use = use or brain.mode == "Stalk" or brain.mode == "Flee"
	elseif item == "Decoy" then
		use = use or brain.mode == "Ambush" or brain.mode == "Flee"
	elseif item == "Flare" then
		use = #S.Actors:Alive() <= 3 or (overdue and chance(0.02))
	elseif item == "Mimic" then
		use = use or brain.stance > CROUCH
	end
	if use then
		brain.itemAt = 0
		S.Items:Use(actor)
	end
end

local function follow(brain, clue)
	local time = now()
	brain.clue = clue
	local distance = (clue.pos - feet(brain.actor)).Magnitude
	if shunned(brain, clue.pos) and chance(0.9 - brain.bold * 0.25) then
		return
	end
	if brain.mode == "Flee" and time < (brain.fleeUntil or 0) then
		return
	end
	if S.Zone.State then
		local centre, radius = circle(6)
		if centre and flatDistance(clue.pos, centre) > radius then
			return
		end
	end
	if brain.mode == "Ambush" and distance < 22 then
		brain.waitUntil = math.max(brain.waitUntil, time + 2.5) -- let them come
		return
	end
	local nerve = brain.bold * 0.75 + clue.worth * 0.3
	if distance < 34 and chance(nerve) then
		local stance = if distance < 16 or brain.patient > 0.6 then CROUCH else WALK
		if distance > 12 and chance(brain.bold * brain.loud * 0.5) then
			stance = SPRINT
		end
		go(brain, "Stalk", clue.pos, stance)
	elseif chance(nerve) then
		go(brain, "Investigate", clue.pos, WALK)
	elseif distance < 24 then
		if chance(brain.patient) then
			ambush(brain)
		else
			flee(brain, clue.pos)
			brain.fleeUntil = time + 3
		end
	end
end

-- Notices whoever is standing right there. This is the only place a bot looks at another body.
local function look(brain, time: number)
	local actor = brain.actor
	if time < (brain.blindUntil or 0) then
		return
	end
	local target, targetDistance
	for _, other in S.Actors:Alive() do
		if other ~= actor and math.abs(other.pos.Y - actor.pos.Y) < 4 then
			local distance = (other.pos - actor.pos).Magnitude
			local range = if time < brain.wary then SENSE[SPRINT] else SENSE[other.stance] or SENSE[WALK]
			if distance <= range and (not target or distance < targetDistance) and S.Map:Sees(actor.pos, other.pos) then
				target, targetDistance = other, distance
			end
		end
	end
	if not target then
		brain.sight = nil
		return
	end
	if not brain.sight or brain.sight.target ~= target then
		local reaction = lerp(0.95, 0.32, brain.skill) + rng:NextNumber(0, 0.25)
		if target.stance == STILL then
			reaction += 0.6
		end
		brain.sight = { target = target, at = time + reaction }
	end
end

local function swing(brain, time: number)
	local actor = brain.actor
	local target = brain.sight.target
	local distance = (target.pos - actor.pos).Magnitude
	if distance > STRIKE_FROM or time < brain.sight.at or time < actor.strikeReadyAt or time < graceUntil then
		return
	end
	if brain.sight.fights == nil then
		-- Two frightened people meeting in the dark usually both leave. Bots do so more often with each other,
		-- because a school emptied before the person playing has met anybody is no fun.
		local nerveless = (1 - brain.bold) * 0.35
		if target.isBot then
			nerveless = if S.Director:Ahead() then 1 elseif time < quietUntil then 0.9 else 0.6
		end
		brain.sight.fights = not chance(nerveless)
	end
	if not brain.sight.fights then
		brain.sight = nil
		brain.blindUntil = time + 3
		flee(brain, feet(target))
		brain.stance = if chance(brain.loud) then SPRINT else CROUCH
		brain.fleeUntil = time + 3
		return
	end
	if not target.isBot and time < (warned[target] or 0) then
		brain.sight = nil
		brain.blindUntil = time + 2.5
		flee(brain, feet(target))
		return
	end
	local yaw = yawTo(actor.pos, target.pos) + rng:NextNumber(-0.25, 0.25)
	local clumsy = lerp(0.5, 0.12, brain.skill)
	if target.isBot then
		clumsy += 0.3 -- or they would finish each other off before anybody met them
	end
	if not target.isBot then
		if not warned[target] then
			clumsy = 1
		end
		warned[target] = time + BACK_OFF -- the first one goes past your ear. You will not need telling twice
	end
	if chance(clumsy) then
		-- A proper miss, wide enough for the other person to hear exactly how close it was.
		yaw += (if chance(0.5) then 1 else -1) * math.rad(Config.Strike.HalfAngle + rng:NextNumber(25, 60))
	end
	S.Combat:Strike(actor, yaw)
	brain.wary = time + 3
	if brain.sight then
		brain.sight.at = time + lerp(0.9, 0.35, brain.skill)
	end
	if target.state ~= "Alive" then
		brain.sight = nil
		brain.clue = nil
		-- That was loud. Do not be here.
		flee(brain, feet(actor))
		brain.fleeUntil = time + 4
	end
end

local function arrive(brain, time: number)
	local mode = brain.mode
	brain.path = nil
	if mode == "Stalk" or mode == "Investigate" then
		brain.clue = nil
		if chance(brain.loud * 0.6) and tryClap(brain) then
			halt(brain, 1.2)
		elseif chance(brain.patient * 0.6) then
			ambush(brain)
			return
		else
			halt(brain, rng:NextNumber(0.8, 2.4))
		end
		brain.mode = "Wander"
	elseif mode == "Hide" then
		halt(brain, rng:NextNumber(7, 14))
	elseif mode == "Flee" then
		if chance(0.3 + brain.patient * 0.5) then
			ambush(brain)
		else
			brain.mode = "Wander"
			halt(brain, rng:NextNumber(0.5, 2))
		end
	else
		if chance(0.15 + brain.loud * 0.6) then
			tryClap(brain)
		end
		if chance(brain.patient * 0.4) then
			ambush(brain)
		else
			halt(brain, rng:NextNumber(0.4, 1) + brain.patient * rng:NextNumber(0, 3))
		end
	end
end

local function heedListener(brain, time: number): boolean
	local threat = brain.threat
	if not threat or threat.asleep or time - threat.at > 2 then
		return false
	end
	local distance = (threat.pos - feet(brain.actor)).Magnitude
	if S.Map:HideAt(feet(brain.actor)) and not brain.path then
		brain.freezeUntil = math.max(brain.freezeUntil, time + 2.5)
		return true
	elseif brain.mode == "Hide" then
		return false
	end
	if brain.mode == "Flee" then
		if brain.stance > CROUCH and distance > PANIC then
			brain.stance = CROUCH
		end
		return false
	end
	-- Decided once per visit: some people stand still and hope while it walks straight at them.
	if time >= (brain.nerveUntil or 0) then
		brain.nerveUntil = time + 8
		brain.hopes = chance(0.55 * (1 - brain.skill))
	end
	if distance < PANIC and chance(0.35 + 0.6 * brain.skill) then
		-- It takes whoever moves. Most people find that out from somebody else.
		brain.freezeUntil = math.max(brain.freezeUntil, time + rng:NextNumber(2.4, 3.8))
		return true
	elseif distance < PANIC or (distance < 34 and threat.closing and not brain.hopes) then
		if not (chance(0.3 + 0.4 * brain.skill) and takeCover(brain)) then
			slipAway(brain, time)
		end
		return true
	elseif distance < 28 then
		brain.freezeUntil = math.max(brain.freezeUntil, time + rng:NextNumber(1.4, 2.6)) -- its silence counts for as much as its steps
		return true
	end
	return false
end

local function heedCircle(brain): boolean
	local centre = circle(0)
	if not centre then
		return false
	end
	local _, soon = circle(5)
	local out = flatDistance(feet(brain.actor), centre)
	if out < soon * 0.85 then
		return false
	end
	if brain.mode ~= "Zone" then
		local _, current = circle(0)
		go(brain, "Zone", somewhere(brain), if out > current - 4 then SPRINT else WALK)
	end
	return true
end

local function think(brain, time: number)
	look(brain, time)
	if brain.sight then
		swing(brain, time)
		return
	end
	if heedCircle(brain) then
		brain.pending = nil
		return
	elseif brain.mode == "Zone" and not brain.path and not brain.goal then
		brain.mode = "Wander"
	end
	if heedListener(brain, time) then
		return
	end
	local pending = brain.pending
	if pending and time >= pending.at then
		brain.pending = nil
		follow(brain, { pos = pending.pos, at = pending.heardAt, worth = pending.worth })
	end
	tryItem(brain)
	if brain.path or brain.goal then
		return
	end
	if time >= brain.waitUntil then
		if chance(0.3) then
			tryThrow(brain)
		end
		wander(brain)
	end
end

-- Moving ----------------------------------------------------------------------------------------------------------

local function walk(brain, time: number, dt: number)
	local actor = brain.actor
	if brain.sight then
		local target = brain.sight.target
		if target.state == "Alive" and (target.pos - actor.pos).Magnitude > STRIKE_FROM - 1 then
			S.Movement:MoveBot(actor, feet(target), WALK, dt)
		end
		return
	end
	if time < brain.freezeUntil then
		return
	end
	if brain.goal and time >= brain.pathAt and pathBudget > 0 then
		pathBudget -= 1
		brain.pathAt = time + PATH_EVERY
		local path = S.Map.Nav:Path(feet(actor), brain.goal)
		brain.goal = nil
		brain.path = if path and #path > 0 then path else nil
		brain.index = 1
		brain.stuck = 0
	end
	local path = brain.path
	if not path then
		return
	end
	local reached, blocked = S.Movement:MoveBot(actor, path[brain.index], brain.stance, dt)
	if reached then
		brain.index += 1
		brain.stuck = 0
	elseif blocked then
		brain.stuck += dt
		if brain.stuck > 0.4 then
			brain.path = nil
			brain.stuck = 0
			if brain.index >= #path then
				arrive(brain, time) -- the last leg may end inside a wall: a misheard sound often does
			else
				brain.mode = "Wander"
				brain.goal = S.Map.Data.nodes[S.Map.Nav:Nearest(feet(actor))]
			end
			return
		end
	end
	if brain.path and brain.index > #path then
		arrive(brain, time)
	end
end

-- The dead ones still have two false noises to spend, like everybody else.
local function haunt(brain, time: number)
	if not brain.hauntAt then
		brain.hauntAt = time + rng:NextNumber(8, 40)
	elseif time >= brain.hauntAt then
		brain.hauntAt = time + rng:NextNumber(12, 45)
		if brain.actor.fakes > 0 then
			S.Ghosts:Fake(brain.actor, S.Map.Nav:RandomPoint(rng))
		end
	end
end

function Bots:Step(dt: number)
	if not running or not S.Round.Live then
		return
	end
	pathBudget = PATHS_PER_STEP
	local time = now()
	for actor, brain in brains do
		if actor.state == "Ghost" then
			haunt(brain, time)
		elseif actor.state == "Alive" then
			if time >= brain.thinkAt then
				brain.thinkAt = time + rng:NextNumber(0.13, 0.22)
				think(brain, time)
			end
			if actor.state == "Alive" then
				walk(brain, time, dt)
			end
		end
	end
end

return Bots
