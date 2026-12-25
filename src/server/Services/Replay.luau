--!nonstrict
-- Remembers the last few seconds of everybody, so the lights can come on and show what nearly happened.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Codec = require(Shared.Codec)
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)

local Replay = {}

local LENGTH = Config.Replay.Length
local TAIL = 1.2 -- seconds shown after the last elimination
local MISS_TAIL = 2 -- seconds shown after a near miss
local MISS_SAFE = 3 -- nobody may die for this long, or it was not a miss
local MEMORY = LENGTH + MISS_SAFE + 1
local SAME_FLOOR = 4 -- studs of height difference that still count as the same storey

-- Rough bytes on the wire. Two clips have to stay under 60 KB together.
local ENTRY_BYTES = 64
local FRAME_BYTES = 24
local CLIP_BUDGET = 25000
local MAX_NOISES = 50

local S
local running = false
local nextAt = 0
local frames = {} -- { t, e = { { id, pos, yaw, stance } } }, oldest first
local noises = {} -- { t, k, p, r, c }
local strikes = {} -- [actorId] = time of the last swing
local pairsNear = {} -- [key] = { a, b, aPos, bPos, distance, at }
local people = {} -- [id] = { id, name, colour }
local best -- { score, clip }
local lastKill -- { a, b, at, distance }
local listenerPose

local function round(value: number): number
	return math.floor(value * 100 + 0.5) / 100
end

local function roundVector(v: Vector3): Vector3
	return Vector3.new(round(v.X), round(v.Y), round(v.Z))
end

local function reset()
	table.clear(frames)
	table.clear(noises)
	table.clear(strikes)
	table.clear(pairsNear)
	table.clear(people)
	best, lastKill, listenerPose = nil, nil, nil
	nextAt = 0
end

local function surfaceDistance(a: Vector3, b: Vector3): number
	return math.max(0, (a - b).Magnitude - Config.Body.Radius * 2)
end

local function find(frame, id: number)
	for _, entry in frame.e do
		if entry.id == id then
			return entry
		end
	end
	return nil
end

-- Cuts [focus - lead, focus + tail] out of the ring and keeps only the bodies that fit the size budget:
-- the two people it is about, the Listener, then whoever was closest.
local function cut(kind: string, a: number, b: number?, focusAt: number, tail: number, distance: number)
	local from, to = focusAt + tail - LENGTH, focusAt + tail
	local window = {}
	for _, frame in frames do
		if frame.t >= from - 1e-3 and frame.t <= to + 1e-3 then
			table.insert(window, frame)
		end
	end
	if #window < 2 then
		return nil
	end
	local start = window[1].t

	local focusFrame = window[1]
	for _, frame in window do
		if math.abs(frame.t - focusAt) < math.abs(focusFrame.t - focusAt) then
			focusFrame = frame
		end
	end
	local subject = find(focusFrame, a) or (b and find(focusFrame, b))
	if not subject then
		for index = #window, 1, -1 do
			subject = find(window[index], a)
			if subject then
				break
			end
		end
	end

	local ranked = {}
	local seen = {}
	for _, frame in window do
		for _, entry in frame.e do
			if not seen[entry.id] then
				seen[entry.id] = true
				local rank = if subject then (entry.pos - subject.pos).Magnitude else 0
				if entry.id == a or entry.id == b then
					rank = -2
				elseif entry.id == Codec.ListenerId then
					rank = -1
				end
				table.insert(ranked, { id = entry.id, rank = rank })
			end
		end
	end
	table.sort(ranked, function(x, y)
		if x.rank ~= y.rank then
			return x.rank < y.rank
		end
		return x.id < y.id
	end)
	local room = math.max(3, math.floor((CLIP_BUDGET / #window - FRAME_BYTES) / ENTRY_BYTES))
	local kept = {}
	local actors = {}
	for index = 1, math.min(room, #ranked) do
		local id = ranked[index].id
		kept[id] = true
		table.insert(actors, people[id] or { id = id, name = "?", colour = 0 })
	end

	local clipFrames = {}
	for _, frame in window do
		local entries = {}
		for _, entry in frame.e do
			if kept[entry.id] then
				table.insert(entries, entry)
			end
		end
		table.insert(clipFrames, { t = round(frame.t - start), e = entries })
	end

	local clipNoises = {}
	for index = #noises, 1, -1 do
		local noise = noises[index]
		if noise.t >= start and noise.t <= to and #clipNoises < MAX_NOISES then
			table.insert(clipNoises, 1, { t = round(noise.t - start), k = noise.k, p = noise.p, r = noise.r, c = noise.c })
		end
	end

	return {
		kind = kind,
		a = a,
		b = b,
		focus = round(math.clamp(focusAt - start, 0, window[#window].t - start)),
		distance = round(distance),
		duration = clipFrames[#clipFrames].t,
		actors = actors,
		frames = clipFrames,
		noises = clipNoises,
	}
end

function Replay:Init(services)
	S = services
end

function Replay:Start()
	S.Noise.Made:Connect(function(spec, time)
		if not running then
			return
		end
		local at = time or workspace:GetServerTimeNow()
		if spec.kind == Config.Noise.Strike and spec.actor then
			strikes[spec.actor.id] = at
		end
		if spec.kind ~= Config.Noise.Hum and not spec.tell and spec.surface ~= "Door" then -- a clip does not say which hazard it was
			table.insert(noises, {
				t = at,
				k = spec.kind,
				p = roundVector(spec.pos),
				r = round(spec.radius),
				c = spec.colour or 0,
			})
		end
	end)
	S.Combat.Eliminated:Connect(function(actor, by, cause)
		if not running then
			return
		end
		local at = workspace:GetServerTimeNow()
		-- Whoever they were brushing past did not get away with it after all.
		for key, near in pairsNear do
			if near.a == actor or near.b == actor then
				pairsNear[key] = nil
			end
		end
		local killer = by and by.id
		local killerPos = by and by.pos
		if cause == "Listener" then
			killer, killerPos = Codec.ListenerId, S.Listener.Pos
		end
		lastKill = {
			a = actor.id,
			b = killer,
			at = at,
			distance = if killerPos then surfaceDistance(actor.pos, killerPos) else 0,
		}
	end)
end

function Replay:Begin()
	reset()
	running = true
	for _, actor in S.Actors:Alive() do
		people[actor.id] = { id = actor.id, name = actor.name, colour = actor.colour }
	end
	people[Codec.ListenerId] = { id = Codec.ListenerId, name = "The Listener", colour = Palette.ListenerIndex }
end

-- Somebody who took a bot's place after the start.
function Replay:Join(actor)
	if running then
		people[actor.id] = { id = actor.id, name = actor.name, colour = actor.colour }
	end
end

local function record(at: number, alive)
	local entries = {}
	for _, actor in alive do
		table.insert(entries, { id = actor.id, pos = roundVector(actor.pos), yaw = round(actor.yaw), stance = actor.stance })
	end
	local listener = S.Listener
	local stance = listener.Stance or Config.Stance.Still
	if listener.Pos and listener.State ~= "Gone" then
		listenerPose = { id = Codec.ListenerId, pos = roundVector(listener.Pos), yaw = round(listener.Yaw or 0), stance = stance }
	end
	-- Once it is sent away it keeps standing where it was, so it does not blink out of its own kill.
	if listenerPose then
		table.insert(entries, listenerPose)
	end
	table.insert(frames, { t = at, e = entries })
	while frames[1] and frames[1].t < at - MEMORY do
		table.remove(frames, 1)
	end
	while noises[1] and noises[1].t < at - MEMORY do
		table.remove(noises, 1)
	end
end

-- Lower is better. Distance matters most, then whether it makes a good story.
local function scoreOf(near): number
	local score = near.distance
	if near.a.isBot and near.b.isBot then
		score += 12
	end
	if not S.Map:Sees(near.aPos, near.bPos) then
		score += 5
	end
	for _, actor in { near.a, near.b } do
		-- Somebody who swung knew. The good ones are where neither did.
		if strikes[actor.id] and math.abs(strikes[actor.id] - near.at) < 2 then
			score += 6
		end
	end
	return score
end

local function watch(at: number, alive)
	for i = 1, #alive do
		for j = i + 1, #alive do
			local a, b = alive[i], alive[j]
			if math.abs(a.pos.Y - b.pos.Y) < SAME_FLOOR then
				local distance = surfaceDistance(a.pos, b.pos)
				if distance <= Config.Replay.NearMissMax then
					local key = a.id * 1000 + b.id
					local near = pairsNear[key]
					if not near then
						pairsNear[key] = { a = a, b = b, aPos = a.pos, bPos = b.pos, distance = distance, at = at }
					elseif distance < near.distance then
						near.distance, near.at = distance, at
						near.aPos, near.bPos = a.pos, b.pos
					end
				end
			end
		end
	end

	for key, near in pairsNear do
		if at - near.at >= MISS_SAFE then
			pairsNear[key] = nil
			if near.a.state == "Alive" and near.b.state == "Alive" then
				for _, actor in { near.a, near.b } do
					local closest = actor.stats.closest
					if not closest or near.distance < closest then
						actor.stats.closest = round(near.distance)
					end
				end
				local score = scoreOf(near)
				if not best or score < best.score then
					local clip = cut("NearMiss", near.a.id, near.b.id, near.at, MISS_TAIL, near.distance)
					if clip then
						best = { score = score, clip = clip }
					end
				end
			end
		end
	end
end

function Replay:Step()
	if not running then
		return
	end
	local at = workspace:GetServerTimeNow()
	if at < nextAt then
		return
	end
	-- Keeps the average rate right although the server steps at 20 Hz.
	local interval = 1 / Config.Replay.Rate
	nextAt = if at - nextAt > interval then at + interval else nextAt + interval
	local alive = S.Actors:Alive()
	record(at, alive)
	watch(at, alive)
end

function Replay:Stop()
	if not running then
		return {}
	end
	running = false
	local finalKill = lastKill
		and frames[#frames]
		and frames[#frames].t - lastKill.at < LENGTH / 2
		and cut("FinalKill", lastKill.a, lastKill.b, lastKill.at, TAIL, lastKill.distance)
	local message = { finalKill = finalKill or nil, nearMiss = best and best.clip }
	reset()
	return message
end

return Replay
