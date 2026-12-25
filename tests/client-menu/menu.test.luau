--!nonstrict
local RS = game:GetService("ReplicatedStorage")
local Shared = RS:WaitForChild("Shared")
local Cosmetics = require(Shared.Cosmetics)
local Progression = require(Shared.Progression)
local player = game:GetService("Players").LocalPlayer
local scripts = player and player:FindFirstChild("PlayerScripts")
local UI = ((scripts and scripts:FindFirstChild("Client")) or game:GetService("StarterPlayer").StarterPlayerScripts.Client).UI
local Menu = require(UI.Menu)
local Results = require(UI.Results)
local Locker = require(UI.Screens.Locker)
local Contracts = require(UI.Screens.Contracts)
local Season = require(UI.Screens.Season)
local Boards = require(UI.Screens.Boards)
local Fx = require(UI.Screens.Fx)
local Vignettes = require(UI.Screens.Vignettes)

local function profile(extra)
	local base = { coins = 260, level = 2, owned = { Mint = true }, equipped = { Colour = "Cyan" }, season = { tier = 2, premium = false } }
	for key, value in extra or {} do
		base[key] = value
	end
	return base
end

return {
	["every wearable has a state, and only wearable ones can be pressed"] = function()
		for _, entry in Cosmetics.List do
			for _, who in { profile(), profile({ coins = 0 }) } do
				local state = Locker.Describe(entry, who)
				expect(#state.label > 0)
				expect(state.act == nil or state.act == "Buy" or state.act == "Equip")
				if entry.level or entry.season then
					expectEq(state.act, nil)
				end
			end
			expectEq(Locker.Describe(entry, nil).act, nil)
		end
		expectEq(Locker.Describe(Cosmetics.Get("Cyan"), profile()).on, true)
		expectEq(Locker.Describe(Cosmetics.Get("Mint"), profile()).act, "Equip")
		expectEq(Locker.Describe(Cosmetics.Get("WorkBoots"), profile()).act, "Buy")
		expectEq(Locker.Describe(Cosmetics.Get("Orchid"), profile()).act, nil)
		expectEq(Locker.Describe(Cosmetics.Get("Orchid"), profile()).status, "You are 40 short.")
	end,
	["every effect in the shop has a vignette that stays finite"] = function()
		for _, entry in Cosmetics.InSlot("Effect") do
			local ending = Vignettes.Endings[entry.value]
			expect(ending, entry.value)
			for step = 0, 10 do
				local x, y, light = ending(7, step / 10, 0.5, 0.4, step / 5)
				expect(x == x and y == y and light == light and math.abs(x) < 3 and math.abs(y) < 3, entry.value)
			end
		end
	end,
	["season rewards read as words"] = function()
		for index, tier in Progression.Season.tiers do
			for _, track in { "free", "premium" } do
				local name = Season.Reward(tier[track])
				expectEq(name == "", tier[track] == nil)
				Season.Status(index, track, { tier = 3, premium = false })
			end
		end
		local text, owned = Season.Status(2, "premium", { tier = 3, premium = false })
		expectEq(owned, false)
		expectEq(text, "Needs the pass.")
		expectEq(select(2, Season.Status(3, "free", { tier = 3 })), true)
	end,
	["the board keeps you on it"] = function()
		local rows = {}
		for index = 1, 30 do
			rows[index] = { name = "p" .. index, wins = 40 - index, you = index == 25 }
		end
		local list = Boards.Trim(rows, 9)
		expectEq(#list, 9)
		expectEq(list[9].rank, 25)
		expectEq(list[9].you, true)
		rows[25].you, rows[2].you = nil, true
		expectEq(Boards.Trim(rows, 9)[9].rank, 9)
	end,
	["phase lines cover every phase"] = function()
		for _, phase in { "Loading", "Waiting", "Lobby", "Drop", "Hunt", "Silence", "Overtime", "Replay", "Results" } do
			local headline, status = Menu.PhaseLines({ phase = phase, endsAt = 114, alive = 3, total = 6 }, 100)
			expect(#headline > 0 and #status > 0, phase)
		end
		expectEq((Menu.PhaseLines({ phase = "Lobby", endsAt = 114 }, 100)), "NEXT ROUND 0:14")
	end,
	["xp is drawn from the right place whichever message came first"] = function()
		local before, gained = 90, 60
		local level = Progression.Level(before + gained)
		local from, to = Results.Span(before, gained, level)
		expectEq(from, 90)
		expectEq(to, 150)
	end,
	["result words"] = function()
		expectEq(Results.Suffix(1), "ST")
		expectEq(Results.Suffix(2), "ND")
		expectEq(Results.Suffix(3), "RD")
		expectEq(Results.Suffix(8), "TH")
		expectEq(Results.Suffix(11), "TH")
		expectEq(Results.Headline({ placement = 3 }, "Listener"), "IT HEARD YOU")
		expectEq(#Results.Notes({ nearMiss = 0.8, predicted = false, badges = { "RollCall" } }), 3)
		expectEq(#Results.Notes({ badges = {} }), 0)
	end,
	["numbers"] = function()
		expectEq(Fx.Commas(0), "0")
		expectEq(Fx.Commas(999), "999")
		expectEq(Fx.Commas(1500), "1,500")
		expectEq(Fx.Commas(1234567), "1,234,567")
		expectEq(Contracts.Countdown(3661), "1:01:01")
		expectEq(Contracts.Progress({ id = "Endure", progress = 90, goal = 360 }), "1:30 / 6:00")
	end,
}
