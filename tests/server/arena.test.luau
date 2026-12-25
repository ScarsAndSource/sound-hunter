--!nonstrict
-- The real arena services on the real map, with stand-ins for Round and Data and a recorder instead of remotes.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Services = game:GetService("ServerScriptService"):WaitForChild("Server"):WaitForChild("Services")
local Codec = require(Shared.Codec)
local Config = require(Shared.Config)
local Modifiers = require(Shared.Modifiers)
local Net = require(Shared.Net)
local Signal = require(Shared.Signal)

local NAMES = { "Map", "Actors", "Noise", "Movement", "Combat", "Items", "Hazards", "Listener", "Director", "Zone", "Snapshot", "Gateway" }
local K = Config.Noise
local STILL, CROUCH, WALK, SPRINT = 0, 1, 2, 3
local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)

local S
local sent = {} -- { player, name, args }
local calls = {} -- what Gateway passed on to services that are not under test
local made = {} -- every spec that went through Noise.Made

local function recorder(name, methods)
	local service = {}
	for _, method in methods do
		service[method] = function(_, ...)
			table.insert(calls, { name = name .. "." .. method, args = { ... } })
		end
	end
	return service
end

local function boot()
	if S then
		return
	end
	S = {
		Rules = { Current = Modifiers.Resolve(nil) },
		Round = recorder("Round", { "Ready", "Rematch", "EnterTutorial", "LeaveTutorial" }),
		Data = recorder("Data", { "SetSettings" }),
		Shop = recorder("Shop", { "Buy", "Equip", "BuyPass", "BuyCoins" }),
		Ghosts = recorder("Ghosts", { "Fake", "Predict" }),
		Rewards = recorder("Rewards", { "FinishTutorial" }),
		Boards = {
			Query = function()
				error("the store is down")
			end,
		},
	}
	S.Data.Loaded = Signal.new()
	S.Data.Get = function()
		return nil
	end
	for _, name in NAMES do
		S[name] = require(Services[name])
	end
	for _, name in NAMES do
		if S[name].Init then
			S[name]:Init(S)
		end
	end
	for _, name in NAMES do
		if S[name].Start and name ~= "Gateway" then
			S[name]:Start()
		end
	end
	S.Actors.FromPlayer = function(_, player)
		for _, actor in S.Actors:All() do
			if actor.player == player then
				return actor
			end
		end
		return nil
	end
	S.Noise.Made:Connect(function(spec)
		table.insert(made, spec)
	end)
end

local function now()
	return workspace:GetServerTimeNow()
end

-- Runs the arena for a while. `each` is called before every step.
local function run(seconds, each)
	local stop = now() + seconds
	while now() < stop - 1e-6 do
		local before = now()
		task.wait(1 / 20)
		local dt = now() - before
		if each then
			each(dt)
		end
		for _, name in NAMES do
			if S[name].Step then
				S[name]:Step(dt)
			end
		end
	end
end

local function flush()
	S.Noise:Step()
end

local function kicked(player)
	return player.kicked
end

local nextUser = 100
local function person(floorPos, state)
	local actor = S.Actors:AddBot()
	nextUser += 1
	local player = { UserId = nextUser, DisplayName = "P" .. nextUser }
	function player:Kick()
		self.kicked = true
	end
	actor.player = player
	actor.isBot = false
	S.Actors:ResetForRound(actor)
	S.Actors:Place(actor, CFrame.new(floorPos), state or "Alive")
	return actor
end

local function received(actor, name)
	local list = {}
	for _, message in sent do
		if message.player == actor.player and message.name == name then
			table.insert(list, message.args[1])
		end
	end
	return list
end

local function heard(actor, kind)
	local list = {}
	for _, events in received(actor, "Noise") do
		for _, event in events do
			if not kind or event.k == kind then
				table.insert(list, event)
			end
		end
	end
	return list
end

local function countMade(kind)
	local count = 0
	for _, spec in made do
		if spec.kind == kind then
			count += 1
		end
	end
	return count
end

-- A long, flat, clear stretch of floor: start and direction.
local straight
local function corridor()
	if straight then
		return straight.from, straight.heading, straight.length
	end
	local best
	for _, pair in S.Map.Data.links do
		local a, b = S.Map.Data.nodes[pair[1]], S.Map.Data.nodes[pair[2]]
		local length = (b - a).Magnitude
		if math.abs(a.Y - b.Y) < 0.1 and (not best or length > best.length) then
			best = { from = a, heading = (b - a).Unit, length = length }
		end
	end
	straight = best
	return best.from, best.heading, best.length
end

local function yawOf(v)
	return math.atan2(-v.X, -v.Z)
end

local realSend, realBroadcast = Net.Send, Net.Broadcast

local function case(fn)
	return function()
		boot()
		Net.Send = function(player, name, ...)
			table.insert(sent, { player = player, name = name, args = { ... } })
		end
		Net.Broadcast = function(name, ...)
			table.insert(sent, { player = "all", name = name, args = { ... } })
		end
		for _, actor in S.Actors:All() do
			S.Actors:Remove(actor)
		end
		for _, name in { "Items", "Hazards", "Listener", "Director", "Zone" } do
			S[name]:End()
		end
		S.Rules.Current = Modifiers.Resolve(nil)
		S.Round.Phase, S.Round.Live, S.Round.EndsAt = "Hunt", true, now() + 100
		flush()
		table.clear(sent)
		table.clear(calls)
		table.clear(made)
		local ok, message = pcall(fn)
		Net.Send, Net.Broadcast = realSend, realBroadcast
		if not ok then
			error(message, 0)
		end
	end
end

-- Walks a client along `heading` for a while, claiming a stance, and reports how many moves were believed.
local function stroll(actor, heading, speed, claimed, seconds)
	local believed, total = 0, 0
	local pos = actor.pos
	local stop = now() + seconds
	while now() < stop - 1e-6 do
		local before = now()
		task.wait(1 / 20)
		pos += heading * speed * (now() - before)
		total += 1
		if S.Movement:Submit(actor, pos, yawOf(heading), claimed) then
			believed += 1
		end
	end
	return believed, total
end

local tests = {}

-- Movement --------------------------------------------------------------------------------------------------------

tests["an honest sprint is believed and heard as a sprint"] = case(function()
	local from, heading, length = corridor()
	local actor = person(from)
	local seconds = math.min(1, (length - 1) / 19)
	local believed, total = stroll(actor, heading, 19, SPRINT, seconds)
	expectEq(believed, total)
	flush()
	local steps = heard(actor, K.Step)
	expect(#steps >= 1, "a sprinter must make footsteps")
	expectEq(steps[#steps].s, SPRINT)
	expectEq(steps[#steps].w, true)
	expectNear(steps[#steps].p.Y, from.Y, 0.2)
end)

tests["sprinting while claiming to crouch sounds like more than a crouch"] = case(function()
	local from, heading, length = corridor()
	local actor = person(from)
	stroll(actor, heading, 18, CROUCH, math.min(1, (length - 1) / 18))
	flush()
	local steps = heard(actor, K.Step)
	expectEq(steps[#steps].s, SPRINT)
	expect(actor.stats.sprinted, "the challenge must notice too")
end)

tests["an honest crouch stays a crouch"] = case(function()
	local from, heading = corridor()
	local actor = person(from)
	stroll(actor, heading, 6, CROUCH, 1.5)
	flush()
	for _, step in heard(actor, K.Step) do
		expectEq(step.s, CROUCH)
	end
	expect(not actor.stats.sprinted)
end)

tests["teleports are refused and corrected, at a limited rate"] = case(function()
	local from, heading = corridor()
	local actor = person(from)
	for _ = 1, 10 do
		expectEq(S.Movement:Submit(actor, actor.pos + heading * 60, 0, WALK), false)
	end
	expectNear((actor.pos - ROOT - from).Magnitude, 0, 0.1)
	expectEq(#received(actor, "Correct"), 1)
end)

tests["speed hacks run out of budget"] = case(function()
	local from, heading, length = corridor()
	local actor = person(from)
	local believed, total = stroll(actor, heading, 60, SPRINT, math.min(1, length / 60))
	expect(believed < total, "some moves must be refused")
	local travelled = (actor.pos - ROOT - from).Magnitude
	expect(travelled <= Config.Move.Burst + 19 * 1.25 * 1.1 + 1, "went " .. travelled)
end)

tests["nonsense positions change nothing"] = case(function()
	local actor = person((corridor()))
	local before = actor.pos
	local nan = 0 / 0
	S.Movement:Submit(actor, Vector3.new(nan, 0, 0), 0, WALK)
	S.Movement:Submit(actor, Vector3.new(math.huge, 0, 0), 0, WALK)
	S.Movement:Submit(actor, before, nan, WALK)
	S.Movement:Submit(actor, before, 0, 9)
	S.Movement:Submit(actor, "here", 0, WALK)
	expectEq(actor.pos, before)
end)

tests["nobody flies"] = case(function()
	local actor = person((corridor()))
	local start = actor.pos
	for step = 1, 30 do
		task.wait(1 / 20)
		S.Movement:Submit(actor, start + Vector3.new(0, step * 0.4, 0), 0, WALK)
	end
	expect(actor.pos.Y - start.Y < 1.3, "rose " .. (actor.pos.Y - start.Y))
end)

tests["walls stop people who do not believe in them"] = case(function()
	local tried = 0
	for _, box in S.Map.Data.boxes do
		if box.kind == "wall" and box.size.Y > 8 and math.min(box.size.X, box.size.Z) < 1.5 and math.max(box.size.X, box.size.Z) > 14 then
			local thin = if box.size.X < box.size.Z then box.cf.RightVector else box.cf.LookVector
			local middle = Vector3.new(box.cf.X, box.cf.Y - box.size.Y / 2, box.cf.Z)
			local a, b = middle - thin * 2, middle + thin * 2
			local fa, fb = S.Map:FloorAt(a), S.Map:FloorAt(b)
			if fa and fb and math.abs(fa - middle.Y) < 0.5 and math.abs(fb - middle.Y) < 0.5 and S.Map:InBounds(a) and S.Map:InBounds(b) then
				local actor = person(Vector3.new(a.X, fa, a.Z))
				local accepted = S.Movement:Submit(actor, Vector3.new(b.X, fb, b.Z) + ROOT, 0, WALK)
				expectEq(accepted, false)
				S.Actors:Remove(actor)
				tried += 1
			end
		end
	end
	expect(tried > 0, "no wall was tested")
end)

tests["a client that goes quiet is standing still"] = case(function()
	local from, heading = corridor()
	local actor = person(from)
	stroll(actor, heading, 11, WALK, 0.4)
	expectEq(actor.stance, WALK)
	run(0.4)
	expectEq(actor.stance, STILL)
end)

tests["soft boots make no footsteps"] = case(function()
	local from, heading = corridor()
	local actor = person(from)
	actor.item = "Boots"
	expect(S.Items:Use(actor))
	stroll(actor, heading, 11, WALK, 1)
	expectEq(countMade(K.Step), 0)
end)

tests["every spawn, link and stair can be walked by a bot"] = case(function()
	local bot = S.Actors:AddBot()
	S.Actors:ResetForRound(bot)
	local stuck = {}
	for _, pair in S.Map.Data.links do
		local a, b = S.Map.Data.nodes[pair[1]], S.Map.Data.nodes[pair[2]]
		for _, leg in { { a, b }, { b, a } } do
			S.Actors:Place(bot, CFrame.new(leg[1]), "Alive")
			local reached = false
			for _ = 1, 400 do
				local blocked
				reached, blocked = S.Movement:MoveBot(bot, leg[2], WALK, 1 / 20)
				if reached or blocked then
					break
				end
			end
			if not reached or math.abs(bot.pos.Y - 3 - leg[2].Y) > 0.6 then
				table.insert(stuck, ("%s to %s at %s"):format(tostring(leg[1]), tostring(leg[2]), tostring(bot.pos)))
			end
		end
	end
	expect(#stuck == 0, table.concat(stuck, "\n"))
end)

tests["a client can walk every link too"] = case(function()
	local actor = person((corridor()))
	local refused = {}
	for _, pair in S.Map.Data.links do
		local a, b = S.Map.Data.nodes[pair[1]], S.Map.Data.nodes[pair[2]]
		S.Actors:Place(actor, CFrame.new(a), "Alive")
		local count = math.ceil((b - a).Magnitude / 0.8)
		for index = 1, count do
			actor.motion.budget = Config.Move.Burst
			local at = a:Lerp(b, index / count)
			local floor = S.Map:FloorAt(at + Vector3.new(0, 0.3, 0))
			local ok = S.Movement:Submit(actor, Vector3.new(at.X, floor or at.Y, at.Z) + ROOT, 0, WALK)
			if not ok then
				table.insert(refused, ("%s to %s at %s"):format(tostring(a), tostring(b), tostring(at)))
				break
			end
		end
	end
	expect(#refused == 0, table.concat(refused, "\n"))
end)

-- Noise -----------------------------------------------------------------------------------------------------------

tests["only those within the radius hear a noise, and ghosts hear everything"] = case(function()
	local from, heading, length = corridor()
	local maker = person(from)
	local near = person(from + heading * math.min(6, length))
	local far = person(S.Map.Data.den)
	local ghost = person(S.Map.Data.den, "Ghost")
	local lobby = person(from, "Lobby")
	S.Noise:Emit({ kind = K.Step, pos = from, radius = 7, colour = maker.colour, actor = maker, yaw = 0, stance = CROUCH, surface = "Tile" })
	flush()
	expectEq(#heard(maker), 1)
	expectEq(#heard(near), 1)
	expectEq(#heard(far), 0)
	expectEq(#heard(ghost), 1)
	expectEq(#heard(lobby), 0)
	expectEq(heard(maker)[1].w, true)
	expectEq(heard(near)[1].w, nil)
	expectEq(heard(ghost)[1].w, nil)
end)

tests["mimic wears another colour once, shoes included"] = case(function()
	local from = corridor()
	local maker, other = person(from), person(from)
	maker.style, other.style = "WorkBoots", "Claws"
	maker.item = "Mimic"
	expect(S.Items:Use(maker))
	local spec = { kind = K.Step, pos = from, radius = 24, colour = maker.colour, actor = maker, yaw = 0, stance = WALK, surface = "Tile" }
	S.Noise:Emit(spec)
	S.Noise:Emit(spec)
	flush()
	local events = heard(other)
	expectEq(events[1].c, other.colour)
	expectEq(events[1].st, "Claws")
	expectEq(events[1].w, nil)
	expectEq(events[2].c, maker.colour)
	expectEq(events[2].st, "WorkBoots")
end)

tests["a bottle does not use up a mimic and stays anonymous"] = case(function()
	local from = corridor()
	local maker, other = person(from), person(from)
	maker.mimic = true
	S.Noise:Emit({ kind = K.Bottle, pos = from, radius = 55, colour = 0, actor = maker })
	flush()
	expect(maker.mimic)
	local event = heard(other)[1]
	expectEq(event.c, 0)
	for _, field in { "w", "y", "s", "st", "e", "f" } do
		expectEq(event[field], nil)
	end
	expectEq(heard(maker)[1].w, true)
end)

tests["events carry only the fields in the contract"] = case(function()
	local from = corridor()
	local maker, other = person(from), person(from)
	S.Noise:Emit({ kind = K.Step, pos = from, radius = 24, colour = maker.colour, owner = maker, yaw = 0, stance = WALK, surface = "Tile", fake = true, echoes = { 1 } })
	flush()
	local allowed = { k = true, p = true, r = true, c = true, y = true, s = true, f = true, st = true, t = true }
	for key in heard(other)[1] do
		expect(allowed[key], "leaked " .. key)
	end
end)

tests["a decoy is built from the same fields as a real step"] = case(function()
	local from, heading = corridor()
	local maker, other, ghost = person(from), person(S.Map.Data.den), person(from, "Ghost")
	stroll(maker, heading, 11, WALK, 0.6)
	flush()
	local real = heard(ghost, K.Step)[1]
	table.clear(sent)
	maker.item = "Decoy"
	S.Items:Begin()
	S.Items.Pickups = {}
	S.Items:Use(maker)
	run(7)
	local fakes = heard(ghost, K.Step)
	expectEq(#fakes, Config.Item.DecoySteps)
	for _, fake in fakes do
		for key in real do
			expect(fake[key] ~= nil, "a decoy lacks " .. key)
		end
		for key in fake do
			expect(real[key] ~= nil, "a decoy has extra " .. key)
		end
		expectEq(fake.c, other.colour)
		expectEq(fake.r, S.Movement:StepRadius(WALK, fake.f))
	end
	for index = 2, #fakes do
		expect((fakes[index].p - fakes[index - 1].p).Magnitude < 6, "a decoy must not jump")
	end
end)

-- Combat ----------------------------------------------------------------------------------------------------------

tests["strikes reach forward, not sideways, behind or far"] = case(function()
	local attacker = { pos = Vector3.new(0, 3, 0) }
	local function hits(x, z, y)
		return S.Combat:InCone(attacker, 0, Vector3.new(x, y or 3, z))
	end
	expect(hits(0, -5))
	expect(hits(4, -4))
	expect(not hits(5, 0))
	expect(not hits(0, 5))
	expect(not hits(0, -8))
	expect(not hits(0, -5, 18))
	expect(hits(0, 1), "too close to miss")
end)

tests["a strike takes the closest and tells nobody where"] = case(function()
	local from, heading = corridor()
	local attacker = person(from)
	local first, second = person(from + heading * 3), person(from + heading * 5)
	expect(S.Combat:Strike(attacker, yawOf(heading)))
	expectEq(first.state, "Ghost")
	expectEq(second.state, "Alive")
	expectEq(attacker.elims, 1)
	expect(not S.Combat:Strike(attacker, yawOf(heading)), "cooldown")
	for _, message in sent do
		if message.name == "Elim" then
			for key, value in message.args[1] do
				expect(typeof(value) ~= "Vector3", key .. " is a position")
			end
		end
	end
end)

tests["freeze and a clap cannot see you"] = case(function()
	local from, heading = corridor()
	local clapper = person(from)
	local still, moving = person(from + heading * 5), person(from + heading * 7)
	moving.stance = CROUCH
	expect(S.Combat:Clap(clapper))
	flush()
	local mine = heard(clapper, K.Clap)[1]
	expectEq(#mine.e, 1)
	expectEq(mine.e[1].c, moving.colour)
	expectEq(heard(still, K.Clap)[1].e, nil)
	expect(not S.Combat:Clap(clapper), "cooldown")
end)

tests["a bottle breaks on the floor some way off"] = case(function()
	local from, heading = corridor()
	local thrower = person(from)
	person(from)
	expect(S.Combat:Throw(thrower, heading))
	expectEq(thrower.bottles, Config.Bottle.Start - 1)
	run(3)
	expectEq(countMade(K.Bottle), 1)
	for _, spec in made do
		if spec.kind == K.Bottle then
			expect((spec.pos - from).Magnitude > 4, "it landed at your feet")
			expectNear(spec.pos.Y, S.Map:FloorAt(spec.pos + Vector3.new(0, 0.5, 0)), 0.3)
		end
	end
end)

tests["the last one standing cannot be eliminated"] = case(function()
	local a, b = person((corridor())), person(S.Map.Data.den)
	expect(S.Combat:Eliminate(a, nil, "Circle"))
	expect(not S.Combat:Eliminate(b, nil, "Circle"))
	expectEq(b.state, "Alive")
end)

tests["nothing happens outside a live round"] = case(function()
	local a, b = person((corridor())), person((corridor()))
	S.Round.Live = false
	expect(not S.Combat:Strike(a, 0))
	expect(not S.Combat:Clap(a))
	expect(not S.Combat:Throw(a, Vector3.new(1, 0, 0)))
	expect(not S.Combat:Eliminate(b, a, "Strike"))
	expectEq(#made, 0)
end)

-- Items and hazards -------------------------------------------------------------------------------------------------

tests["pickups are collected by walking over them, privately"] = case(function()
	local a = person((corridor()))
	S.Items:Begin()
	expectEq(#S.Items.Pickups, Config.Item.ActivePickups + Config.Item.ActiveBottles)
	local pickup
	for _, entry in S.Items.Pickups do
		if entry.kind == "Item" then
			pickup = entry
		end
	end
	local witness = person(pickup.pos)
	witness.item, witness.bottles = "Flare", Config.Bottle.Max
	S.Actors:Place(a, CFrame.new(pickup.pos), "Alive")
	S.Items:Step()
	flush()
	expectEq(a.item, pickup.item)
	expectEq(#heard(a, K.Hum), 1)
	expectEq(#heard(witness, K.Hum), 0)
	expectEq(countMade(K.Hum), 0)
end)

tests["hazards ignore people who stand still"] = case(function()
	local hazard
	for _, entry in S.Map.Data.hazards do
		if entry.trigger > 0 then
			hazard = entry
			break
		end
	end
	local actor = person(hazard.pos)
	S.Hazards:Begin()
	S.Hazards:Step()
	expectEq(countMade(K.Hazard), 0)
	actor.stance = WALK
	S.Hazards:Step()
	S.Hazards:Step()
	expectEq(countMade(K.Hazard), 1)
	flush()
	expectEq(heard(actor, K.Hazard)[1].c, 14)
	expectEq(heard(actor, K.Hazard)[1].w, nil)
end)

-- Listener --------------------------------------------------------------------------------------------------------

tests["the Listener prefers loud, new and near"] = case(function()
	S.Listener:Begin()
	local time = now()
	local at = S.Listener.Pos - ROOT
	local function score(radius, age, distance)
		return S.Listener:Score({ radius = radius, time = time - age, pos = at + Vector3.new(distance, 0, 0) }, time)
	end
	expectNear(score(40, 1, 20), 17, 0.01)
	expect(score(55, 0, 40) > score(24, 0, 40))
	expect(score(24, 0, 40) > score(24, 3, 40))
	expect(score(24, 0, 10) > score(24, 0, 60))
	expect(S.Listener:Earshot(7) <= 7, "crouching away has to work")
	expect(S.Listener:Earshot(48) > 100, "sprinting has to be risky")
end)

tests["the Listener sleeps, screams, comes for a noise and credits the thrower"] = case(function()
	local data = S.Map.Data
	local lurer = person(data.spawns[1].Position)
	local far, distance = nil, 0
	for _, node in data.nodes do
		local away = (node - data.den).Magnitude
		if away > distance and away < 70 and math.abs(node.Y - data.den.Y) < 1 and (node - lurer.pos).Magnitude > 25 then
			far, distance = node, away
		end
	end
	local victim = person(far)
	person(data.spawns[2].Position)
	S.Listener:Begin()
	expectEq(S.Listener.State, "Asleep")
	run(3)
	expect(countMade(K.Snore) >= 1)
	expectEq(S.Listener.Pos, data.den + ROOT)
	S.Rules.Current = Modifiers.Resolve(nil)
	S.Rules.Current.listenerSleep = 0
	S.Listener:Begin()
	run(0.1)
	expectEq(countMade(K.Scream), 1)
	run(25, function()
		if S.Listener.State == "Loom" then
			S.Noise:Emit({ kind = K.Step, pos = victim.pos - ROOT, radius = 24, colour = 0, actor = victim }) -- standing still would save them
		elseif victim.state == "Alive" then
			S.Noise:Emit({ kind = K.Bottle, pos = far, radius = 55, colour = 0, actor = lurer })
		end
	end)
	expectEq(victim.state, "Ghost")
	expectEq(lurer.stats.luredElims, 1)
	expect(countMade(K.ListenerStep) > 5)
end)

tests["left alone, the Listener keeps prowling and stays on the floor"] = case(function()
	local data = S.Map.Data
	person(data.spawns[1].Position, "Ghost")
	S.Rules.Current.listenerSleep = 0
	S.Listener:Begin()
	local rooms, last, longest, idle = {}, S.Listener.Pos, 0, 0
	run(90, function(dt)
		local pos = S.Listener.Pos
		local moved = (pos - last).Magnitude
		expect(moved < 1.5, "it jumped " .. moved)
		idle = if moved < 0.01 then idle + dt else 0
		longest = math.max(longest, idle)
		last = pos
		local floor = S.Map:FloorAt(pos - ROOT + Vector3.new(0, 0.2, 0))
		expectNear(pos.Y - 3, floor or math.huge, 0.5)
		rooms[math.floor(pos.X / 20) .. "," .. math.floor(pos.Z / 20)] = true
	end)
	local count = 0
	for _ in rooms do
		count += 1
	end
	expect(count >= 5, "it only saw " .. count .. " places")
	expect(longest < 4, "it stood still for " .. longest)
end)

-- Awake, in the middle of a long clear floor, with nothing on its mind.
local function awake()
	local from, heading = corridor()
	S.Rules.Current.listenerSleep = 0
	S.Listener:Begin()
	run(0.1)
	S.Listener.Pos = from + ROOT
	S.Listener.State = "Prowl"
	return from, heading
end

local function tells(name)
	local count = 0
	for _, spec in made do
		if spec.kind == K.ListenerStep and spec.surface == name then
			count += 1
		end
	end
	return count
end

tests["it stops before it comes, and goes to the noise, not to whoever stands beside it"] = case(function()
	local from, heading, length = corridor()
	local spot = from + heading * math.min(length * 0.7, 26)
	-- Off its line. Whoever stops in the middle of a corridor gets walked into.
	local across = Vector3.new(heading.Z, 0, -heading.X) * 3.6
	local aside = spot + if S.Map:Cast(spot + ROOT, across * 1.4) then -across else across
	local still = person(aside)
	person(S.Map.Data.spawns[1].Position)
	awake()
	table.clear(made)
	S.Noise:Emit({ kind = K.Bottle, pos = spot, radius = 55, colour = 0 })
	run(0.95)
	expectEq(S.Listener.State, "Heard")
	expectEq(countMade(K.ListenerStep), 0, "the pause is silent")
	local closest, listened = math.huge, false
	run(6, function()
		if S.Listener.State == "Hunt" or S.Listener.State == "Listen" then
			closest = math.min(closest, (S.Listener.Pos - still.pos).Magnitude)
			listened = listened or S.Listener.State == "Listen"
		end
	end)
	expect(listened, "it never stood and listened")
	expect(closest < 6, "it came no nearer than " .. closest)
	expect(tells("Click") >= 2 and tells("Turn") >= 1, "it has to give itself away while it listens")
	expectEq(still.state, "Alive", "standing still beside the noise has to work")
	expectEq(S.Listener:Reach(still, now()), Config.Listener.StillReach)
	still.stance = CROUCH
	expectEq(S.Listener:Reach(still, now()), Config.Listener.Radius)
end)

tests["footsteps across the school do not call it off, a bottle does"] = case(function()
	local far
	person(S.Map.Data.spawns[1].Position)
	local from, heading = awake()
	for _, node in S.Map.Data.nodes do
		local away = (node - from).Magnitude
		if not far and away > 60 and away < 90 and math.abs(node.Y - from.Y) < 1 then
			far = node
		end
	end
	S.Noise:Emit({ kind = K.Clap, pos = from + heading * 14, radius = 75, colour = 0 })
	run(0.2)
	expectEq(S.Listener.State, "Heard")
	S.Listener:Hear({ kind = K.Step, pos = far, radius = 48, colour = 0 }, now())
	run(4)
	expect((S.Listener.Pos - ROOT - from).Magnitude < 22, "it left")
	S.Listener:Hear({ kind = K.Bottle, pos = far, radius = 55, colour = 0 }, now())
	run(6)
	expect((S.Listener.Pos - ROOT - far).Magnitude < (from - far).Magnitude - 10, "a bottle has to work")
end)

tests["it stands over you: whoever does not move is left alone, whoever moves is not"] = case(function()
	local from, heading, length = corridor()
	local spot = from + heading * math.min(length * 0.6, 20)
	local calm = person(spot)
	person(S.Map.Data.spawns[1].Position)
	person(S.Map.Data.spawns[2].Position)
	for _, moves in { false, true } do
		awake()
		calm.stance = STILL
		S.Noise:Emit({ kind = K.Clap, pos = spot, radius = 75, colour = 0 })
		local loomed, left = 0, false
		table.clear(made)
		run(14, function(dt)
			if S.Listener.State == "Loom" then
				loomed += dt
				if moves and loomed > Config.Listener.LoomGrace + 0.6 then
					S.Noise:Emit({ kind = K.Step, pos = spot, radius = 24, colour = 0, actor = calm })
				end
			elseif loomed > 0 then
				left = true
			end
		end)
		expect(loomed > 1, "it never stood over them")
		expect(tells("Loom") >= 1 and left)
		expectEq(calm.state, if moves then "Ghost" else "Alive")
	end
end)

tests["it follows a walker, a few steps behind, and takes one step too many"] = case(function()
	local walker, followed, closest, late = nil, 0, math.huge, 0
	local from, heading = corridor()
	person(S.Map.Data.spawns[2].Position)
	for _ = 1, 8 do
		awake()
		walker = walker or person(from + heading * 20)
		local stops = now() + 7
		local silentAt
		local nextStep = 0
		run(10, function()
			local walking = now() < stops and S.Listener.State ~= "Loom"
			if walking and now() >= nextStep then
				nextStep = now() + 0.42
				S.Noise:Emit({ kind = K.Step, pos = walker.pos - ROOT, radius = 24, colour = 0, actor = walker })
				silentAt = now()
			end
			if S.Listener.State == "Follow" then
				followed += 1
				closest = math.min(closest, (S.Listener.Pos - walker.pos).Magnitude)
				if not walking and S.Listener.Stance ~= STILL then
					late = math.max(late, now() - silentAt)
				end
			end
		end)
		expectEq(walker.state, "Alive")
		if followed > 20 then
			break
		end
	end
	expect(followed > 20, "it never followed")
	expect(closest > 9, "it is supposed to keep its distance, not " .. closest)
	expect(late < 1, "it stops when you stop")
end)

tests["the director rests after a peak, and nobody is told where anybody is"] = case(function()
	local someone = person(S.Map.Data.spawns[1].Position)
	person(S.Map.Data.spawns[2].Position)
	awake()
	S.Director:Begin()
	expectEq(S.Director.Mood, "Calm")
	S.Listener:End()
	run(Config.Director.Rest[2] + 1)
	expectEq(S.Director.Mood, "Build")
	run(Config.Director.Flat)
	for _ = 1, 20 do
		local spot = S.Director:Where()
		expect(spot and (spot + ROOT - someone.pos).Magnitude > 8, "that would be cheating")
	end
end)

tests["a door creaks, unless it is opened slowly or passed on the other side"] = case(function()
	local door = S.Map.Data.doors[1]
	local walker = person(S.Map.Data.spawns[1].Position)
	person(S.Map.Data.spawns[2].Position)
	S.Hazards:Begin()
	local function pass(stance, along)
		walker.pos = door.hinge + door.along * along + ROOT
		walker.stance = stance
		table.clear(made)
		S.Hazards:Step()
		walker.pos = S.Map.Data.spawns[1].Position + ROOT
		walker.stance = STILL
		run(3.2)
		for _, spec in made do
			if spec.kind == K.Hazard and spec.surface == "Door" then
				return spec.radius
			end
		end
		return nil
	end
	expectEq(pass(CROUCH, 2), nil, "slowly")
	expectEq(pass(STILL, 2), nil)
	expectEq(pass(WALK, 2), 30)
	expectNear(pass(SPRINT, 2), 48, 0.01)
	expectEq(pass(WALK, 5), nil, "there is room to go round")
end)

tests["a creaking door is a noise, not a decoy"] = case(function()
	person(S.Map.Data.spawns[1].Position)
	awake()
	S.Listener.State = "Listen"
	local far = S.Listener.Pos - ROOT + Vector3.new(50, 0, 0)
	S.Listener:Hear({ kind = K.Hazard, surface = "Door", pos = far, radius = 48, colour = 14 }, now())
	expectEq(S.Listener:Best(now()), nil, "further off than it cares about")
	S.Listener:Hear({ kind = K.Hazard, surface = "Bell", pos = far, radius = 48, colour = 14 }, now())
	expect(S.Listener:Best(now()), "a bell still works")
end)

tests["in a cupboard, standing still always works, and moving never does"] = case(function()
	local hide = S.Map.Data.hides[1]
	local hider = person(hide.pos)
	person(S.Map.Data.spawns[1].Position)
	person(S.Map.Data.spawns[2].Position)
	local function creak()
		S.Noise:Emit({ kind = K.Step, pos = hide.pos, radius = 24, colour = 0, actor = hider })
	end
	-- It heard somebody go in there. It comes, stands outside, and goes away again.
	awake()
	S.Listener.Pos = hide.front + Vector3.new(14, 3, 0)
	creak()
	table.clear(made)
	local checked, nearest = 0, math.huge
	run(26, function(dt)
		hider.stance = STILL
		if S.Listener.State == "Check" and S.Listener.Stance == STILL then
			checked += dt
			nearest = math.min(nearest, (S.Listener.Pos - hider.pos).Magnitude)
		end
		expect(S.Listener.State ~= "Loom", "it found somebody who was not there")
	end)
	expect(checked > Config.Listener.CheckTime[1] - 1, "it looked for only " .. checked)
	expect(nearest > 3 and nearest < 5.5, "from " .. nearest)
	expect(tells("Drag") >= 1 and tells("Breath") >= 1 and tells("Click") >= 1)
	expectEq(hider.state, "Alive")
	expect(S.Listener:Hidden(hider, now()))
	expectEq(S.Listener:Reach(hider, now()), 0)
	hider.stance = WALK
	expect(not S.Listener:Hidden(hider, now()))
	expectEq(S.Listener:Reach(hider, now()), Config.Listener.Radius)
	hider.stance = STILL
	S.Listener:Enrage()
	expect(S.Listener:Reach(hider, now()) > 0, "not in overtime")
end)

tests["the same cupboard three times is once too often, and still not the end"] = case(function()
	local hide = S.Map.Data.hides[1]
	local hider = person(hide.pos)
	person(S.Map.Data.spawns[1].Position)
	person(S.Map.Data.spawns[2].Position)
	awake()
	local loomed = false
	for try = 1, Config.Listener.Trust + 1 do
		S.Listener.Pos, S.Listener.State = hide.front + Vector3.new(14, 3, 0), "Prowl"
		S.Noise:Emit({ kind = K.Step, pos = hide.pos, radius = 24, colour = 0, actor = hider })
		run(26, function()
			loomed = loomed or (S.Listener.State == "Loom" and S.Listener:Subject() == hider) -- not somebody it met on the way
		end)
		expectEq(loomed, try > Config.Listener.Trust, "visit " .. try)
	end
	run(4)
	expectEq(hider.state, "Alive", "it bent down, nobody moved, it left")
end)

tests["it looks into empty cupboards as well"] = case(function()
	person(S.Map.Data.spawns[1].Position)
	local hide = S.Map.Data.hides[1]
	local visits = 0
	for _ = 1, 12 do
		awake()
		S.Listener.Pos = hide.front + Vector3.new(16, 3, 0)
		S.Noise:Emit({ kind = K.Bottle, pos = hide.front + Vector3.new(8, 0, 0), radius = 55, colour = 0 })
		run(26, function()
			if S.Listener.State == "Check" and S.Listener.Stance == STILL then
				visits += 1
			end
		end)
		if visits > 20 then
			break
		end
	end
	expect(visits > 20, "it never looked")
end)

-- Several people at once -------------------------------------------------------------------------------------------
-- Numbers refer to docs/multiplayer.md.

local function stepBy(actor, radius)
	S.Noise:Emit({ kind = K.Step, pos = actor.pos - ROOT, radius = radius or 24, colour = 0, actor = actor })
end

-- Somebody it is standing over, and somebody else `away` studs further along the same corridor.
local function pair(away)
	local from, heading, length = corridor()
	local spot = from + heading * math.min(length * 0.5, 16)
	local first = person(spot)
	local second = person(spot + heading * away)
	person(S.Map.Data.spawns[1].Position)
	person(S.Map.Data.spawns[2].Position)
	awake()
	S.Listener.Pos = spot - heading * 2.2 + ROOT
	run(0.1)
	expectEq(S.Listener.State, "Loom")
	return first, second
end

tests["M1 with two in reach it goes for the nearest, whoever joined first"] = case(function()
	local from, heading = corridor()
	for _, nearestJoinedFirst in { true, false } do
		for _, actor in S.Actors:All() do
			S.Actors:Remove(actor)
		end
		local spot = from + heading * 14
		local a = person(spot + heading * (if nearestJoinedFirst then 2 else 3.9))
		local b = person(spot + heading * (if nearestJoinedFirst then 3.9 else 2))
		person(S.Map.Data.spawns[1].Position)
		awake()
		S.Listener.Pos = spot + ROOT
		stepBy(a, 7)
		stepBy(b, 7)
		run(0.05)
		expectEq(S.Listener.State, "Loom")
		expectEq(S.Listener:Subject(), if nearestJoinedFirst then a else b)
	end
end)

tests["M2 of two walkers it hears, it follows the nearer one, and does not dither"] = case(function()
	local from, heading, length = corridor()
	local near, far = person(from + heading * 18), person(from + heading * math.min(length, 34))
	person(S.Map.Data.spawns[1].Position)
	local subjects, changes, last = {}, 0, nil
	awake()
	local nextStep = 0
	run(7, function()
		if now() >= nextStep and S.Listener.State ~= "Loom" then
			nextStep = now() + 0.42
			stepBy(near)
			stepBy(far)
		end
		local subject = S.Listener:Subject()
		if subject and subject ~= last then
			changes += 1
			last = subject
		end
		if subject then
			subjects[subject] = (subjects[subject] or 0) + 1
		end
	end)
	expect((subjects[near] or 0) > (subjects[far] or 0) * 3, "it should have kept to the nearer one")
	expect(changes <= 3, "it changed its mind " .. changes .. " times")
end)

tests["M3 while it follows one, a runner close by takes its attention, a walker does not"] = case(function()
	local from, heading = corridor()
	local followed, other = person(from + heading * 18), person(from + heading * 26)
	person(S.Map.Data.spawns[1].Position)
	local function untilFollowing()
		for _ = 1, 12 do
			awake()
			stepBy(followed)
			run(2.2, function()
				if S.Listener.State == "Follow" then
					stepBy(followed, 7)
				end
			end)
			if S.Listener.State == "Follow" then
				return
			end
		end
		error("it never followed")
	end
	untilFollowing()
	stepBy(other)
	run(0.2)
	expectEq(S.Listener:Subject(), followed, "a walker further off changes nothing")
	stepBy(other, 48)
	run(0.2)
	expect(S.Listener.State ~= "Follow", "somebody ran past and it did not care")
	expectEq(S.Listener:Subject(), other)
end)

tests["M4 whoever makes a noise beside it while it stands over somebody else is next"] = case(function()
	local first, second = pair(6)
	run(Config.Listener.LoomGrace + 0.6)
	stepBy(second, 7)
	run(0.2)
	expectEq(S.Listener:Subject(), first, "creeping away from it has to work")
	stepBy(second)
	run(0.2)
	expectEq(S.Listener.State, "Loom")
	expectEq(S.Listener:Subject(), second)
	expectEq(first.state, "Alive")
	expectEq(second.state, "Alive", "they get the same chance to stand still")
	expectEq(S.Listener:Reach(first, now()), 0, "and the first one is let go")
end)

tests["a bottle broken far away calls it off you, and one at your feet does not"] = case(function()
	for _, far in { true, false } do
		for _, actor in S.Actors:All() do
			S.Actors:Remove(actor)
		end
		local first = pair(40)
		local here = first.pos - ROOT
		run(Config.Listener.LoomGrace + 0.6)
		expectEq(S.Listener.State, "Loom")
		local away
		for _, node in S.Map.Data.nodes do
			local gap = (node - here).Magnitude
			if gap > 25 and gap < 45 and math.abs(node.Y - here.Y) < 1 then
				away = node
			end
		end
		S.Noise:Emit({ kind = K.Bottle, pos = if far then away else here + Vector3.new(1, 0, 0), radius = 55, colour = 0, actor = first, from = here })
		run(5)
		expectEq(first.state, if far then "Alive" else "Ghost", if far then "it was not you that broke" else "that was right beside it")
		if far then
			expect(S.Listener.State ~= "Loom" and (S.Listener.Pos - first.pos).Magnitude > 6, "it should have gone to look: " .. S.Listener.State)
			expectEq(S.Listener:Reach(first, now()), 0, "and it lets you go")
		end
	end
end)

tests["M5 killing somebody while it stands over them is not free"] = case(function()
	local first, second = pair(5)
	run(Config.Listener.LoomGrace + 0.6)
	S.Noise:Emit({ kind = K.Strike, pos = second.pos - ROOT, radius = 45, colour = second.colour, actor = second })
	S.Combat:Eliminate(first, second, "Strike")
	run(0.3)
	expectEq(first.state, "Ghost")
	expectEq(S.Listener.State, "Loom")
	expectEq(S.Listener:Subject(), second)
end)

tests["M6 the person it is after can leave the game at any moment"] = case(function()
	for _, how in { "Loom", "Follow", "Hunt" } do
		local from, heading = corridor()
		local gone = person(from + heading * 12)
		person(S.Map.Data.spawns[1].Position)
		person(S.Map.Data.spawns[2].Position)
		awake()
		if how == "Loom" then
			S.Listener.Pos = gone.pos - heading * 2.2
		end
		stepBy(gone, if how == "Hunt" then 48 else 24)
		run(if how == "Loom" then 0.2 else 2)
		S.Combat:Eliminate(gone, nil, "Left")
		S.Actors:Remove(gone)
		run(12)
		expect(S.Listener:Subject() ~= gone, how .. ": it is waiting for somebody who has left")
		expect(S.Listener.State ~= "Loom" and S.Listener.State ~= "Follow", how .. ": stuck in " .. S.Listener.State)
	end
end)

tests["M7 two in one cupboard: the one who fidgets is the one it finds"] = case(function()
	local hide = S.Map.Data.hides[1]
	local still, fidget = person(hide.pos), person(hide.pos)
	person(S.Map.Data.spawns[1].Position)
	awake()
	S.Listener.Pos = hide.front + ROOT
	run(1.5)
	expect(S.Listener:Hidden(still, now()) and S.Listener:Hidden(fidget, now()))
	S.Listener.Pos, S.Listener.State = hide.front + ROOT, "Listen"
	stepBy(fidget, 7)
	S.Listener:Step(0.05)
	expectEq(S.Listener:Subject(), fidget)
	expectEq(still.state, "Alive")
end)

tests["M8 a calm spell for one is not a dull evening for another"] = case(function()
	local data = S.Map.Data
	local scared, bored = person(data.spawns[1].Position), nil
	local best = 0
	for _, spawn in data.spawns do
		local away = (spawn.Position - scared.pos).Magnitude
		if away > best and math.abs(spawn.Position.Y) < 1 then
			best, bored = away, spawn.Position
		end
	end
	bored = person(bored)
	awake()
	S.Director:Begin()
	run(Config.Director.Flat * 2.6, function()
		-- It hangs about beside one of them the whole time.
		S.Listener.Pos, S.Listener.State = scared.pos + Vector3.new(0, 0, 9), "Lurk"
	end)
	S.Listener:End()
	local towards = 0
	for _ = 1, 20 do
		local spot = S.Director:Where()
		if spot and (spot + ROOT - bored.pos).Magnitude < (spot + ROOT - scared.pos).Magnitude then
			towards += 1
		end
	end
	expect(towards >= 17, `only {towards} of 20 walks went the other person's way`)
end)

tests["M9 attention is shared out"] = case(function()
	local from, heading = corridor()
	local a, b = person(from + heading * 16), person(from + heading * 17)
	person(S.Map.Data.spawns[1].Position)
	S.Director:Begin()
	expectNear(S.Director:Interest(a), S.Director:Interest(b), 1e-6)
	awake()
	stepBy(a)
	run(4, function()
		if S.Listener:Subject() == a then
			stepBy(a, 7)
		end
	end)
	expect(S.Director:Interest(b) > S.Director:Interest(a), "it has had its fill of the first one")
	expect(S.Director:Interest(b) <= 1.6 and S.Director:Interest(a) >= 0.6, "a leaning, not a verdict")
end)

tests["M10 a door creaks for whoever is nearest it"] = case(function()
	local door = S.Map.Data.doors[1]
	local at = door.hinge + door.along * 1.9
	local far, near = person(at + door.along * 1.9), person(at)
	far.stance, near.stance = WALK, WALK
	S.Hazards:Begin()
	table.clear(made)
	S.Hazards:Step()
	for _, spec in made do
		if spec.surface == "Door" then
			expectEq(spec.owner, near)
			return
		end
	end
	error("no creak")
end)

tests["M11 a slow connection is given longer to stand still"] = case(function()
	local quick, slow = person(S.Map.Data.spawns[1].Position), person(S.Map.Data.spawns[2].Position)
	function slow.player:GetNetworkPing()
		return 0.35
	end
	function quick.player:GetNetworkPing()
		return 0.05
	end
	expectNear(S.Listener:Grace(quick), Config.Listener.LoomGrace + 0.05, 1e-6)
	expectNear(S.Listener:Grace(slow), Config.Listener.LoomGrace + 0.35, 1e-6)
	function slow.player:GetNetworkPing()
		return 30 -- unplugging the cable is not a strategy
	end
	expect(S.Listener:Grace(slow) <= Config.Listener.LoomGrace + 0.5)
	expectEq(S.Listener:Grace(S.Actors:AddBot()), Config.Listener.LoomGrace)
end)

tests["two bottles fool it, the third leads to the hand"] = case(function()
	local data = S.Map.Data
	local thrower = person(data.spawns[1].Position)
	person(data.spawns[2].Position)
	awake()
	local from, heading, length = corridor()
	local spot = from + heading * math.min(length * 0.6, 20)
	local hand = from + heading * 2
	for try = 1, 3 do
		S.Listener.Pos, S.Listener.State = from + heading * 10 + ROOT, "Prowl"
		S.Noise:Emit({ kind = K.Bottle, pos = spot, radius = 55, colour = 0, actor = thrower, from = hand })
		local arrived
		run(8, function()
			if not arrived and S.Listener.State == "Listen" then
				arrived = S.Listener.Pos - ROOT
			end
		end)
		expect(arrived, "it did not come to bottle " .. try)
		local goal = if try < 3 then spot else hand
		expect((arrived - goal).Magnitude < 4, `bottle {try}: it went {(arrived - goal).Magnitude} studs from where it should have`)
		run(12) -- it loses interest
	end
end)

tests["waiting behind a door, all it gives away is its breath"] = case(function()
	person(S.Map.Data.spawns[1].Position)
	local waited, breaths, others = 0, 0, 0
	for _ = 1, 11 do
		local from = awake()
		S.Noise:Emit({ kind = K.Bottle, pos = from, radius = 55, colour = 0 })
		run(40, function(dt)
			if S.Listener.State == "Lurk" and S.Listener.Stance == STILL then
				waited += dt
				for _, spec in made do
					if spec.kind == K.ListenerStep then
						if spec.surface == "Breath" or spec.surface == "Above" then
							breaths += 1
							expect(spec.radius <= 26)
						else
							others += 1
						end
					end
				end
			end
			table.clear(made)
		end)
		if waited > 3 then
			break
		end
	end
	expect(waited > 3, "it never waited")
	expect(breaths >= 1 and others <= 1, `{breaths} breaths, {others} other sounds`)
end)

-- What it does that hurts nobody -----------------------------------------------------------------------------------

-- Runs fn with some of the Listener's numbers changed, and puts them back whatever happens.
local function with(numbers, fn)
	local before = {}
	for key, value in numbers do
		before[key], Config.Listener[key] = Config.Listener[key], value
	end
	local ok, message = pcall(fn)
	for key, value in before do
		Config.Listener[key] = value
	end
	if not ok then
		error(message, 0)
	end
end

tests["it hums on its rounds, and the tune breaks off when it hears something"] = case(function()
	person(S.Map.Data.spawns[1].Position)
	with({ TuneChance = 1 }, function()
		for _ = 1, 8 do -- now and then it treads softly, and then it does not hum either
			local _, heading = awake()
			S.Listener.State = "Linger" -- over at once: it sets off on its rounds
			table.clear(made)
			run(12, function()
				if tells("Tune") == 3 then
					S.Noise:Emit({ kind = K.Bottle, pos = S.Listener.Pos - ROOT + heading * 12, radius = 55, colour = 0 })
				end
			end)
			if tells("Tune") > 0 then
				break
			end
		end
	end)
	expectEq(tells("Tune"), 3, "not one more note")
end)

tests["it hums to whoever it has taken"] = case(function()
	local victim = person((corridor()))
	person(S.Map.Data.spawns[1].Position)
	person(S.Map.Data.spawns[2].Position)
	with({ Lullaby = 1, Mercy = 0 }, function()
		local from, heading = awake()
		S.Listener.Pos = from + heading * 2.5 + ROOT
		run(Config.Listener.LoomGrace + 0.5, function()
			if victim.state == "Alive" then
				stepBy(victim, 7) -- somebody who will not stand still
			end
		end)
		expectEq(victim.state, "Ghost")
		table.clear(made)
		run(2.4)
		expectEq(tells("Tune"), 0, "first it is quiet")
		run(7.5)
		expectEq(S.Listener.State, "Feed")
		expectEq(tells("Tune"), Config.Listener.Notes)
	end)
end)

tests["it claps back: after a silence, once, and not every time"] = case(function()
	local from, heading, length = corridor()
	local clapper = person(from + heading * math.min(length, 30))
	person(S.Map.Data.spawns[1].Position)
	with({ AnswerChance = 1 }, function()
		awake()
		table.clear(made)
		local function clap()
			S.Noise:Emit({ kind = K.Clap, pos = clapper.pos - ROOT, radius = 75, colour = 1, actor = clapper })
		end
		clap()
		run(0.8)
		expectEq(tells("Answer"), 0, "first there is nothing")
		run(1)
		expectEq(tells("Answer"), 1)
		clap()
		run(2.5)
		expectEq(tells("Answer"), 1, "it does not do it again so soon")
	end)
end)

tests["lightning shows it to somebody it could walk up to, and to nobody else"] = case(function()
	local from, heading, length = corridor()
	local someone = person(from + heading * math.min(length, 26))
	person(S.Map.Data.spawns[1].Position)
	local function strike(seen)
		awake()
		S.Director:Begin()
		if not seen then
			S.Listener.Pos = S.Map.Data.den + ROOT
		end
		S.Listener.State = "Linger"
		table.clear(made)
		S.Round.EndsAt = now() + Config.Phase.Hunt * (1 - Config.Rain.At[1]) - 0.01
		run(0.2)
		S.Director:End()
		return tells("Stand")
	end
	expectEq(strike(true), 1)
	local offset = someone.pos - S.Listener.Pos
	expectNear(math.cos(S.Listener.Yaw - yawOf(offset)), 1, 0.01, "looking at them")
	expectEq(S.Listener.Stance, STILL)
	expectEq(someone.state, "Alive")
	expectEq(strike(false), 0, "through walls it is only weather")
end)

tests["on the ceiling it breathes from above, and lands with a thud when something calls it"] = case(function()
	person(S.Map.Data.spawns[1].Position)
	with({ HangChance = 1, WaitTime = { 60, 60 }, CheckChance = 0, Digests = 1, Feed = { 0.1, 0.1 } }, function()
		local above = false
		for _ = 1, 10 do
			awake()
			S.Listener.State = "Linger"
			S.Noise:Emit({ kind = K.Bottle, pos = (corridor()), radius = 55, colour = 0 })
			table.clear(made)
			run(45, function()
				above = above or tells("Above") > 0
			end)
			if above and S.Listener.State == "Lurk" then
				break
			end
			above = false
		end
		expect(above, "it never went up")
		table.clear(made)
		S.Noise:Emit({ kind = K.Step, pos = S.Listener.Pos - ROOT + Vector3.new(Config.Listener.Patient + 12, 0, 0), radius = 48, colour = 0 })
		run(0.2)
		expectEq(S.Listener.State, "Lurk", "it is waiting for somebody nearer")
		S.Noise:Emit({ kind = K.Bottle, pos = S.Listener.Pos - ROOT + Vector3.new(6, 0, 0), radius = 55, colour = 0 })
		run(0.2)
		expect(S.Listener.State ~= "Lurk")
		local landed = 0
		for _, spec in made do
			landed += if spec.kind == K.ListenerStep and not spec.tell then 1 else 0
		end
		expect(landed >= 1, "it has to come down")
	end)
end)

tests["it lets you go, and then it looks back"] = case(function()
	with({ LookBackChance = 1 }, function()
		local first = pair(40)
		run(Config.Listener.LoomGrace + Config.Listener.LoomTime[2] + 0.2)
		expect(S.Listener.State ~= "Loom")
		table.clear(made)
		run(3.2)
		expect(tells("Turn") >= 1, "it just left")
		expectEq(first.state, "Alive")
		expectEq(S.Listener:Reach(first, now()), 0, "it is only looking")
	end)
end)

-- Zone ------------------------------------------------------------------------------------------------------------

tests["the circle closes, hearts beat faster, and one survivor remains"] = case(function()
	local people = {}
	for index = 1, 5 do
		people[index] = person(S.Map.Data.spawns[index].Position)
	end
	S.Round.Phase = "Silence"
	S.Zone:Begin()
	expectEq(S.Zone:RadiusAt(now()), Config.Silence.StartRadius)
	expectNear(S.Zone:RadiusAt(now() + 1000), Config.Silence.EndRadius, 0.001)
	run(5)
	local early = countMade(K.Heartbeat)
	run(Config.Phase.Silence - 5)
	expect(early >= 3 and countMade(K.Heartbeat) > early * 3)
	S.Round.Phase = "Overtime"
	S.Zone:Collapse()
	run(Config.Phase.Overtime)
	expectEq(#S.Actors:Alive(), 1)
	local centre = S.Zone.State.c
	local function away(actor)
		return Vector3.new(actor.pos.X - centre.X, 0, actor.pos.Z - centre.Z).Magnitude
	end
	local survivor = S.Actors:Alive()[1]
	for _, actor in people do
		expect(away(survivor) <= away(actor) + 0.01, "the closest should have won")
	end
end)

tests["the outside timer drains and slowly refills"] = case(function()
	local a = person(S.Map.Data.spawns[1].Position)
	person(S.Map.Data.spawns[2].Position)
	S.Zone:Begin()
	S.Zone.State.r0, S.Zone.State.r1 = 0, 0
	run(2)
	expectNear(a.outside, 2, 0.15)
	S.Zone.State.r0, S.Zone.State.r1 = 1000, 1000
	run(2)
	expectNear(a.outside, 1, 0.2)
	expect(#received(a, "Self") > 4)
end)

-- Snapshot and Gateway ----------------------------------------------------------------------------------------------

tests["snapshots go to ghosts and to nobody else"] = case(function()
	local alive, ghost, lobby = person((corridor())), person((corridor()), "Ghost"), person((corridor()), "Lobby")
	S.Listener:Begin()
	run(1)
	expectEq(#received(alive, "Snapshot"), 0)
	expectEq(#received(lobby, "Snapshot"), 0)
	local packets = received(ghost, "Snapshot")
	expectNear(#packets, Config.Ghost.SnapshotRate, 2)
	expect(buffer.len(packets[1]) < 1000)
	local _, entries = Codec.Decode(packets[1])
	expectEq(#entries, 2)
	expectEq(entries[1].id, alive.id)
	expectEq(entries[2].id, 255)
	table.clear(sent)
	S.Round.Live = false
	run(0.5)
	expectEq(#received(ghost, "Snapshot"), 0)
end)

tests["the gateway drops garbage"] = case(function()
	local actor = person((corridor()))
	local player = actor.player
	local nan = 0 / 0
	for _, value in { nan, math.huge, "x", {}, true } do
		S.Gateway:Act(player, "Strike", value)
		S.Gateway:Act(player, "Throw", value)
		S.Gateway:Act(player, "GhostNoise", value)
		S.Gateway:Act(player, "BuyCoins", value)
		S.Gateway:Act(player, "Equip", value)
		S.Gateway:Move(player, value, value, value)
	end
	S.Gateway:Act(player, "Strike", nil)
	S.Gateway:Act(player, "Throw", Vector3.new(nan, 0, 0))
	S.Gateway:Act(player, "Throw", Vector3.zero)
	S.Gateway:Act(player, nil, nil)
	S.Gateway:Act(player, {}, nil)
	S.Gateway:Act(player, "Move", nil)
	S.Gateway:Act(player, "Eliminate", nil)
	S.Gateway:Act(player, "Buy", string.rep("x", 500))
	expectEq(#made, 0)
	expectEq(#calls, 0)
	expect(not kicked(player))
end)

tests["the gateway passes on what is allowed, and not too often"] = case(function()
	local actor = person((corridor()))
	local player = actor.player
	S.Gateway:Act(player, "Equip", { slot = "Steps", id = "Claws" })
	expectEq(calls[1].name, "Shop.Equip")
	expectEq(calls[1].args[2], "Steps")
	table.clear(calls)
	S.Gateway:Act(player, "Settings", { volume = 0.5, nested = {}, [1] = true })
	expectEq(calls[1].args[2].volume, 0.5)
	expectEq(calls[1].args[2].nested, nil)
	table.clear(calls)
	for _ = 1, 50 do
		S.Gateway:Act(player, "Buy", "Claws")
	end
	expect(#calls <= 7, #calls .. " purchases got through")
	expect(not kicked(player), "that is not spam yet")
	for _ = 1, 6000 do
		S.Gateway:Act(player, "Nothing")
	end
	expect(kicked(player))
	expectEq(S.Gateway:Query(player, "Board", "Global"), nil)
end)

tests["clapping in the lobby rings for everybody, without a position"] = case(function()
	local actor = person((corridor()), "Lobby")
	expect(S.Combat:Clap(actor))
	expect(not S.Combat:Clap(actor))
	expectEq(#sent, 3) -- Self and Place from being created, then the ping
	expectEq(sent[3].name, "LobbyPing")
	expectEq(sent[3].args[1], actor.id)
end)

-- Actors ----------------------------------------------------------------------------------------------------------

tests["colours stay unique and bots make room"] = case(function()
	S.Round.Phase, S.Round.Live = "Lobby", false
	for _ = 1, 6 do
		S.Actors:AddBot()
	end
	for _ = 1, 4 do
		person((corridor()), "Lobby")
	end
	S.Actors:Step()
	expectEq(#S.Actors:All(), Config.Players.MaxActors)
	S.Actors:AssignColours()
	local seen, people = {}, 0
	for _, actor in S.Actors:All() do
		expect(actor.colour >= 1 and actor.colour <= 12 and not seen[actor.colour])
		seen[actor.colour] = true
		people += if actor.player then 1 else 0
	end
	expectEq(people, 4)
end)

return tests
