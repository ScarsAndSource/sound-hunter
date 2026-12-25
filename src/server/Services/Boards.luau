--!nonstrict
-- Who has won the most, worldwide and among friends. Always answers with whatever it can find.
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local STORE = "Wins_v1"
local CACHE = 60
local FRIENDS_CACHE = 600
local GLOBAL_SIZE = 50
local FRIENDS_MAX = 100
local FRIEND_READS = 20 -- single lookups per request, to stay inside the DataStore budget

local Boards = {}

local S
local store
local global = { at = -math.huge, rows = {} }
local fetching = false
local names = {} -- [userId] = string
local friends = {} -- [player] = { at, list = { { id, name } }, wins = { [id] = n } }

function Boards:Init(services)
	S = services
end

function Boards:Start()
	local ok, result = pcall(function()
		return DataStoreService:GetOrderedDataStore(STORE)
	end)
	store = if ok then result else nil
	Players.PlayerRemoving:Connect(function(player)
		friends[player] = nil
	end)
end

function Boards:Submit(player: Player, wins: number)
	if not store or not S.Data:CanSave(player) then
		return
	end
	task.spawn(function()
		pcall(store.SetAsync, store, tostring(player.UserId), wins)
	end)
end

local function nameOf(userId: number): string
	if names[userId] then
		return names[userId]
	end
	local here = Players:GetPlayerByUserId(userId)
	if here then
		names[userId] = here.DisplayName
		return here.DisplayName
	end
	local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, userId)
	if ok and name then
		names[userId] = name
		return name
	end
	return "Unknown pupil"
end

local function refreshGlobal()
	if fetching or not store or os.clock() - global.at < CACHE then
		return
	end
	fetching = true
	global.at = os.clock()
	local ok, rows = pcall(function()
		local page = store:GetSortedAsync(false, GLOBAL_SIZE):GetCurrentPage()
		local result = {}
		local waiting = #page
		for index, entry in page do
			local userId = tonumber(entry.key) or 0
			result[index] = { name = "", userId = userId, wins = entry.value }
			task.spawn(function()
				result[index].name = nameOf(userId)
				waiting -= 1
			end)
		end
		local deadline = os.clock() + 5
		while waiting > 0 and os.clock() < deadline do
			task.wait()
		end
		return result
	end)
	if ok then
		global.rows = rows
	end
	fetching = false
end

local function friendsOf(player: Player)
	local entry = friends[player]
	if entry and os.clock() - entry.at < FRIENDS_CACHE then
		return entry
	end
	entry = { at = os.clock(), list = {}, wins = {} }
	friends[player] = entry
	pcall(function()
		local pages = Players:GetFriendsAsync(player.UserId)
		while true do
			for _, friend in pages:GetCurrentPage() do
				if #entry.list < FRIENDS_MAX then
					table.insert(entry.list, friend.Id)
					names[friend.Id] = names[friend.Id] or friend.DisplayName or friend.Username
				end
			end
			if pages.IsFinished or #entry.list >= FRIENDS_MAX then
				break
			end
			pages:AdvanceToNextPageAsync()
		end
	end)
	return entry
end

local function finish(rows, player: Player)
	local mine = S.Data:Get(player)
	local wins = if mine then mine.stats.wins else 0
	local result = {}
	local found = false
	for _, row in rows do
		local you = row.userId == player.UserId
		found = found or you
		table.insert(result, {
			name = if row.name ~= "" then row.name else "Unknown pupil",
			userId = row.userId,
			wins = if you then math.max(row.wins, wins) else row.wins, -- the store lags behind by a minute
			you = you,
		})
	end
	if not found then
		table.insert(result, { name = player.DisplayName, userId = player.UserId, wins = wins, you = true })
	end
	table.sort(result, function(a, b)
		if a.wins ~= b.wins then
			return a.wins > b.wins
		end
		return a.userId < b.userId
	end)
	return result
end

function Boards:Query(player: Player, which: string)
	refreshGlobal()
	if which ~= "Friends" then
		return finish(global.rows, player)
	end

	local known = {}
	for _, row in global.rows do
		known[row.userId] = row.wins
	end
	local entry = friendsOf(player)
	local rows = {}
	local reads = 0
	for _, id in entry.list do
		local here = Players:GetPlayerByUserId(id)
		local profile = here and S.Data:Get(here)
		local wins = if profile then profile.stats.wins else known[id] or entry.wins[id]
		if not wins and store and reads < FRIEND_READS then
			reads += 1
			local ok, value = pcall(store.GetAsync, store, tostring(id))
			if ok then
				wins = value or 0
				entry.wins[id] = wins
			end
		end
		if wins and wins > 0 then
			table.insert(rows, { name = nameOf(id), userId = id, wins = wins })
		end
	end
	return finish(rows, player)
end

return Boards
