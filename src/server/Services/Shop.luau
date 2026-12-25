--!nonstrict
-- Sells looks. Nothing here touches speed, noise or cooldowns, and it should stay that way.
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Cosmetics = require(Shared.Cosmetics)
local Net = require(Shared.Net)

local PURCHASES_KEPT = 100 -- receipt ids remembered per player

local Shop = {}

local S

local function toast(player: Player, kind: string, title: string, body: string)
	Net.Send(player, "Toast", { kind = kind, title = title, body = body })
end

function Shop:Buy(player: Player, id: string): boolean
	local profile = S.Data:Get(player)
	local entry = Cosmetics.Get(id)
	if not profile or not entry or profile.owned[id] then
		return false
	end
	if not entry.price then
		toast(player, "Error", entry.name, "Not for sale. It has to be earned.")
		return false
	elseif profile.coins < entry.price then
		toast(player, "Error", entry.name, ("You are %d coins short."):format(entry.price - profile.coins))
		return false
	end
	profile.coins -= entry.price
	profile.owned[id] = true
	toast(player, "Unlock", entry.name, "Yours. No refunds, no returns.")
	S.Data:Push(player)
	return true
end

function Shop:Equip(player: Player, slot: string, id: string): boolean
	local profile = S.Data:Get(player)
	local entry = Cosmetics.Get(id)
	if not profile or not entry or entry.slot ~= slot or not (entry.free or profile.owned[id]) then
		return false
	end
	if profile.equipped[slot] ~= id then
		profile.equipped[slot] = id
		local actor = S.Actors:FromPlayer(player)
		if actor then
			S.Actors:Dress(actor)
		end
		S.Round:Restyled(slot)
	end
	S.Data:Push(player)
	return true
end

function Shop:BuyPass(player: Player)
	local id = Config.Products.SeasonPass
	if id == 0 then
		toast(player, "Error", "Season pass", "Not on sale yet.")
		return
	end
	local profile = S.Data:Get(player)
	if profile and not profile.season.premium then
		MarketplaceService:PromptGamePassPurchase(player, id)
	end
end

function Shop:BuyCoins(player: Player, amount: number)
	local id = Config.Products["Coins" .. tostring(amount)]
	if type(id) ~= "number" then
		return
	elseif id == 0 then
		toast(player, "Error", "Coins", "The tuck shop is shut.")
		return
	end
	MarketplaceService:PromptProductPurchase(player, id)
end

local function openPass(player: Player)
	local profile = S.Data:Get(player)
	if not profile or profile.season.premium then
		return
	end
	profile.season.premium = true
	local names = S.Rewards:ClaimSeason(profile)
	toast(player, "Season", "Season pass", if #names > 0 then table.concat(names, ", ") .. "." else "Paid up. Now go and earn it.")
	S.Data:Push(player)
end

local function coinsFor(productId: number): number?
	for _, amount in { 500, 1500 } do
		local id = Config.Products["Coins" .. amount]
		if id ~= 0 and id == productId then
			return amount
		end
	end
	return nil
end

function Shop.FindPlayer(userId: number): Player?
	return Players:GetPlayerByUserId(userId)
end

-- Roblox repeats a receipt until it is told the purchase was granted, so granting twice must be impossible
-- and "granted" may only be said once the coins are in the store.
function Shop.ProcessReceipt(receipt)
	local notYet = Enum.ProductPurchaseDecision.NotProcessedYet
	local player = Shop.FindPlayer(receipt.PlayerId)
	local amount = coinsFor(receipt.ProductId)
	local profile = player and S.Data:Get(player)
	if not profile or not amount or not S.Data:CanSave(player) then
		return notYet
	end
	local fresh = not table.find(profile.purchases, receipt.PurchaseId)
	if fresh then
		table.insert(profile.purchases, receipt.PurchaseId)
		if #profile.purchases > PURCHASES_KEPT then
			table.remove(profile.purchases, 1)
		end
		profile.coins += amount
	end
	if not S.Data:Save(player) then
		return notYet
	end
	if fresh then
		toast(player, "Coins", ("+%d coins"):format(amount), "Spend it on something nobody can see in the dark.")
		S.Data:Push(player)
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function Shop:Init(services)
	S = services
end

function Shop:Start()
	MarketplaceService.ProcessReceipt = Shop.ProcessReceipt
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		if purchased and passId ~= 0 and passId == Config.Products.SeasonPass then
			openPass(player)
		end
	end)
	S.Data.Loaded:Connect(function(player)
		S.Round:Restyled("Colour")
		local id = Config.Products.SeasonPass
		if id ~= 0 then
			local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, id)
			if ok and owns then
				openPass(player)
			end
		end
	end)
end

return Shop
