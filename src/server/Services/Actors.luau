--!nonstrict
-- Everybody in the round, people and bots alike. These tables are the only place a position lives:
-- nothing here may ever be written to an Instance or an attribute, because those replicate.
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Cosmetics = require(Shared.Cosmetics)
local Net = require(Shared.Net)
local Palette = require(Shared.Palette)
local Signal = require(Shared.Signal)

local Actors = {
	Added = Signal.new(), -- (actor)
	Removed = Signal.new(), -- (actor)
	StateChanged = Signal.new(), -- (actor, previous)
}

local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)
local MAX_ID = 250 -- one byte in a snapshot, and 255 is the Listener
local BOT_NAMES = {
	"Nobody",
	"Supply Teacher",
	"Lost Property",
	"The New Boy",
	"Mr. Hale",
	"Dinner Lady",
	"Room 9",
	"Substitute",
	"Last Year",
	"Caretaker",
	"Exchange Student",
	"Absent",
}

local S
local list = {}
local byId = {}
local byPlayer = {}
local lastId = 0
local rng = Random.new()

local function now(): number
	return workspace:GetServerTimeNow()
end

-- Ids are not reused until they wrap, so a late message can never point at the wrong person.
local function nextId(): number
	repeat
		lastId = lastId % MAX_ID + 1
	until not byId[lastId]
	return lastId
end

local function freshStats()
	return { sprinted = false, claps = 0, throws = 0, itemsUsed = 0, distance = 0, luredElims = 0, closest = nil }
end

local function usedColours(except)
	local used = {}
	for _, actor in list do
		if actor ~= except then
			used[actor.colour] = true
		end
	end
	return used
end

local function freeColour(used): number
	local free = {}
	for index in Palette.Players do
		if not used[index] then
			table.insert(free, index)
		end
	end
	return if #free > 0 then free[rng:NextInteger(1, #free)] else 0
end

local function equippedValue(actor, slot: string)
	local profile = actor.player and S.Data:Get(actor.player)
	local entry = profile and Cosmetics.Get(profile.equipped[slot])
	return entry and entry.value
end

local function tell(actor, pos: Vector3?, yaw: number?)
	if actor.player then
		Net.Send(actor.player, "Place", { id = actor.id, state = actor.state, colour = actor.colour, pos = pos, yaw = yaw })
	end
end

local function create(name: string, player: Player?)
	local actor = {
		id = nextId(),
		name = name,
		userId = if player then player.UserId else 0,
		player = player,
		isBot = player == nil,
		colour = 0,
		style = Cosmetics.Default.Steps,
		title = nil,
		effect = nil,
		state = "Lobby",
		pos = Config.LobbyOrigin + ROOT,
		yaw = 0,
		stance = Config.Stance.Still,
		speed = 0,
		elims = 0,
		joinedAt = now(),
		spawnedAt = 0,
		diedAt = nil,
		placement = nil,
		bottles = 0,
		item = nil,
		bootsUntil = 0,
		mimic = false,
		clapReadyAt = 0,
		strikeReadyAt = 0,
		throwReadyAt = 0,
		outside = 0,
		fakes = 0,
		stats = freshStats(),
	}
	local used = usedColours(nil)
	local wanted = equippedValue(actor, "Colour")
	actor.colour = if wanted and not used[wanted] then wanted else freeColour(used)
	table.insert(list, actor)
	byId[actor.id] = actor
	if player then
		byPlayer[player] = actor
	end
	Actors:Dress(actor)
	S.Movement:Reset(actor)
	tell(actor)
	Actors.Added:Fire(actor)
	return actor
end

local function join(player: Player)
	-- A player can leave between the deferred call and now.
	if byPlayer[player] or player.Parent ~= Players then
		return
	end
	create(player.DisplayName, player)
end

local function leave(player: Player)
	local actor = byPlayer[player]
	if not actor then
		return
	end
	if S.Round.Live and actor.state == "Alive" then
		S.Combat:Eliminate(actor, nil, "Left")
	end
	Actors:Remove(actor)
end

function Actors:Init(services)
	S = services
end

function Actors:Start()
	Players.PlayerAdded:Connect(join)
	Players.PlayerRemoving:Connect(leave)
	for _, player in Players:GetPlayers() do
		task.defer(join, player) -- deferred so that every service has connected to Added first
	end
	S.Data.Loaded:Connect(function(player)
		local actor = byPlayer[player]
		if actor then
			Actors:Dress(actor)
		end
	end)
end

-- Spare bots go between rounds. During one, only Round takes a bot away, to give its place to a person.
function Actors:Step()
	if S.Round.Phase ~= "Lobby" and S.Round.Phase ~= "Waiting" then
		return
	end
	while #list > Config.Players.MaxActors do
		local bot
		for _, actor in list do
			if actor.isBot then
				bot = actor
			end
		end
		if not bot then
			break
		end
		Actors:Remove(bot)
	end
	for _, actor in list do
		if actor.colour == 0 then
			actor.colour = freeColour(usedColours(actor))
			tell(actor)
		end
	end
end

-- Copies, because callers remove and eliminate while they iterate.
function Actors:All()
	return table.clone(list)
end

function Actors:Alive()
	local alive = {}
	for _, actor in list do
		if actor.state == "Alive" then
			table.insert(alive, actor)
		end
	end
	return alive
end

function Actors:Get(id: number)
	return byId[id]
end

function Actors:FromPlayer(player: Player)
	return byPlayer[player]
end

-- The living take precedence: a ghost may have to share a colour with somebody when the server is very full.
function Actors:FromColour(colour: number)
	local found
	for _, actor in list do
		if actor.colour == colour then
			if actor.state == "Alive" then
				return actor
			end
			found = found or actor
		end
	end
	return found
end

function Actors:AddBot()
	local taken = {}
	for _, actor in list do
		taken[actor.name] = true
	end
	local names = {}
	for _, name in BOT_NAMES do
		if not taken[name] then
			table.insert(names, name)
		end
	end
	return create(if #names > 0 then names[rng:NextInteger(1, #names)] else "Nobody", nil)
end

function Actors:Remove(actor)
	local index = table.find(list, actor)
	if not index then
		return
	end
	table.remove(list, index)
	byId[actor.id] = nil
	if actor.player then
		byPlayer[actor.player] = nil
	end
	Actors.Removed:Fire(actor)
end

-- Reads what the player is wearing. Colour is left alone: that is only dealt out by AssignColours.
function Actors:Dress(actor)
	actor.style = Cosmetics.Default.Steps
	local profile = actor.player and S.Data:Get(actor.player)
	if profile then
		actor.style = profile.equipped.Steps or actor.style
		actor.title = equippedValue(actor, "Title")
		actor.effect = equippedValue(actor, "Effect")
	end
end

function Actors:SetState(actor, state: string)
	local previous = actor.state
	actor.state = state
	if state == "Ghost" then
		tell(actor, actor.pos, actor.yaw) -- the ghost camera starts where the body fell
	else
		tell(actor)
	end
	Actors.StateChanged:Fire(actor, previous)
end

function Actors:Place(actor, floorFrame: CFrame, state: string)
	local look = floorFrame.LookVector
	actor.pos = floorFrame.Position + ROOT
	actor.yaw = math.atan2(-look.X, -look.Z)
	actor.stance = Config.Stance.Still
	actor.speed = 0
	S.Movement:Reset(actor)
	local previous = actor.state
	actor.state = state
	tell(actor, actor.pos, actor.yaw)
	Actors.StateChanged:Fire(actor, previous)
end

function Actors:ResetForRound(actor)
	actor.elims = 0
	actor.spawnedAt = now()
	actor.diedAt = nil
	actor.placement = nil
	actor.bottles = S.Rules.Current.bottles or Config.Bottle.Start
	actor.item = nil
	actor.bootsUntil = 0
	actor.mimic = false
	actor.clapReadyAt = 0
	actor.strikeReadyAt = 0
	actor.throwReadyAt = 0
	actor.outside = 0
	actor.fakes = Config.Ghost.Fakes
	actor.stats = freshStats()
	Actors:SendSelf(actor, {
		bottles = actor.bottles,
		item = false,
		itemUntil = 0,
		clapReadyAt = 0,
		strikeReadyAt = 0,
		fakes = actor.fakes,
		predicted = false,
		outside = 0,
	})
end

function Actors:SendSelf(actor, partial)
	if actor.player then
		Net.Send(actor.player, "Self", partial)
	end
end

-- Two people wearing the same colour would make every noise ambiguous, so whoever joined first keeps theirs.
function Actors:AssignColours()
	local order = table.clone(list)
	table.sort(order, function(a, b)
		return if a.joinedAt == b.joinedAt then a.id < b.id else a.joinedAt < b.joinedAt
	end)
	local used = {}
	local chosen = {}
	for _, actor in order do
		local wanted = equippedValue(actor, "Colour")
		if wanted and not used[wanted] then
			used[wanted] = true
			chosen[actor] = wanted
		end
	end
	for _, actor in order do
		if not chosen[actor] then
			local colour = if actor.colour ~= 0 and not used[actor.colour] then actor.colour else freeColour(used)
			used[colour] = true
			chosen[actor] = colour
		end
	end
	for _, actor in order do
		if actor.colour ~= chosen[actor] then
			actor.colour = chosen[actor]
			tell(actor)
		end
	end
end

return Actors
