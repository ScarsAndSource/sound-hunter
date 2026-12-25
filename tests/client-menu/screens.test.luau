--!nonstrict
-- Stands the real menu and results up on stand-in state, at every size the game promises to work at.
local RS = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = RS:WaitForChild("Shared")
local Challenges = require(Shared.Challenges)
local Signal = require(Shared.Signal)
local player = Players.LocalPlayer
local scripts = player and player:FindFirstChild("PlayerScripts")
local UI = ((scripts and scripts:FindFirstChild("Client")) or game:GetService("StarterPlayer").StarterPlayerScripts.Client).UI
local Kit = require(UI.Kit)
local Menu = require(UI.Menu)
local Results = require(UI.Results)

local SIZES = { Vector2.new(1280, 720), Vector2.new(1920, 1080), Vector2.new(812, 375), Vector2.new(1024, 768) }
local PAGES = { "Locker", "Contracts", "Season", "Boards", "Settings" }

local rig
local function stand()
	if rig then
		return rig
	end
	local daily = {}
	for index, entry in Challenges.ForDay(4) do
		daily[index] = { id = entry.id, text = entry.text, goal = entry.goal, coins = entry.coins, progress = index - 1, done = index == 1 }
	end
	local people = {}
	for index = 1, 8 do
		people[index] = { id = index, name = "Player" .. index, colour = index, alive = true, isBot = index > 2, title = "Prefect", level = index }
	end
	local State = {
		Round = { phase = "Loading", endsAt = 0, modifier = "None", alive = 0, total = 0, roster = {} },
		Me = { id = 1, state = "Loading", colour = 1 },
		Settings = { palette = "Normal", soundCompass = false, reducedFlash = false, cameraShake = 1, volume = 1, sensitivity = 1, quality = "Auto" },
		sent = {},
	}
	for _, name in { "RoundChanged", "MeChanged", "ProfileChanged", "SettingsChanged", "LobbyPing", "ResultsReady", "Eliminated" } do
		State[name] = Signal.new()
	end
	function State.Now()
		return workspace:GetServerTimeNow()
	end
	function State.RosterEntry(id)
		return people[id]
	end
	function State.SetSetting(key, value)
		State.Settings[key] = value
		table.insert(State.sent, key)
		State.SettingsChanged:Fire(State.Settings)
	end
	local presses = {}
	local S = {
		State = State,
		Input = { Device = "Keyboard", DeviceChanged = Signal.new(), Press = function(_, action)
			table.insert(presses, action)
		end },
		Menu = Menu,
		Results = Results,
	}
	Menu:Init(S)
	Results:Init(S)
	Menu:Start()
	Results:Start()
	rig = { S = S, State = State, people = people }
	rig.profile = {
		coins = 260, xp = 700, level = 5, owned = { Mint = true }, equipped = { Colour = "Cyan", Title = "NewStarter" }, daily = daily, dailyEndsAt = 0,
		stats = { rounds = 3, wins = 1, elims = 2, closest = 1.4, bestStreak = 1, streak = 0 }, badges = { Present = true },
		season = { id = "S1", name = "Detention", tier = 2, xp = 800, xpPerTier = 350, premium = false, claimed = 2 },
		tutorialDone = false, products = { SeasonPass = 1, Coins500 = 1, Coins1500 = 1 },
	}
	function rig.run(frames)
		for _ = 1, frames do
			Menu:Step(1 / 60)
			Results:Step(1 / 60)
			Kit.Step(1 / 60)
			task.wait(1 / 60)
		end
	end
	function rig.phase(phase, me)
		local previous = State.Round.phase
		State.Round = { phase = phase, endsAt = State.Now() + 14, modifier = "GlassHouse", alive = 8, total = 8, roster = people }
		State.RoundChanged:Fire(State.Round, previous)
		if me then
			State.Me.state = me
			State.MeChanged:Fire(State.Me)
		end
	end
	function rig.size(viewport)
		Kit.Viewport = viewport
		Kit.Scale = math.clamp(math.min(viewport.X / 1280, viewport.Y / 720), 0.52, 2)
		Kit.Compact = viewport.Y < 520
		Kit.Resized:Fire(viewport, Kit.Scale)
	end
	function rig.gui(name)
		return player.PlayerGui:FindFirstChild(name)
	end
	return rig
end

local function lobby()
	local r = stand()
	r.phase("Lobby", "Lobby")
	r.State.Profile = r.profile
	r.State.ProfileChanged:Fire(r.profile)
	return r
end

local sheet = {
	winner = 2, winnerName = "Player2", winnerColour = 2, placement = 3, total = 8, elims = 1, coins = 55, xp = 90,
	lines = { { label = "Turned up", coins = 10, xp = 40 }, { label = "Third to go home", coins = 10, xp = 0 }, { label = "Removed one person", coins = 15, xp = 30 } },
	nearMiss = 0.8, survived = 80, level = 5, levelled = false, badges = { "RollCall" }, predicted = false,
}

return {
	["1 loads, then shows the lobby page"] = function()
		local r = stand()
		expectEq(Menu.Shown, true)
		r.run(5)
		lobby()
		r.run(60)
		local home = r.gui("Menu").Root:FindFirstChild("Home")
		expect(home, "front page")
		expect(home.Phase.Text:find("NEXT ROUND"), home.Phase.Text)
	end,
	["2 every page opens, turns and closes at every size"] = function()
		local r = lobby()
		for _, size in SIZES do
			r.size(size)
			for _, id in PAGES do
				Menu:Open(id)
				expectEq(Menu.Current, id)
				r.run(45)
				local page = r.gui("Menu").Root:FindFirstChild(id)
				expect(page, id)
				for _, object in page:GetDescendants() do
					if object:IsA("GuiButton") and object.Visible and object.Name ~= "Dial" and object.Name ~= "Badges" and object.Name ~= "Track" then
						expect(object.AbsoluteSize.Y >= 43.5, id .. " " .. object.Name .. " is too short to press")
					end
				end
			end
			Menu:Back()
			expectEq(Menu.Current, nil)
			r.run(40)
			local pages, names = 0, ""
			for _, child in r.gui("Menu").Root:GetChildren() do
				pages += if child.Name == "Purse" or not child:IsA("GuiObject") then 0 else 1
				names ..= child.Name .. " "
			end
			expectEq(pages, 1, "only the front page is left: " .. names)
		end
	end,
	["3 settings are sent once, on release"] = function()
		local r = lobby()
		local String = require(UI.Screens.String)
		local holder = Instance.new("Frame")
		holder.Parent = r.gui("Menu")
		local heard, sent = 0, 0
		local wire = String.new(holder, { Width = 300, Height = 46, Min = 0, Max = 1, Value = 0.5, Position = UDim2.new(), Format = tostring,
			Changed = function() heard += 1 end, Released = function() sent += 1 end })
		for _ = 1, 3 do
			wire:Nudge(1)
		end
		expectEq(heard, 3)
		expectNear(wire.Value, 0.8, 1e-6)
		r.run(40)
		expectEq(sent, 1)
		holder:Destroy()
	end,
	["4 results add up and get out of the way"] = function()
		local r = lobby()
		for index, size in SIZES do
			r.phase("Drop", "Alive")
			expectEq(Menu.Shown, false)
			r.State.Eliminated:Fire({ id = 1, by = 2, cause = "Strike", alive = 3 })
			r.phase("Results")
			r.size(size)
			local copy = table.clone(sheet)
			if index % 2 == 0 then
				copy.placement, copy.winner = 1, 1
			end
			r.State.ResultsReady:Fire(copy)
			expectEq(Results.Shown, true)
			r.run(200)
			local frame = r.gui("Results").Root:FindFirstChild("Results")
			expect(frame, "page")
			expectEq(frame.Total:GetChildren()[2].Text, "35")
			r.phase("Lobby", "Lobby")
			expectEq(Results.Shown, false)
			expectEq(Menu.Shown, true)
			r.run(40)
			expectEq(r.gui("Results").Enabled, false)
		end
	end,
	["6 a headline settles on one size at any window scale"] = function()
		local r = lobby()
		local Fx = require(UI.Screens.Fx)
		for _, size in SIZES do
			r.size(size)
			local word = Fx.Headline(r.gui("Menu").Root, { Text = "HUNTER", Width = 400, Position = UDim2.new() })
			r.run(3)
			local first = word.Scale
			for _ = 1, 5 do
				word:Fit()
				r.run(1)
				expectEq(word.Scale, first)
			end
			expectNear(word.Width, 400, 0.5)
			word.Instance:Destroy()
		end
	end,
	["5 nothing keeps running once the round has started"] = function()
		local r = lobby()
		Menu:Open("Locker")
		r.run(10)
		r.phase("Drop", "Alive")
		r.run(60)
		expectEq(Menu.Shown, false)
		expectEq(r.gui("Menu").Enabled, false)
		expectEq(r.gui("Menu").Root:FindFirstChild("Locker"), nil)
		expectEq(r.gui("Menu").Root:FindFirstChild("Home"), nil)
	end,
}
