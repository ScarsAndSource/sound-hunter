--!nonstrict
-- Turns a finished round into coins, xp, challenge progress, badges and a results sheet.
local BadgeService = game:GetService("BadgeService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Challenges = require(Shared.Challenges)
local Config = require(Shared.Config)
local Cosmetics = require(Shared.Cosmetics)
local Net = require(Shared.Net)
local Progression = require(Shared.Progression)

local CLOSE = Config.Replay.NearMissMax / 2 -- a miss this near is worth coins

local Rewards = {}

local S
local bottles = {} -- [actor] = thrown bottles that landed this round
local pending = {} -- [player] = { results, toasts }

local IDLE_DISTANCE = 15 -- studs. Less than this and no other action all round means nobody was at the keyboard

local ORDINAL = { "Last one standing", "Second to go home", "Third to go home" }

function Rewards:Init(services)
	S = services
end

function Rewards:Start()
	S.Round.Started:Connect(function()
		table.clear(bottles)
	end)
	S.Noise.Made:Connect(function(spec)
		if spec.kind == Config.Noise.Bottle and spec.actor then
			bottles[spec.actor] = (bottles[spec.actor] or 0) + 1
		end
	end)
	S.Actors.Removed:Connect(function(actor)
		bottles[actor] = nil
		if actor.player then
			pending[actor.player] = nil
		end
	end)
end

local function today(): number
	return Challenges.DayIndex(workspace:GetServerTimeNow())
end

local function roll(profile)
	local day = today()
	if profile.daily.day ~= day then
		profile.daily = { day = day, progress = {}, done = {} }
	end
	return Challenges.ForDay(day), profile.daily
end

function Rewards:Daily(profile)
	local list, daily = roll(profile)
	local result = {}
	for _, entry in list do
		table.insert(result, {
			id = entry.id,
			text = entry.text,
			goal = entry.goal,
			progress = math.min(entry.goal, math.floor(daily.progress[entry.id] or 0)),
			done = daily.done[entry.id] == true,
			coins = entry.coins,
		})
	end
	return result
end

-- Every number a challenge can ask for, for one actor and one finished round.
-- context: { winner, startedAt, endedAt, silenceAt, overtime, map }
function Rewards.Metrics(actor, context)
	local stats = actor.stats or {}
	local won = actor == context.winner
	local ended = if won then context.endedAt else (context.diedAt and context.diedAt[actor]) or actor.diedAt or context.endedAt
	local placement = actor.placement or math.huge
	local elims = actor.elims or 0
	local claps = stats.claps or 0
	local closest = stats.closest
	local function flag(condition)
		return if condition then 1 else 0
	end
	return {
		rounds = 1,
		wins = flag(won),
		winNoSprint = flag(won and not stats.sprinted),
		winNoElim = flag(won and elims == 0),
		winNoItem = flag(won and (stats.itemsUsed or 0) == 0),
		podium = flag(placement <= 3),
		podiumNoClap = flag(placement <= 3 and claps == 0),
		elims = elims,
		doubleElim = flag(elims >= 2),
		claps = claps,
		items = stats.itemsUsed or 0,
		bottles = bottles[actor] or 0,
		lured = stats.luredElims or 0,
		nearMiss = flag(closest ~= nil and closest <= 6),
		silence = flag(context.silenceAt ~= nil and (won or ended > context.silenceAt)),
		seconds = math.max(0, math.floor(ended - math.max(context.startedAt, actor.spawnedAt or 0))), -- not from the start, for somebody who came in late
		fakes = S.Ghosts:FakesUsed(actor),
		predicted = flag(S.Ghosts.Results[actor] == true),
	}
end

function Rewards.Idle(actor): boolean
	local stats = actor.stats
	return actor.elims == 0
		and stats.distance < IDLE_DISTANCE
		and stats.claps == 0
		and stats.throws == 0
		and stats.itemsUsed == 0
		and S.Ghosts.Results[actor] == nil
		and S.Ghosts:FakesUsed(actor) == 0
end

local function nameOf(id: string): string
	local entry = Cosmetics.Get(id)
	return if entry then entry.name else id
end

-- Hands over a tier reward or a level unlock. Returns coins granted and a readable name.
local function hand(profile, reward): (number, string?)
	if type(reward) == "number" then
		profile.coins += reward
		return reward, reward .. " coins"
	elseif type(reward) == "string" and not profile.owned[reward] then
		profile.owned[reward] = true
		return 0, nameOf(reward)
	end
	return 0, nil
end

-- Pays every season tier the profile has reached and not been paid for. Safe to call at any time.
function Rewards:ClaimSeason(profile): { string }
	local season = profile.season
	local tier = Progression.Tier(season.xp)
	local names = {}
	local function claim(from: number, track: string)
		for index = from + 1, tier do
			local _, name = hand(profile, Progression.Season.tiers[index][track])
			if name then
				table.insert(names, name)
			end
		end
	end
	claim(season.claimed, "free")
	season.claimed = math.max(season.claimed, tier)
	if season.premium then
		claim(season.premiumClaimed, "premium")
		season.premiumClaimed = math.max(season.premiumClaimed, tier)
	end
	return names
end

-- Adds xp and coins, then everything they unlock. Returns whether a level was gained, and toasts.
local function grant(profile, coins: number, xp: number)
	local toasts = {}
	local before = Progression.Level(profile.xp)
	profile.coins += coins
	profile.xp += xp
	profile.season.xp += xp
	local after = Progression.Level(profile.xp)
	if after > before then
		local names = {}
		for _, entry in Cosmetics.List do
			if entry.level and entry.level <= after and not profile.owned[entry.id] then
				profile.owned[entry.id] = true
				table.insert(names, entry.name)
			end
		end
		table.insert(toasts, {
			kind = "Level",
			title = "Level " .. after,
			body = if #names > 0 then "Now yours: " .. table.concat(names, ", ") .. "." else "Nothing to show for it but the number.",
		})
	end
	local season = Rewards:ClaimSeason(profile)
	if #season > 0 then
		table.insert(toasts, {
			kind = "Season",
			title = ("%s, tier %d"):format(Progression.Season.name, Progression.Tier(profile.season.xp)),
			body = table.concat(season, ", ") .. ".",
		})
	end
	return after > before, toasts
end

local function award(player: Player, profile, id: string, earned: { string })
	if profile.badges[id] then
		return
	end
	profile.badges[id] = true
	table.insert(earned, id)
	local badgeId = Progression.BadgeIds[id] or 0
	if badgeId ~= 0 then
		task.spawn(function()
			pcall(BadgeService.AwardBadge, BadgeService, player.UserId, badgeId)
		end)
	end
end

local function clock(seconds: number): string
	return ("%d:%02d"):format(seconds // 60, seconds % 60)
end

local function settle(actor, context)
	local player = actor.player
	local profile = S.Data:Get(player)
	if not profile then
		return
	end
	local metrics = Rewards.Metrics(actor, context)
	if Rewards.Idle(actor) then
		pending[player] = {
			toasts = { { kind = "Error", title = "Present, not participating", body = "You did not move all round, so nothing was marked." } },
			results = {
				winner = context.winner and context.winner.id,
				winnerName = if context.winner then context.winner.name else "Nobody",
				winnerColour = if context.winner then context.winner.colour else 0,
				placement = actor.placement,
				total = context.total,
				elims = 0,
				coins = 0,
				xp = 0,
				lines = {},
				survived = metrics.seconds,
				level = Progression.Level(profile.xp),
				levelled = false,
				badges = {},
			},
		}
		return
	end
	local reward = Config.Reward
	local lines = {}
	local coins, xp = 0, 0
	local function line(label: string, lineCoins: number, lineXp: number)
		if lineCoins > 0 or lineXp > 0 then
			coins += lineCoins
			xp += lineXp
			table.insert(lines, { label = label, coins = lineCoins, xp = lineXp })
		end
	end

	local won = metrics.wins == 1
	line("Turned up", reward.Play, reward.XpPlay)
	if won then
		line("Won", reward.Win, reward.XpWin)
	end
	line(ORDINAL[actor.placement] or "", reward.Placement[actor.placement] or 0, 0)
	line(
		if metrics.elims == 1 then "Removed one person" else ("Removed %d people"):format(metrics.elims),
		metrics.elims * reward.Elim,
		metrics.elims * reward.XpElim
	)
	line("Blamed on somebody else", metrics.lured * reward.LuredElim, 0)
	local closest = actor.stats and actor.stats.closest
	if closest and closest <= CLOSE then
		line(("%.1f studs from trouble"):format(closest), reward.NearMiss, 0)
	end
	line("Lasted " .. clock(metrics.seconds), 0, math.floor(metrics.seconds / 60 * reward.XpPerMinute))
	local predicted = S.Ghosts.Results[actor]
	if predicted then
		line("Called it", Config.Ghost.PredictReward, 0)
	end

	local stats = profile.stats
	stats.rounds += 1
	stats.elims += metrics.elims
	stats.streak = if won then stats.streak + 1 else 0
	stats.bestStreak = math.max(stats.bestStreak, stats.streak)
	if won then
		stats.wins += 1
		S.Boards:Submit(player, stats.wins)
	end
	if closest and (not stats.closest or closest < stats.closest) then
		stats.closest = closest
	end
	local map = profile.maps[context.map] or { rounds = 0, wins = 0 }
	map.rounds += 1
	map.wins += metrics.wins
	profile.maps[context.map] = map

	local toasts = {}
	local list, daily = roll(profile)
	for _, entry in list do
		if not daily.done[entry.id] then
			local progress = (daily.progress[entry.id] or 0) + (metrics[entry.stat] or 0)
			daily.progress[entry.id] = math.min(progress, entry.goal)
			if progress >= entry.goal then
				daily.done[entry.id] = true
				line("Detention served", entry.coins, 0)
				table.insert(toasts, { kind = "Daily", title = "Detention served", body = entry.text })
			end
		end
	end

	local badges = {}
	award(player, profile, "Present", badges)
	if won then
		award(player, profile, "LastBell", badges)
		if metrics.winNoSprint == 1 then
			award(player, profile, "NoRunning", badges)
		end
		if stats.streak >= 3 then
			award(player, profile, "Attendance", badges)
		end
		if context.overtime then
			award(player, profile, "KeptBehind", badges)
		end
	end
	if metrics.elims >= 3 then
		award(player, profile, "RollCall", badges)
	end
	if metrics.lured > 0 then
		award(player, profile, "Blameless", badges)
	end
	if closest and closest <= 1 then
		award(player, profile, "BreathHeld", badges)
	end
	if context.map == "School" then
		if map.wins >= 10 then
			award(player, profile, "SchoolKeys", badges)
		end
		if map.rounds >= 50 then
			award(player, profile, "SchoolYear", badges)
		end
	end

	local levelled, unlocks = grant(profile, coins, xp)
	for _, toast in unlocks do
		table.insert(toasts, toast)
	end

	pending[player] = {
		toasts = toasts,
		results = {
			winner = context.winner and context.winner.id,
			winnerName = if context.winner then context.winner.name else "Nobody",
			winnerColour = if context.winner then context.winner.colour else 0,
			placement = actor.placement,
			total = context.total,
			elims = metrics.elims,
			coins = coins,
			xp = xp,
			lines = lines,
			nearMiss = closest,
			survived = metrics.seconds,
			level = Progression.Level(profile.xp),
			levelled = levelled,
			badges = badges,
			predicted = predicted,
		},
	}
end

-- Called by Round the moment a round is decided, so a crash during the replay costs nobody their coins.
-- `actors` are the people who were there from the drop to the end. Leavers and late arrivals are not among them.
function Rewards:Settle(actors, context)
	table.clear(pending)
	local present = {}
	for _, actor in actors do
		present[actor] = true
		if actor.player then
			local ok, message = xpcall(settle, debug.traceback, actor, context)
			if not ok then
				warn("[Rewards] " .. tostring(message))
			end
		end
	end
	-- Late arrivals only watched, but a correct bet is still a correct bet.
	for actor, right in S.Ghosts.Results do
		local profile = right and actor.player and not present[actor] and S.Data:Get(actor.player)
		if profile then
			profile.coins += Config.Ghost.PredictReward
			pending[actor.player] = {
				toasts = { { kind = "Coins", title = "Called it", body = ("+%d coins for watching closely."):format(Config.Ghost.PredictReward) } },
			}
		end
	end
end

-- Sends what Settle worked out, once the replay is over.
function Rewards:Deliver()
	for player, entry in pending do
		if entry.results then
			Net.Send(player, "Results", entry.results)
		end
		for _, toast in entry.toasts do
			Net.Send(player, "Toast", toast)
		end
		S.Data:Push(player)
	end
	table.clear(pending)
end

function Rewards:FinishTutorial(player: Player)
	local profile = S.Data:Get(player)
	if not profile or profile.tutorialDone then
		return
	end
	profile.tutorialDone = true
	local earned = {}
	award(player, profile, "Induction", earned)
	S.Data:Push(player)
end

return Rewards
