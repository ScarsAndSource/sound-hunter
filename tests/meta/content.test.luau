--!nonstrict
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Challenges = require(Shared.Challenges)
local Cosmetics = require(Shared.Cosmetics)
local Palette = require(Shared.Palette)
local Progression = require(Shared.Progression)

return {
	["every cosmetic has a unique id, a slot and exactly one way to get it"] = function()
		local seen = {}
		for _, entry in Cosmetics.List do
			expect(not seen[entry.id], entry.id .. " twice")
			seen[entry.id] = true
			expect(table.find(Cosmetics.Slots, entry.slot), entry.id .. " slot")
			expect(entry.name and entry.blurb and entry.value ~= nil, entry.id .. " fields")
			local ways = (if entry.free then 1 else 0) + (if entry.price then 1 else 0) + (if entry.level then 1 else 0) + (if entry.season then 1 else 0)
			expectEq(ways, 1, entry.id .. " ways")
		end
		expect(#Cosmetics.List >= 40, "forty entries")
		expectEq(#Cosmetics.InSlot("Colour"), #Palette.Players)
	end,

	["defaults are free and in the right slot"] = function()
		for slot, id in Cosmetics.Default do
			local entry = Cosmetics.Get(id)
			expect(entry and entry.free and entry.slot == slot, slot)
		end
	end,

	["season tiers and cosmetics agree"] = function()
		local given = {}
		for index, tier in Progression.Season.tiers do
			for _, track in { "free", "premium" } do
				local reward = tier[track]
				if type(reward) == "string" then
					local entry = Cosmetics.Get(reward)
					expect(entry, reward .. " exists")
					expectEq(entry.season, index, reward)
					expectEq(entry.premium == true, track == "premium", reward)
					given[reward] = true
				end
			end
		end
		for _, entry in Cosmetics.List do
			if entry.season then
				expect(given[entry.id], entry.id .. " can be earned")
			end
		end
	end,

	["levels"] = function()
		local level, into, need = Progression.Level(0)
		expectEq(level, 1)
		expectEq(into, 0)
		expectEq(Progression.Level(need - 1), 1)
		expectEq(Progression.Level(need), 2)
		expectEq(Progression.Tier(1e9), #Progression.Season.tiers)
	end,

	["badges have an id slot"] = function()
		for _, badge in Progression.Badges do
			expect(Progression.BadgeIds[badge.id] ~= nil, badge.id)
		end
	end,

	["three different challenges a day, the same for everybody"] = function()
		for day = 20000, 20250 do
			local list = Challenges.ForDay(day)
			expectEq(#list, 3)
			expect(list[1].id ~= list[2].id and list[2].id ~= list[3].id, "different")
			expectEq(list[3].id, Challenges.ForDay(day)[3].id)
			expect(list[1].id ~= Challenges.ForDay(day + 1)[1].id, "changes daily")
		end
	end,
}
