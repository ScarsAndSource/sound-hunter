--!nonstrict
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Data = require(game:GetService("ServerScriptService"):WaitForChild("Server"):WaitForChild("Services").Data)

return {
	["waits for another server's lock, then loads, saves and never writes over a newer owner"] = function()
		local sent = {}
		Net.Send = function(_, name, value)
			table.insert(sent, { name = name, value = value })
		end
		local player = Players:GetPlayers()[1]
		expect(player, "the test machine has a player")
		local store = DataStoreService:GetDataStore("Profiles_v1")
		local key = "u" .. player.UserId
		local time = math.floor(workspace:GetServerTimeNow())
		store:SetAsync(key, { data = { coins = 41, xp = 7 }, lock = { job = "elsewhere", time = time } })

		Data:Init({ Rewards = { Daily = function() return {} end } })
		Data:Start()
		task.wait(3)
		expectEq(Data:Get(player), nil, "still open elsewhere")
		store:SetAsync(key, { data = { coins = 42, xp = 7 } })
		task.wait(6)
		local profile = Data:Get(player)
		expect(profile, "loaded")
		expectEq(profile.coins, 42, "with the newest copy")
		expect(store:GetAsync(key).lock, "locked by us")

		profile.coins = 50
		expect(Data:Save(player), "saves")
		expectEq(store:GetAsync(key).data.coins, 50)

		Data:SetSettings(player, { volume = 9, palette = "Beige", cameraShake = 0 / 0, reducedFlash = true })
		expectEq(profile.settings.volume, 1)
		expectEq(profile.settings.palette, nil)
		expectEq(profile.settings.cameraShake, nil)
		expectEq(profile.settings.reducedFlash, true)

		store:SetAsync(key, { data = { coins = 900 }, lock = { job = "elsewhere", time = time } })
		expect(not Data:Save(player), "refuses")
		expectEq(store:GetAsync(key).data.coins, 900, "the other server's copy survives")
		expect(not Data:CanSave(player), "and stops trying")
	end,
}
