--!nonstrict
-- The clock everything else follows: Waiting, Lobby, Drop, Hunt, Silence, Overtime, Replay, Results, and round again.
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Progression = require(Shared.Progression)
local Signal = require(Shared.Signal)

local OUTRO = 1.3 -- the last elimination is allowed to ring out before the round stops
local HURRY = 20 -- once only bots are left alive, the hunt lasts at most this much longer

local SINGLE_CLIP = 0.65 -- share of the replay phase when there is only one clip to show

local Round = {
	Phase = "Waiting",
	Live = false,
	EndsAt = 0,
	Number = 0,
	StartedAt = 0,
	SilenceAt = nil,
	Started = Signal.new(),
	Ended = Signal.new(), -- (winner or nil)
}

local LIVE = { Hunt = true, Silence = true, Overtime = true }

local S
local ready = {} -- [player] = true once their client has loaded
local votes = {} -- [player] = true: wants a rematch
local quick = false -- the next lobby is a short one
local cast = {} -- actors in this round, in roster order
local fallen = {} -- the same actors, in the order they went out
local out = {} -- [actor] = true
local diedAt = {} -- [actor] = server time
local spent = {} -- [userId] = true: has had their life this round, so coming back is not another one
local deserted = {} -- [actor] = true: left for the tutorial, so no pay
local closing -- { at, winner, overtime } while the last elimination rings out
local dirty = false

local function now(): number
	return workspace:GetServerTimeNow()
end

-- One subsystem failing must never stop the clock.
local function guard(label: string, fn, ...)
	local ok, result = xpcall(fn, debug.traceback, ...)
	if ok then
		return result
	end
	warn(("[Round] %s: %s"):format(label, tostring(result)))
	return nil
end

local function call(name: string, method: string, ...)
	local service = S[name]
	return guard(name .. ":" .. method, service[method], service, ...)
end

-- People who can be put in a round: loaded, and not in the tutorial.
local function humans()
	local list = {}
	for _, actor in S.Actors:All() do
		if actor.player and ready[actor.player] and actor.state ~= "Tutorial" then
			table.insert(list, actor)
		end
	end
	return list
end

local function bots()
	local list = {}
	for _, actor in S.Actors:All() do
		if actor.isBot then
			table.insert(list, actor)
		end
	end
	return list
end

local function setPhase(phase: string, duration: number)
	Round.Phase = phase
	Round.Live = LIVE[phase] == true
	Round.EndsAt = if duration > 0 then now() + duration else 0
end

local function isPlaying(): boolean
	return Round.Phase ~= "Waiting" and Round.Phase ~= "Lobby"
end

local function entryFor(actor, alive: boolean)
	local profile = actor.player and S.Data:Get(actor.player)
	local level = if profile then (Progression.Level(profile.xp)) else actor.level or 1
	return {
		id = actor.id,
		name = actor.name,
		userId = actor.userId or 0,
		colour = actor.colour,
		isBot = actor.isBot,
		alive = alive,
		title = actor.title,
		style = actor.style,
		level = level,
	}
end

-- Everybody still here has to ask. Also run when somebody leaves, since they may have been the one holding out.
local function countVotes(): number
	local people, asked = humans(), 0
	for _, actor in people do
		if votes[actor.player] then
			asked += 1
		end
	end
	quick = #people > 0 and asked == #people
	return asked
end

function Round:State()
	local roster = {}
	local alive, total = 0, 0
	if isPlaying() then
		local listed = {}
		for _, actor in cast do
			listed[actor] = true
			total += 1
			if not out[actor] then
				alive += 1
			end
			table.insert(roster, entryFor(actor, not out[actor]))
		end
		for _, actor in humans() do
			if not listed[actor] then
				table.insert(roster, entryFor(actor, false))
			end
		end
	else
		for _, group in { humans(), bots() } do
			for _, actor in group do
				table.insert(roster, entryFor(actor, true))
			end
		end
		alive, total = #roster, #roster
	end
	return {
		phase = Round.Phase,
		endsAt = Round.EndsAt,
		modifier = S.Rules.Current.id,
		map = S.Map.Data.id,
		alive = alive,
		total = total,
		roster = roster,
		round = Round.Number,
		rematch = countVotes(),
	}
end

function Round:Broadcast()
	dirty = false
	Net.Broadcast("Round", Round:State())
end

-- Asks for one broadcast at the end of this step, however many things changed.
function Round:Touch()
	dirty = true
end

-- Somebody changed clothes.
function Round:Restyled(slot: string)
	if slot == "Colour" and not isPlaying() then
		guard("Actors:AssignColours", S.Actors.AssignColours, S.Actors)
	end
	Round:Touch()
end

local function fillBots(people: number)
	-- A server can hold more people than a round. Then there are no bots, and the extras sit out as ghosts.
	local seats = Config.Players.MaxActors
	local target = math.clamp(math.max(Config.Players.BotFillTo, Config.Players.MinActors), math.min(people, seats), seats)
	local current = bots()
	for index = #current, target - people + 1, -1 do
		if current[index] then
			S.Actors:Remove(current[index])
		end
	end
	for _ = #current + 1, target - people do
		S.Bots:Dress(S.Actors:AddBot())
	end
end

local function removeBots()
	for _, actor in bots() do
		S.Actors:Remove(actor)
	end
end

local function toWaiting()
	setPhase("Waiting", 0)
	table.clear(cast)
	table.clear(votes)
	quick = false
	guard("remove bots", removeBots)
	for _, actor in humans() do
		guard("Actors:SetState", S.Actors.SetState, S.Actors, actor, "Lobby")
	end
	Round:Broadcast()
end

local function toLobby()
	call("Rules", "Choose") -- chosen here, not at the drop, so the lobby can show it
	setPhase("Lobby", if quick then Config.Phase.LobbyRematch else Config.Phase.Lobby)
	quick = false
	table.clear(votes)
	table.clear(cast)
	guard("fill bots", fillBots, #humans())
	call("Actors", "AssignColours")
	Round:Broadcast()
	for _, group in { humans(), bots() } do
		for _, actor in group do
			call("Actors", "SetState", actor, "Lobby")
		end
	end
end

-- Repeatedly takes the spawn furthest from everything already taken. The den counts as taken.
local function pickSpawns(count: number): { CFrame }
	local free = table.clone(S.Map.Data.spawns)
	local rng = Random.new()
	local taken = {}
	local picked = {}
	if S.Map.Data.den then
		table.insert(taken, S.Map.Data.den)
	end
	table.insert(picked, table.remove(free, rng:NextInteger(1, #free)))
	table.insert(taken, picked[1].Position)
	while #picked < count do
		if #free == 0 then
			table.insert(picked, picked[(#picked % #S.Map.Data.spawns) + 1])
			continue
		end
		local bestIndex, bestDistance = 1, -1
		for index, spawn in free do
			local nearest = math.huge
			for _, position in taken do
				nearest = math.min(nearest, (spawn.Position - position).Magnitude)
			end
			if nearest > bestDistance then
				bestIndex, bestDistance = index, nearest
			end
		end
		local spawn = table.remove(free, bestIndex)
		table.insert(picked, spawn)
		table.insert(taken, spawn.Position)
	end
	-- The first pick is random and the rest are not, so who gets which must be.
	for index = #picked, 2, -1 do
		local other = rng:NextInteger(1, index)
		picked[index], picked[other] = picked[other], picked[index]
	end
	return picked
end

local function placeGhost(actor)
	local centre = S.Map.Data.circles[1] or S.Map.Data.spawns[1].Position
	S.Actors:Place(actor, CFrame.new(centre), "Ghost")
end

-- The free spawn furthest from everybody alive and from the Listener.
local function quietSpawn(): CFrame
	local best, bestDistance = S.Map.Data.spawns[1], -1
	for _, spawn in S.Map.Data.spawns do
		local nearest = if S.Listener.Pos then (S.Listener.Pos - spawn.Position).Magnitude else math.huge
		for _, actor in S.Actors:Alive() do
			nearest = math.min(nearest, (actor.pos - spawn.Position).Magnitude)
		end
		if nearest > bestDistance then
			best, bestDistance = spawn, nearest
		end
	end
	return best
end

-- With rounds this long, a stranger who arrives a minute in would watch for four. A bot gives up its place instead.
local function takeSeat(actor): boolean
	local open = Round.Phase == "Drop" or (Round.Phase == "Hunt" and now() - Round.StartedAt < Config.Players.LateJoin)
	if not open or closing or spent[actor.userId] or table.find(cast, actor) then
		return false
	end
	local seat
	for index, other in cast do
		-- The least involved one: nobody should lose a bot they were fighting to a stranger.
		if other.isBot and not out[other] and (not seat or other.elims < cast[seat].elims) then
			seat = index
		end
	end
	if not seat then
		return false
	end
	local bot = cast[seat]
	cast[seat] = actor
	deserted[actor] = nil
	call("Actors", "SetState", bot, "Ghost")
	call("Actors", "Remove", bot)
	call("Actors", "ResetForRound", actor)
	call("Actors", "Place", actor, quietSpawn(), "Alive")
	call("Replay", "Join", actor)
	return true
end

local function toDrop()
	table.clear(cast)
	table.clear(fallen)
	table.clear(out)
	table.clear(diedAt)
	table.clear(deserted)
	table.clear(spent)
	closing = nil
	Round.Number += 1
	Round.SilenceAt = nil

	local spare = {}
	for _, group in { humans(), bots() } do
		for _, actor in group do
			table.insert(if #cast < Config.Players.MaxActors then cast else spare, actor)
		end
	end
	call("Actors", "AssignColours")
	call("Ghosts", "Begin")
	setPhase("Drop", Config.Phase.Drop)
	Round:Broadcast()

	local spawns = guard("spawns", pickSpawns, #cast) or {}
	for index, actor in cast do
		call("Actors", "ResetForRound", actor)
		call("Actors", "Place", actor, spawns[index] or S.Map.Data.spawns[1], "Alive")
	end
	for _, actor in spare do
		guard("late ghost", placeGhost, actor)
	end
end

local function toHunt()
	setPhase("Hunt", Config.Phase.Hunt)
	Round.StartedAt = now()
	call("Items", "Begin")
	call("Hazards", "Begin")
	call("Listener", "Begin")
	call("Director", "Begin")
	call("Replay", "Begin")
	call("Bots", "Begin")
	Round.Started:Fire()
	Round:Broadcast()
end

local function toSilence()
	setPhase("Silence", Config.Phase.Silence)
	Round.SilenceAt = now()
	Round:Broadcast()
	call("Zone", "Begin")
end

local function toOvertime()
	setPhase("Overtime", Config.Phase.Overtime)
	Round:Broadcast()
	call("Zone", "Collapse")
end

local function stopArena()
	call("Zone", "End")
	call("Listener", "End")
	call("Director", "End")
	call("Hazards", "End")
	call("Items", "End")
	call("Bots", "End")
end

local function fall(actor)
	if out[actor] or closing or not table.find(cast, actor) then
		return
	end
	out[actor] = true
	diedAt[actor] = now()
	if actor.player then
		spent[actor.userId] = true
	end
	table.insert(fallen, actor)
	actor.placement = #cast - #fallen + 1
	Round:Touch()
end

local function survivors()
	local list = {}
	for _, actor in cast do
		if not out[actor] then
			table.insert(list, actor)
		end
	end
	return list
end

local function beginClosing()
	-- With nobody left standing, whoever fell last still outlived the rest.
	local winner = survivors()[1] or fallen[#fallen]
	if winner then
		winner.placement = 1
	end
	closing = { at = now(), winner = winner, overtime = Round.Phase == "Overtime" }
	stopArena()
end

local function toResults()
	setPhase("Results", Config.Phase.Results)
	Round:Broadcast()
	call("Rewards", "Deliver")
end

local function finish()
	local result = closing
	closing = nil
	Round.Live = false
	local replay = call("Replay", "Stop") or {}
	call("Ghosts", "Settle", result.winner)

	local present = {}
	for _, actor in cast do
		if S.Actors:Get(actor.id) == actor and not deserted[actor] then
			table.insert(present, actor)
		end
	end
	call("Rewards", "Settle", present, {
		winner = result.winner,
		startedAt = Round.StartedAt,
		endedAt = result.at,
		silenceAt = Round.SilenceAt,
		overtime = result.overtime,
		diedAt = diedAt,
		total = #cast,
		map = S.Map.Data.id,
	})
	Round.Ended:Fire(result.winner)

	if replay.finalKill or replay.nearMiss then
		for _, actor in humans() do
			Net.Send(actor.player, "Replay", replay)
		end
		local both = replay.finalKill and replay.nearMiss
		setPhase("Replay", Config.Phase.Replay * if both then 1 else SINGLE_CLIP)
		Round:Broadcast()
	else
		toResults()
	end
end

-- Everybody left. Nobody to show a replay to, and nobody to pay.
local function abandon()
	local wasRunning = Round.Live
	Round.Live = false
	closing = nil
	if wasRunning then
		stopArena()
		call("Replay", "Stop")
		Round.Ended:Fire(nil)
	end
	toWaiting()
end

-- Overtime ran out with several people still standing. The quietest record loses: fewest eliminations go first.
local function forceEnd()
	local left = survivors()
	table.sort(left, function(a, b)
		if a.elims ~= b.elims then
			return a.elims < b.elims
		elseif a.outside ~= b.outside then
			return a.outside > b.outside
		end
		return a.id < b.id
	end)
	for index = 1, #left - 1 do
		call("Combat", "Eliminate", left[index], nil, "Circle")
		fall(left[index])
	end
end

local function stepLive()
	for _, actor in cast do
		if not out[actor] and (actor.state ~= "Alive" or S.Actors:Get(actor.id) ~= actor) then
			fall(actor)
		end
	end
	if closing then
		if now() - closing.at >= OUTRO then
			finish()
		end
		return
	end
	local left = survivors()
	if #left <= 1 then
		beginClosing()
		return
	end

	local humanAlive = false
	for _, actor in left do
		humanAlive = humanAlive or not actor.isBot
	end
	if Round.Phase == "Hunt" and not humanAlive and Round.EndsAt - now() > HURRY then
		Round.EndsAt = now() + HURRY
		Round:Touch()
	end

	if now() >= Round.EndsAt then
		if Round.Phase == "Hunt" then
			toSilence()
		elseif Round.Phase == "Silence" then
			toOvertime()
		else
			forceEnd()
		end
	end
end

function Round:Init(services)
	S = services
end

function Round:Start()
	S.Combat.Eliminated:Connect(function(actor)
		if Round.Live then
			fall(actor)
		end
	end)
	S.Actors.Added:Connect(function(actor)
		-- Their client can be ready before the server has a body for them.
		if actor.player and ready[actor.player] then
			Round:Admit(actor)
		end
	end)
	S.Actors.Removed:Connect(function()
		Round:Touch()
	end)
	Players.PlayerRemoving:Connect(function(player)
		ready[player] = nil
		votes[player] = nil
	end)
end

function Round:Step()
	local people = #humans()
	if Round.Phase == "Waiting" then
		if people > 0 then
			toLobby()
		end
	elseif people == 0 then
		abandon()
	elseif Round.Phase == "Lobby" then
		guard("fill bots", fillBots, people)
		if now() >= Round.EndsAt then
			toDrop()
		end
	elseif Round.Live then
		stepLive()
	elseif now() >= Round.EndsAt then
		if Round.Phase == "Drop" then
			toHunt()
		elseif Round.Phase == "Replay" then
			toResults()
		else
			toLobby()
		end
	end
	if dirty then
		Round:Broadcast()
	end
end

-- Puts a player who has just become available where the round can use them.
function Round:Admit(actor)
	if takeSeat(actor) then
		Round:Touch()
		return
	end
	if Round.Phase == "Drop" or Round.Live then
		placeGhost(actor)
		if S.Zone.State then
			Net.Send(actor.player, "Zone", S.Zone.State)
		end
	else
		S.Actors:SetState(actor, "Lobby")
	end
	Round:Touch()
end

function Round:Ready(player: Player)
	local first = not ready[player]
	ready[player] = true
	Net.Send(player, "Round", Round:State())
	S.Data:Push(player)
	local actor = S.Actors:FromPlayer(player)
	if first and actor then
		Round:Admit(actor)
	end
end

function Round:EnterTutorial(player: Player)
	local actor = S.Actors:FromPlayer(player)
	if not actor or actor.state == "Tutorial" then
		return
	end
	-- Walking out of a round while still in it would be a free escape.
	if actor.state == "Alive" and (Round.Phase == "Drop" or Round.Live) then
		return
	end
	ready[player] = true
	deserted[actor] = true
	S.Actors:SetState(actor, "Tutorial")
	Round:Touch()
end

function Round:LeaveTutorial(player: Player)
	local actor = S.Actors:FromPlayer(player)
	if actor and actor.state == "Tutorial" then
		Round:Admit(actor)
	end
end

function Round:Rematch(player: Player)
	if Round.Phase ~= "Results" and Round.Phase ~= "Replay" then
		return
	end
	votes[player] = true
	countVotes()
	Round:Touch()
end

return Round
