--!nonstrict
-- Runs the real server services with invented players. Remotes are recorded instead of sent.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Folder = game:GetService("ServerScriptService"):WaitForChild("Server"):WaitForChild("Services")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Progression = require(Shared.Progression)

local ORDER = {
	"Rules", "Map", "Actors", "Noise", "Movement", "Combat", "Items", "Hazards", "Listener", "Director", "Zone",
	"Ghosts", "Bots", "Replay", "Data", "Rewards", "Shop", "Boards", "Round",
}

local sent = {} -- { player | "all", name, value }
local S
local profiles = {}
local players = {}
local people = {}
local nextUser = 100
local realBegin

local function boot()
	if S then
		return S
	end
	Net.Send = function(player, name, value)
		table.insert(sent, { player = player, name = name, value = value })
	end
	Net.Broadcast = function(name, value)
		table.insert(sent, { player = "all", name = name, value = value })
	end
	S = {}
	for _, name in ORDER do
		S[name] = require(Folder[name])
	end
	S.Data.Get = function(_, player)
		return profiles[player]
	end
	S.Actors.FromPlayer = function(_, player)
		return players[player]
	end
	for _, name in ORDER do
		if S[name].Init then
			S[name]:Init(S)
		end
	end
	for _, name in ORDER do
		if S[name].Start and name ~= "Data" and name ~= "Boards" then
			S[name]:Start()
		end
	end
	S.Rules.Override = "None"
	-- The test machine has a player of its own, who is not part of this.
	task.wait(0.1)
	for _, actor in S.Actors:All() do
		S.Actors:Remove(actor)
	end
	realBegin = S.Bots.Begin
	return S
end

local function step()
	for _, name in ORDER do
		if S[name].Step and name ~= "Data" then
			S[name]:Step(0.05)
		end
	end
	task.wait(0.05)
end

local function runUntil(limit, condition)
	local start = workspace:GetServerTimeNow()
	while not condition() do
		if workspace:GetServerTimeNow() - start > limit then
			return false
		end
		step()
	end
	return true
end

local function phase(name)
	return function()
		return S.Round.Phase == name
	end
end

local function person()
	nextUser += 1
	local player = { UserId = nextUser, DisplayName = "Person" .. nextUser, Parent = game:GetService("Players") }
	local actor = S.Actors:AddBot()
	actor.isBot = false
	actor.player = player
	actor.name = player.DisplayName
	actor.userId = nextUser
	players[player] = actor
	profiles[player] = S.Data.Reconcile(nil)
	table.insert(people, actor)
	S.Round:Ready(player)
	return actor, player
end

local function clear()
	for _, actor in people do
		S.Actors:Remove(actor)
	end
	table.clear(people)
	step()
	step()
	table.clear(sent)
	expectEq(S.Round.Phase, "Waiting")
	expectEq(#S.Actors:All(), 0, "no bots without people")
end

local function messages(name, player)
	local list = {}
	for _, message in sent do
		if message.name == name and (player == nil or message.player == player) then
			table.insert(list, message.value)
		end
	end
	return list
end

local function kill(actor, by, cause)
	return S.Combat:Eliminate(actor, by, cause or "Strike")
end


return {
	["one person gets bots, a round, a replay and results"] = function()
		boot()
		clear()
		local me, player = person()
		step()
		expectEq(S.Round.Phase, "Lobby")
		expectEq(#S.Actors:All(), Config.Players.BotFillTo)
		S.Bots.Begin = function() end
		expect(runUntil(30, phase("Drop")), "drop")
		expect(not S.Round.Live, "nothing is live during the drop")
		expectEq(#S.Actors:Alive(), Config.Players.BotFillTo)
		for i, a in S.Actors:Alive() do
			for j, b in S.Actors:Alive() do
				expect(i == j or (a.pos - b.pos).Magnitude > 12, "spawns are apart")
			end
		end
		expect(runUntil(10, phase("Hunt")), "hunt")
		expect(S.Round.Live, "live")
		runUntil(3, function() return false end)
		for _, actor in S.Actors:Alive() do
			if actor ~= me then
				kill(actor, me)
			end
		end
		expect(runUntil(5, phase("Replay")), "replay")
		expectEq(me.placement, 1)
		local clip = messages("Replay", player)[1].finalKill
		expect(clip, "final kill")
		expectEq(clip.b, me.id)
		expect(clip.focus < clip.duration and clip.duration - clip.focus < 1.6, "ends just after the kill")
		expectEq(#messages("Results"), 0, "results wait for the replay")
		expect(runUntil(20, phase("Results")), "results")
		local result = messages("Results", player)[1]
		expectEq(result.winner, me.id)
		expectEq(result.placement, 1)
		expectEq(result.elims, Config.Players.BotFillTo - 1)
		expect(result.levelled, "enough xp for level two")
		local coins, xp = 0, 0
		for _, line in result.lines do
			coins += line.coins
			xp += line.xp
		end
		expectEq(coins, result.coins)
		expectEq(xp, result.xp)
		expect(result.coins >= Config.Reward.Win + Config.Reward.Play, "paid")
		expect(table.find(result.badges, "LastBell"), "badge")
		expectEq(profiles[player].stats.wins, 1)
		S.Round:Rematch(player)
		expectEq(S.Round:State().rematch, 1, "the vote is counted and shown")
		expect(runUntil(20, phase("Lobby")), "round again")
		expect(S.Round.EndsAt - workspace:GetServerTimeNow() <= Config.Phase.LobbyRematch + 0.1, "short lobby")
		expectEq(me.state, "Lobby")
		S.Bots.Begin = realBegin
		clear()
	end,

	["late arrivals watch, and the tutorial keeps people out"] = function()
		boot()
		S.Bots.Begin = function() end
		clear()
		person()
		expect(runUntil(40, phase("Hunt")), "hunt")
		S.Round.StartedAt -= Config.Players.LateJoin + 1 -- too late for a bot to give up its place
		local late, latePlayer = person()
		expectEq(late.state, "Ghost")
		step()
		local round = S.Round:State()
		expectEq(round.total, Config.Players.BotFillTo)
		expectEq(#round.roster, Config.Players.BotFillTo + 1)
		S.Round:EnterTutorial(latePlayer)
		expectEq(late.state, "Tutorial")
		S.Round:EnterTutorial(people[1].player)
		expectEq(people[1].state, "Alive", "nobody escapes a round through the tutorial")
		S.Round:LeaveTutorial(latePlayer)
		expectEq(late.state, "Ghost")
		S.Bots.Begin = realBegin
		clear()
	end,

	["M17 the replay shows the Listener where it was, whatever it was doing"] = function()
		boot()
		S.Bots.Begin = function() end
		clear()
		person()
		expect(runUntil(40, phase("Hunt")), "hunt")
		local listenerStep = S.Listener.Step
		S.Listener.Step = function() end
		local victim = people[1]
		for _, state in { "Loom", "Check", "Follow" } do
			S.Listener.State = state
			S.Listener.Pos = victim.pos + Vector3.new(3, 0, 0)
			for _ = 1, 10 do
				step()
			end
		end
		S.Combat:Eliminate(victim, nil, "Listener")
		for _ = 1, 10 do
			step()
		end
		local clip = S.Replay:Stop().finalKill
		S.Listener.Step = listenerStep
		expect(clip, "no clip")
		local closest = math.huge
		for _, frame in clip.frames do
			for _, entry in frame.e do
				if entry.id == 255 then
					closest = math.min(closest, (entry.pos - victim.pos).Magnitude)
				end
			end
		end
		expect(closest < 3.5, "it was drawn " .. closest .. " studs away")
		S.Bots.Begin = realBegin
		clear()
	end,

	["everybody leaving mid-round goes back to waiting"] = function()
		boot()
		S.Bots.Begin = function() end
		clear()
		person()
		expect(runUntil(40, phase("Hunt")), "hunt")
		S.Bots.Begin = realBegin
		clear()
		expect(not S.Round.Live, "not live")
	end,

	["a broken subsystem does not stop the clock"] = function()
		boot()
		S.Bots.Begin = function() end
		clear()
		person()
		local items = S.Items.Begin
		S.Items.Begin = function()
			error("deliberate")
		end
		expect(runUntil(40, phase("Hunt")), "hunt")
		S.Items.Begin = items
		S.Bots.Begin = realBegin
		clear()
	end,

	["ghosts: two fakes shaped like real steps, one bet"] = function()
		boot()
		S.Bots.Begin = function() end
		clear()
		local me, player = person()
		local other = person()
		expect(runUntil(40, phase("Hunt")), "hunt")
		expect(not S.Ghosts:Fake(me, me.pos), "the living cannot")
		kill(me, other)
		local heard
		local connection = S.Noise.Made:Connect(function(spec)
			heard = spec
		end)
		expect(S.Ghosts:Fake(me, Vector3.new(1e4, 500, -1e4)), "first")
		connection:Disconnect()
		expectEq(heard.kind, Config.Noise.Step)
		expectNear(heard.radius, S.Movement:StepRadius(2, heard.surface), 1e-3)
		expect(S.Map:InBounds(heard.pos), "inside the school")
		expectNear(heard.pos.Y, S.Map:FloorAt(heard.pos), 0.01)
		expect(not S.Ghosts:Fake(me, heard.pos), "cooldown")
		runUntil(Config.Ghost.FakeCooldown + 0.1, function() return false end)
		expect(S.Ghosts:Fake(me, heard.pos), "second")
		runUntil(Config.Ghost.FakeCooldown + 0.1, function() return false end)
		expect(not S.Ghosts:Fake(me, heard.pos), "no third")
		expect(not S.Ghosts:Predict(me, me.id), "not the dead")
		expect(S.Ghosts:Predict(me, other.id), "bet")
		expect(not S.Ghosts:Predict(me, other.id), "once")
		for _, actor in S.Actors:Alive() do
			if actor ~= other then
				kill(actor, other)
			end
		end
		expect(runUntil(25, phase("Results")), "results")
		local result = messages("Results", player)[1]
		expectEq(result.predicted, true)
		expectEq(result.placement, Config.Players.BotFillTo)
		S.Bots.Begin = realBegin
		clear()
	end,

	["replay keeps the closest miss between people"] = function()
		boot()
		S.Bots.Begin = function() end
		clear()
		local me = person()
		local other = person()
		expect(runUntil(40, phase("Hunt")), "hunt")
		runUntil(5, function() return false end)
		local home = other.pos
		other.pos = me.pos + Vector3.new(3.4, 0, 0)
		runUntil(0.3, function() return false end)
		other.pos = home
		runUntil(4, function() return false end)
		expectNear(me.stats.closest, 1, 0.02)
		for _, actor in S.Actors:Alive() do
			if actor ~= me then
				kill(actor, me)
			end
		end
		expect(runUntil(5, phase("Replay")), "replay")
		local clip = messages("Replay", me.player)[1].nearMiss
		expect(clip, "near miss")
		expectNear(clip.distance, 1, 0.02)
		expect((clip.a == me.id and clip.b == other.id) or (clip.a == other.id and clip.b == me.id), "the right two")
		expect(clip.duration <= Config.Replay.Length + 0.1 and #clip.frames > 40, "frames")
		-- Same byte estimate the service budgets with.
		local bytes = 0
		for _, frame in clip.frames do
			bytes += 24 + #frame.e * 64
		end
		expect(bytes < 30000, "small enough to send")
		S.Bots.Begin = realBegin
		clear()
	end,

	["bots only hear what is in earshot"] = function()
		boot()
		clear()
		person()
		expect(runUntil(40, phase("Hunt")), "hunt")
		local bot
		for _, actor in S.Actors:Alive() do
			bot = if actor.isBot then actor else bot
		end
		local brain = S.Bots:Brain(bot)
		brain.pending = nil
		local floor = bot.pos - Vector3.new(0, 3, 0)
		S.Noise.Made:Fire({ kind = 1, pos = floor + Vector3.new(30, 0, 0), radius = 24, colour = 99 }, workspace:GetServerTimeNow())
		expectEq(brain.pending, nil, "too far")
		S.Noise.Made:Fire({ kind = 1, pos = floor + Vector3.new(20, 0, 0), radius = 24, colour = 99 }, workspace:GetServerTimeNow())
		expect(brain.pending, "heard")
		expect(brain.pending.at > workspace:GetServerTimeNow(), "but not reacted to yet")
		S.Bots.Begin = realBegin
		clear()
	end,

	["whole rounds with bots finish by themselves"] = function()
		boot()
		clear()
		local lengths = {}
		local hunt = Config.Phase.Hunt
		Config.Phase.Hunt = 170 -- two full-length rounds would outlast the test. tests/sim plays ten of them
		person()
		for _ = 1, 2 do
			table.clear(sent)
			expect(runUntil(60, phase("Hunt")), "hunt")
			local from = workspace:GetServerTimeNow()
			local count = #S.Actors:Alive()
			local moved = {}
			for _, actor in S.Actors:Alive() do
				moved[actor] = actor.pos
			end
			expect(runUntil(Config.Phase.Hunt + 80, function() return not S.Round.Live end), "ends")
			table.insert(lengths, math.floor(workspace:GetServerTimeNow() - from))
			local causes = {}
			for _, elim in messages("Elim") do
				table.insert(causes, elim.cause)
			end
			print("round", lengths[#lengths], "s", count, "actors", table.concat(causes, " "))
			local places = {}
			for actor in moved do
				expect(actor.placement and not places[actor.placement], "one place each")
				places[actor.placement] = true
				if actor.isBot then
					expect(actor.stats.distance > 20, actor.name .. " moved " .. actor.stats.distance)
				end
			end
			expect(places[1], "somebody won")
		end
		expect(runUntil(20, phase("Results")), "results")
		expectEq(profiles[people[1].player].coins, 0, "standing still all round pays nothing")
		clear()
		Config.Phase.Hunt = hunt
	end,

	["shop sells only what can be bought and worn"] = function()
		boot()
		S.Bots.Begin = realBegin
		clear()
		local _, player = person()
		local profile = profiles[player]
		expect(not S.Shop:Buy(player, "Orchid"), "broke")
		profile.coins = 350
		expect(not S.Shop:Equip(player, "Colour", "Orchid"), "not owned")
		expect(S.Shop:Buy(player, "Orchid"), "bought")
		expectEq(profile.coins, 50)
		expect(not S.Shop:Buy(player, "Orchid"), "once")
		expect(not S.Shop:Buy(player, "Prefect"), "level items are not for sale")
		expect(not S.Shop:Equip(player, "Title", "Orchid"), "wrong slot")
		expect(S.Shop:Equip(player, "Colour", "Orchid"), "worn")
		expectEq(profile.equipped.Colour, "Orchid")
		clear()
	end,

	["a repeated receipt pays once, and only counts once saved"] = function()
		boot()
		clear()
		local _, player = person()
		local Players = game:GetService("Players")
		local canSave, save, coins = S.Data.CanSave, S.Data.Save, Config.Products.Coins500
		local saved = false
		S.Data.CanSave = function()
			return true
		end
		S.Data.Save = function()
			return saved
		end
		S.Shop.FindPlayer = function(userId)
			return if userId == player.UserId then player else Players:GetPlayerByUserId(userId)
		end
		Config.Products.Coins500 = 77
		local receipt = { PlayerId = player.UserId, ProductId = 77, PurchaseId = "abc" }
		expectEq(S.Shop.ProcessReceipt(receipt), Enum.ProductPurchaseDecision.NotProcessedYet)
		saved = true
		expectEq(S.Shop.ProcessReceipt(receipt), Enum.ProductPurchaseDecision.PurchaseGranted)
		expectEq(S.Shop.ProcessReceipt(receipt), Enum.ProductPurchaseDecision.PurchaseGranted)
		expectEq(profiles[player].coins, 500)
		S.Data.CanSave, S.Data.Save, Config.Products.Coins500 = canSave, save, coins
		clear()
	end,

	["a season pass bought late pays its back tiers once"] = function()
		boot()
		local profile = S.Data.Reconcile(nil)
		profile.season.xp = Progression.Season.xpPerTier * 3
		S.Rewards:ClaimSeason(profile)
		expect(profile.owned.Fern and not profile.owned.Benefactor, "free track only")
		profile.season.premium = true
		S.Rewards:ClaimSeason(profile)
		expect(profile.owned.Benefactor, "back paid")
		local coins = profile.coins
		S.Rewards:ClaimSeason(profile)
		expectEq(profile.coins, coins)
	end,

	["reconcile repairs damage and keeps what is there"] = function()
		boot()
		local profile = S.Data.Reconcile({ coins = 70, owned = { Orchid = true }, equipped = { Colour = "Orchid", Title = "Bursar" }, stats = "?", extra = 1 })
		expectEq(profile.coins, 70)
		expectEq(profile.extra, 1)
		expectEq(profile.equipped.Colour, "Orchid")
		expectEq(profile.equipped.Title, "NewStarter", "cannot wear what is not owned")
		expectEq(profile.stats.rounds, 0)
		profile.season.id = "S0"
		profile.season.xp = 99
		expectEq(S.Data.Reconcile(profile).season.xp, 0)
	end,
}
