--!nonstrict
-- The only place that listens to clients. Everything that arrives is assumed to be hostile, or at best confused:
-- anything malformed or too frequent is dropped without a word.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)

local Gateway = {}

local BIGGEST = 1e5
local LONGEST = 40
local SETTINGS_KEYS = 16

-- { tokens per second, most that can be saved up }. Generous enough for a queue released by a lag spike.
local LIMITS = {
	Move = { 40, 40 },
	Strike = { 3, 4 },
	Throw = { 3, 4 },
	Clap = { 4, 4 },
	UseItem = { 3, 4 },
	GhostNoise = { 1, 3 },
	Predict = { 1, 3 },
	Ready = { 0.5, 3 },
	Rematch = { 1, 3 },
	EnterTutorial = { 0.5, 3 },
	LeaveTutorial = { 0.5, 3 },
	TutorialDone = { 0.2, 2 },
	Settings = { 3, 10 },
	Equip = { 3, 8 },
	Buy = { 2, 6 },
	BuyPass = { 0.5, 2 },
	BuyCoins = { 0.5, 2 },
	Query = { 0.5, 4 },
}

-- Nobody reaches this by lagging: a minute of queued input is still only a third of it.
local FLOOD = { 400, 5000 }

local S
local buckets = {} -- [player] = { [action] = { tokens, at } }

local function spend(player: Player, action: string, limit): boolean
	local mine = buckets[player]
	if not mine then
		mine = {}
		buckets[player] = mine
	end
	local time = os.clock()
	local bucket = mine[action]
	if not bucket then
		bucket = { tokens = limit[2], at = time }
		mine[action] = bucket
	end
	bucket.tokens = math.min(limit[2], bucket.tokens + (time - bucket.at) * limit[1])
	bucket.at = time
	if bucket.tokens < 1 then
		return false
	end
	bucket.tokens -= 1
	return true
end

-- An unknown action still counts towards the flood limit.
local function allowed(player: Player, action): boolean
	if not spend(player, "Flood", FLOOD) then
		player:Kick("Too loud. Your connection sent thousands of messages at once.")
		return false
	end
	local limit = type(action) == "string" and LIMITS[action]
	return limit and spend(player, action, limit) or false
end

local function isNumber(value): boolean
	return type(value) == "number" and value == value and math.abs(value) <= BIGGEST
end

local function isVector(value): boolean
	return typeof(value) == "Vector3" and isNumber(value.X) and isNumber(value.Y) and isNumber(value.Z)
end

local function isId(value): boolean
	return type(value) == "string" and #value > 0 and #value <= LONGEST
end

-- Copies out plain values only, so nothing nested or oversized reaches a profile.
local function cleanSettings(value)
	if type(value) ~= "table" then
		return nil
	end
	local result = {}
	local count = 0
	for key, item in value do
		count += 1
		if count > SETTINGS_KEYS then
			return nil
		end
		if isId(key) and (type(item) == "boolean" or isNumber(item) or isId(item)) then
			result[key] = item
		end
	end
	return result
end

-- Actions that need no body.
local forPlayers = {
	Ready = function(player)
		S.Round:Ready(player)
	end,
	Rematch = function(player)
		S.Round:Rematch(player)
	end,
	EnterTutorial = function(player)
		S.Round:EnterTutorial(player)
	end,
	LeaveTutorial = function(player)
		S.Round:LeaveTutorial(player)
	end,
	TutorialDone = function(player)
		S.Rewards:FinishTutorial(player)
	end,
	Settings = function(player, value)
		local settings = cleanSettings(value)
		if settings then
			S.Data:SetSettings(player, settings)
		end
	end,
	Equip = function(player, value)
		if type(value) == "table" and isId(value.slot) and isId(value.id) then
			S.Shop:Equip(player, value.slot, value.id)
		end
	end,
	Buy = function(player, value)
		if isId(value) then
			S.Shop:Buy(player, value)
		end
	end,
	BuyPass = function(player)
		S.Shop:BuyPass(player)
	end,
	BuyCoins = function(player, value)
		if value == 500 or value == 1500 then
			S.Shop:BuyCoins(player, value)
		end
	end,
}

-- Actions of a body. The services decide whether it is alive, ready and allowed to.
local forActors = {
	Strike = function(actor, value)
		if isNumber(value) then
			S.Combat:Strike(actor, value % (2 * math.pi))
		end
	end,
	Throw = function(actor, value)
		if isVector(value) and value.Magnitude > 1e-3 then
			S.Combat:Throw(actor, value.Unit)
		end
	end,
	Clap = function(actor)
		S.Combat:Clap(actor)
	end,
	UseItem = function(actor)
		S.Items:Use(actor)
	end,
	GhostNoise = function(actor, value)
		if isVector(value) then
			S.Ghosts:Fake(actor, value)
		end
	end,
	Predict = function(actor, value)
		if isNumber(value) and value % 1 == 0 then
			S.Ghosts:Predict(actor, value)
		end
	end,
}

function Gateway:Init(services)
	S = services
end

function Gateway:Act(player: Player, name, value)
	if not allowed(player, name) then
		return
	end
	if forPlayers[name] then
		forPlayers[name](player, value)
		return
	end
	local actor = S.Actors:FromPlayer(player)
	if actor and forActors[name] then -- "Move" and "Query" have limits too, but are not actions
		forActors[name](actor, value)
	end
end

function Gateway:Move(player: Player, pos, yaw, stance)
	if not allowed(player, "Move") then
		return
	end
	if not (isVector(pos) and isNumber(yaw) and isNumber(stance)) then
		return
	end
	if stance % 1 ~= 0 or stance < 0 or stance > 3 then
		return
	end
	local actor = S.Actors:FromPlayer(player)
	if actor then
		S.Movement:Submit(actor, pos, yaw, stance)
	end
end

function Gateway:Query(player: Player, name, value)
	if not allowed(player, "Query") or name ~= "Board" or (value ~= "Global" and value ~= "Friends") then
		return nil
	end
	local ok, rows = pcall(S.Boards.Query, S.Boards, player, value)
	return if ok then rows else nil
end

function Gateway:Start()
	Net.On("Act", function(...)
		Gateway:Act(...)
	end)
	Net.On("Move", function(...)
		Gateway:Move(...)
	end)
	Net.Get("Query").OnServerInvoke = function(...)
		return Gateway:Query(...)
	end
	game:GetService("Players").PlayerRemoving:Connect(function(player)
		buckets[player] = nil
	end)
end

return Gateway
