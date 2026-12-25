--!nonstrict
-- Player profiles. One rule above all: a save that did not load properly is never written back.
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Cosmetics = require(Shared.Cosmetics)
local Net = require(Shared.Net)
local Progression = require(Shared.Progression)
local Signal = require(Shared.Signal)

local STORE = "Profiles_v1"
local VERSION = 1
local AUTOSAVE = 120
local LOCK_TIMEOUT = AUTOSAVE * 2 + 30 -- a server that missed two autosaves is dead
local LOCK_WAIT = 5
local LOCK_TRIES = 9
local TRIES = 5

local Data = {
	Loaded = Signal.new(), -- (player, profile)
}

local S
local store
local offline = false -- Studio without API access: play normally, save nothing
local jobId = if game.JobId ~= "" then game.JobId else "local"
local sessions = {} -- [player] = { profile, saveable, released, saving, savedAt }
local writing = 0 -- saves in flight, including those of players who already left

local function copy(value)
	if type(value) ~= "table" then
		return value
	end
	local result = {}
	for key, item in value do
		result[key] = copy(item)
	end
	return result
end

function Data.Defaults()
	return {
		version = VERSION,
		coins = 0,
		xp = 0,
		owned = {},
		equipped = table.clone(Cosmetics.Default),
		daily = { day = 0, progress = {}, done = {} },
		stats = { rounds = 0, wins = 0, elims = 0, bestStreak = 0, streak = 0 }, -- `closest` is absent until there is one
		maps = {}, -- [mapId] = { rounds, wins }
		badges = {},
		season = { id = Progression.Season.id, xp = 0, claimed = 0, premiumClaimed = 0, premium = false },
		tutorialDone = false,
		settings = {},
		purchases = {},
	}
end

-- [n] upgrades a profile from version n to n + 1.
local migrations = {}

function Data.Reconcile(saved)
	local profile = copy(saved)
	if type(profile) ~= "table" then
		profile = {}
	end
	for version = tonumber(profile.version) or VERSION, VERSION - 1 do
		if migrations[version] then
			migrations[version](profile)
		end
	end
	local function fill(target, defaults)
		for key, value in defaults do
			if type(target[key]) ~= type(value) then
				target[key] = copy(value)
			elseif type(value) == "table" then
				fill(target[key], value)
			end
		end
	end
	fill(profile, Data.Defaults())
	profile.version = VERSION

	if profile.season.id ~= Progression.Season.id then
		profile.season = Data.Defaults().season
	end
	for _, entry in Cosmetics.List do
		if entry.free then
			profile.owned[entry.id] = true
		end
	end
	for slot, default in Cosmetics.Default do
		local worn = Cosmetics.Get(profile.equipped[slot])
		if not worn or worn.slot ~= slot or not profile.owned[worn.id] then
			profile.equipped[slot] = default
		end
	end
	return profile
end

local function keyOf(player: Player): string
	return "u" .. player.UserId
end

local function now(): number
	return math.floor(workspace:GetServerTimeNow())
end

local function retry(tries: number, fn)
	local result
	for attempt = 1, tries do
		local ok
		ok, result = pcall(fn)
		if ok then
			return true, result
		end
		if attempt < tries then
			task.wait(2 ^ (attempt - 1))
		end
	end
	return false, result
end

-- Returns "ok", profile | "held" | "failed", reason
local function open(player: Player)
	local held = false
	local saved
	local ok, reason = retry(if RunService:IsStudio() then 1 else TRIES, function()
		held = false
		store:UpdateAsync(keyOf(player), function(old)
			old = if type(old) == "table" then old else {}
			local lock = old.lock
			if lock and lock.job ~= jobId and now() - (lock.time or 0) < LOCK_TIMEOUT then
				held = true
				return nil
			end
			held = false
			old.lock = { job = jobId, time = now() }
			saved = copy(old.data)
			return old
		end)
	end)
	if not ok then
		return "failed", reason
	elseif held then
		return "held"
	end
	return "ok", Data.Reconcile(saved)
end

local function write(session, release: boolean): boolean
	if not session.saveable then
		return false
	end
	while session.saving do
		task.wait()
	end
	if session.released then
		return false
	end
	session.saving = true
	session.released = release
	writing += 1
	local lost = false
	local ok, reason = retry(TRIES, function()
		store:UpdateAsync(session.key, function(old)
			old = if type(old) == "table" then old else {}
			if old.lock and old.lock.job ~= jobId then
				lost = true -- another server took over; its copy is newer than ours
				return nil
			end
			lost = false
			old.data = copy(session.profile)
			old.lock = if release then nil else { job = jobId, time = now() }
			return old
		end)
	end)
	session.saving = false
	session.savedAt = now()
	writing -= 1
	if lost then
		session.saveable = false
		return false
	elseif not ok then
		session.released = false
		warn(("[Data] could not save %s: %s"):format(session.key, tostring(reason)))
		return false
	end
	return true
end

local function adopt(player: Player, profile, saveable: boolean)
	local session = { key = keyOf(player), profile = profile, saveable = saveable, savedAt = now(), saving = false, released = false }
	if player.Parent ~= Players then
		-- Left while loading. The lock is ours, so hand it back.
		write(session, true)
		return
	end
	sessions[player] = session
	Data.Loaded:Fire(player, profile)
	Data:Push(player)
end

local function load(player: Player)
	if sessions[player] then
		return
	end
	if offline then
		adopt(player, Data.Reconcile(nil), false)
		return
	end
	for attempt = 1, LOCK_TRIES do
		local status, result = open(player)
		if status == "ok" then
			adopt(player, result, true)
			return
		elseif status == "failed" then
			if RunService:IsStudio() then
				if not offline then
					offline = true
					warn("[Data] No DataStore access in Studio. Progress lasts until you press Stop.")
				end
				adopt(player, Data.Reconcile(nil), false)
				return
			end
			warn(("[Data] could not load %s: %s"):format(keyOf(player), tostring(result)))
			adopt(player, Data.Reconcile(nil), false)
			Net.Send(player, "Toast", { kind = "Error", title = "Your record is missing", body = "Saves are down. You can play, but nothing will be kept." })
			return
		end
		if attempt < LOCK_TRIES then
			task.wait(LOCK_WAIT)
		end
		if player.Parent ~= Players then
			return
		end
	end
	player:Kick("Your save is still open on another server. Give it a few minutes, then come back in.")
end

function Data:Init(services)
	S = services
end

function Data:Start()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE)
	end)
	if ok and result then
		store = result
	else
		offline = true
		warn("[Data] DataStores are unavailable. Progress will not be saved.")
	end

	Players.PlayerAdded:Connect(load)
	for _, player in Players:GetPlayers() do
		task.spawn(load, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		local session = sessions[player]
		sessions[player] = nil
		if session then
			write(session, true)
		end
	end)

	game:BindToClose(function()
		for _, session in sessions do
			task.spawn(write, session, true)
		end
		local deadline = os.clock() + 25
		while writing > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

function Data:Step()
	local time = now()
	for _, session in sessions do
		if session.saveable and not session.saving and time - session.savedAt >= AUTOSAVE then
			session.savedAt = time
			task.spawn(write, session, false)
		end
	end
end

function Data:Get(player: Player?)
	local session = player and sessions[player]
	return if session then session.profile else nil
end

-- True once the profile is safely in the store. Purchases wait for this.
function Data:Save(player: Player): boolean
	local session = sessions[player]
	return if session then write(session, false) else false
end

function Data:CanSave(player: Player): boolean
	local session = sessions[player]
	return session ~= nil and session.saveable
end

function Data:Public(profile)
	local level = Progression.Level(profile.xp)
	local season = profile.season
	return {
		coins = profile.coins,
		xp = profile.xp,
		level = level,
		owned = profile.owned,
		equipped = profile.equipped,
		daily = S.Rewards:Daily(profile),
		dailyEndsAt = (math.floor(now() / 86400) + 1) * 86400,
		stats = profile.stats,
		badges = profile.badges,
		season = {
			id = season.id,
			name = Progression.Season.name,
			tier = Progression.Tier(season.xp),
			xp = season.xp,
			xpPerTier = Progression.Season.xpPerTier,
			premium = season.premium,
			claimed = season.claimed,
		},
		tutorialDone = profile.tutorialDone,
		settings = profile.settings,
		products = Config.Products,
	}
end

function Data:Push(player: Player)
	local profile = Data:Get(player)
	if profile then
		Net.Send(player, "Profile", Data:Public(profile))
	end
end

local PALETTES = { Normal = true, Deutan = true, Protan = true, Tritan = true }
local QUALITIES = { Auto = true, High = true, Low = true }

local function toggle(value)
	return if type(value) == "boolean" then value else nil
end

local function between(low: number, high: number)
	return function(value)
		return if type(value) == "number" and value == value then math.clamp(value, low, high) else nil
	end
end

local SETTINGS = {
	palette = function(value)
		return if PALETTES[value] then value else nil
	end,
	quality = function(value)
		return if QUALITIES[value] then value else nil
	end,
	soundCompass = toggle,
	reducedFlash = toggle,
	gentle = toggle,
	captions = toggle,
	cameraShake = between(0, 1),
	volume = between(0, 1),
	sensitivity = between(0.1, 4),
}

-- Keeps only known settings with sane values. The client already shows them, so nothing is sent back.
function Data:SetSettings(player: Player, settings)
	local profile = Data:Get(player)
	if not profile or type(settings) ~= "table" then
		return
	end
	for key, clean in SETTINGS do
		local value = settings[key]
		if value ~= nil then
			value = clean(value)
			if value ~= nil then
				profile.settings[key] = value
			end
		end
	end
end

return Data
