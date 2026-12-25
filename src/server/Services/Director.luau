--!nonstrict
--[[
	Keeps the fear from going flat. It follows how tense things are for the people playing and moves the round between
	building up, a peak and a rest. It only ever says where the Listener might like to walk next and how quarrelsome the
	bots are: it never tells anybody where somebody is, and it cannot kill.
]]
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)

local Director = {
	Mood = "Calm", -- "Calm" | "Build" | "Peak"
	Tension = 0, -- 0 to 1, the most frightened person alive
}

local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)
local WEIGHT = { Loom = 1.3, Hunt = 1, Follow = 1, Heard = 0.9, Listen = 0.8, Lurk = 0.6, Check = 1, Search = 0.7, Prowl = 0.6, Feed = 0.4 }
local AUDIBLE = 48 -- studs within which the Listener frightens anybody

local S
local rng = Random.new()
local tension = {} -- [actor]
local flat = {} -- [actor] = since when nothing has frightened them
local attention = {} -- [actor] = seconds the Listener has spent on them
local running = false
local since, startedAt = 0, 0
local rest = 0
local gone, total = 0, 0

local function now(): number
	return workspace:GetServerTimeNow()
end

function Director:Init(services)
	S = services
end

function Director:Start()
	S.Combat.Eliminated:Connect(function()
		if running then
			gone += 1
		end
	end)
end

local function turn(mood: string)
	Director.Mood = mood
	since = now()
	if mood == "Calm" then
		rest = rng:NextNumber(Config.Director.Rest[1], Config.Director.Rest[2])
	end
end

function Director:Begin()
	table.clear(tension)
	table.clear(flat)
	table.clear(attention)
	running = true
	gone, total = 0, #S.Actors:Alive()
	Director.Tension = 0
	startedAt = now()
	turn("Calm")
end

function Director:End()
	running = false
	table.clear(tension)
	table.clear(flat)
	table.clear(attention)
	Director.Tension = 0
end

-- The people it does this for. With nobody but bots about, any of them will do.
local function audience()
	local people, everybody = {}, S.Actors:Alive()
	for _, actor in everybody do
		if not actor.isBot then
			table.insert(people, actor)
		end
	end
	return if #people > 0 then people else everybody
end

-- Have as many gone as should have by now? Then nobody else needs to for a while.
function Director:Ahead(): boolean
	if not running or total < 3 then
		return false
	end
	local along = math.clamp((now() - startedAt) / Config.Phase.Hunt, 0, 1)
	return S.Round.Phase == "Hunt" and gone >= 1 + (total - 2) * along ^ 1.15
end

-- The same moments the clients work out for themselves (Controllers/House).
function Director:Raining(): boolean
	if not running or S.Round.Phase ~= "Hunt" then
		return false
	end
	local along = now() - (S.Round.EndsAt - Config.Phase.Hunt)
	for _, share in Config.Rain.At do
		local start = share * Config.Phase.Hunt
		if along >= start and along < start + Config.Rain.Time then
			return true
		end
	end
	return false
end

--[[
	Lightning is coming, and somebody ought to be standing in it. Somewhere the Listener could walk to that a person can see
	from where they are, never nearer than 20 studs, or nil. It is a place in a corridor, not a person, and it is deaf in the rain.
]]
function Director:Stage(): Vector3?
	if not running or S.Round.Phase ~= "Hunt" then
		return nil
	end
	local along, due = now() - (S.Round.EndsAt - Config.Phase.Hunt), false
	for _, share in Config.Rain.At do
		local left = share * Config.Phase.Hunt - along
		due = due or (left > 3 and left < 18)
	end
	local people = audience()
	if not due or #people == 0 then
		return nil
	end
	local someone = people[rng:NextInteger(1, #people)]
	local best, bestScore
	for _, node in S.Map.Data.nodes do
		local away = (node + ROOT - someone.pos).Magnitude
		if away > 20 and away < 40 and math.abs(node.Y + ROOT.Y - someone.pos.Y) < 3 and S.Map:Sees(node + ROOT, someone.pos) then
			local score = rng:NextNumber()
			if not best or score > bestScore then
				best, bestScore = node, score
			end
		end
	end
	return best
end

-- How well it hears, in the current mood and weather.
function Director:Ears(): number
	local ears = if running and Director.Mood == "Calm" then 0.75 else 1
	return if Director:Raining() then ears * Config.Rain.Drowns else ears
end

-- Somewhere for the Listener to take its walk, or nil when any place will do. Never closer than earshot, never exact.
function Director:Where(): Vector3?
	if not running then
		return nil
	end
	local people = audience()
	if #people == 0 then
		return nil
	end
	-- Whoever has had the longest dull stretch. Ties are broken by chance, never by who joined first.
	local time = now()
	local someone, dullest = nil, -1
	for _, actor in people do
		local dull = time - (flat[actor] or startedAt) + rng:NextNumber()
		if dull > dullest then
			someone, dullest = actor, dull
		end
	end
	-- One person's peak must not send everybody else to sleep: in a calm spell it leaves those it frightened, not the building.
	local patience = if Director.Mood == "Calm" then Config.Director.Flat * 1.5 else Config.Director.Flat
	local visit = dullest >= patience and (Director.Mood ~= "Calm" or #people > 1)
	if not visit and Director.Mood ~= "Calm" then
		return nil
	end
	local best, bestScore
	for _ = 1, 14 do
		local spot = S.Map.Nav:RandomPoint(rng)
		local nearest, shaken = math.huge, math.huge
		for _, actor in people do
			local away = (spot - actor.pos + ROOT).Magnitude
			nearest = math.min(nearest, away)
			if (tension[actor] or 0) > 0.3 then
				shaken = math.min(shaken, away)
			end
		end
		local score
		if visit then
			-- Past them, close enough to be heard going by.
			score = -math.abs((spot - someone.pos + ROOT).Magnitude - rng:NextNumber(24, 40))
			if nearest < 18 then
				score -= 60
			end
			if Director.Mood == "Calm" then
				score += math.min(shaken, 60)
			end
		else
			score = math.min(nearest, 90)
		end
		if not best or score > bestScore then
			best, bestScore = spot, score
		end
	end
	return best
end

-- A leaning towards whoever it has spent the least time on, so that eight people share it. Bots only get what is left.
function Director:Interest(actor): number
	if not running or actor.isBot then
		return 1
	end
	local people, total = audience(), 0
	for _, other in people do
		total += attention[other] or 0
	end
	local fair = total / math.max(1, #people)
	return math.clamp(1.15 * (fair + 6) / ((attention[actor] or 0) + 6), 0.6, 1.6)
end

function Director:Step(dt: number)
	if not running or not S.Round.Live then
		return
	end
	local time = now()
	local monster = S.Listener
	local most = 0
	for _, actor in audience() do
		local felt = 0
		if monster.State ~= "Asleep" and monster.State ~= "Gone" then
			local distance = (monster.Pos - actor.pos).Magnitude
			felt = math.clamp(1.15 - distance / AUDIBLE, 0, 1) * (WEIGHT[monster.State] or 0.5)
		end
		local level = tension[actor] or 0
		level = if felt > level then level + (felt - level) * math.min(1, dt * 1.2) else math.max(felt, level - dt * 0.055)
		tension[actor] = level
		if level > 0.3 or not flat[actor] then
			flat[actor] = time
		end
		most = math.max(most, level)
	end
	Director.Tension = most
	local subject = monster:Subject()
	if subject then
		attention[subject] = (attention[subject] or 0) + dt
	end

	local mood, age = Director.Mood, time - since
	if S.Round.Phase ~= "Hunt" then
		return
	elseif mood == "Calm" and age > rest then
		turn("Build")
	elseif mood == "Build" and most > 0.75 then
		turn("Peak")
	elseif mood == "Peak" and (age > Config.Director.Peak or most < 0.45) then
		turn("Calm")
	end
end

return Director
