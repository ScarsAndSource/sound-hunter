--!nonstrict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Modifiers = require(Shared.Modifiers)
local Signal = require(Shared.Signal)

local player = Players.LocalPlayer
local scripts = player and player:FindFirstChild("PlayerScripts")
local Client = (scripts and scripts:FindFirstChild("Client")) or game:GetService("StarterPlayer").StarterPlayerScripts.Client

local Kit = require(Client.UI.Kit)
local Hud = require(Client.UI.Hud)
local Touch = require(Client.UI.Touch)
local Banner = require(Client.UI.Banner)
local GhostHud = require(Client.UI.GhostHud)
local TutorialHud = require(Client.UI.TutorialHud)

local function roster(alive)
	local list = {}
	for index = 1, 6 do
		list[index] = { id = index, name = "Player" .. index, colour = index, alive = alive == nil or alive[index] == true, isBot = index > 1 }
	end
	return list
end

-- One set of screens for the whole file, driven by stand-ins for the controllers.
local rig
local function screens()
	if rig then
		return rig
	end
	local State = {
		Round = { phase = "Lobby", endsAt = 0, modifier = "None", alive = 6, total = 6, roster = roster() },
		Me = { id = 1, state = "Lobby", colour = 1 },
		Self = { bottles = 2, itemUntil = 0, clapReadyAt = 0, strikeReadyAt = 0, fakes = 2, outside = 0 },
		Settings = { soundCompass = true, reducedFlash = false },
	}
	for _, name in { "RoundChanged", "MeChanged", "SelfChanged", "SettingsChanged", "NoiseHeard", "Eliminated", "Toast" } do
		State[name] = Signal.new()
	end
	function State.Now()
		return workspace:GetServerTimeNow()
	end
	function State.RosterEntry(id)
		for _, entry in State.Round.roster do
			if entry.id == id then
				return entry
			end
		end
		return nil
	end
	local S = {
		State = State,
		Input = { Device = "Keyboard", DeviceChanged = Signal.new(), WantCrouch = false, WantSprint = false, presses = {} },
		Character = { Active = true, Stance = 2, Position = Vector3.new(0, 3, 0), Yaw = 0 },
		Camera = { Yaw = 0 },
		Listener = { Proximity = 0 },
		Replay = { ClipStarted = Signal.new(), ClipEnded = Signal.new(), Focus = Signal.new() },
		Tutorial = { StepChanged = Signal.new(), Finished = Signal.new() },
		Hud = Hud, Touch = Touch, Banner = Banner, GhostHud = GhostHud, TutorialHud = TutorialHud,
	}
	function S.Input:Press(action)
		table.insert(self.presses, action)
	end
	local order = { Hud, Touch, Banner, GhostHud, TutorialHud }
	for _, screen in order do
		screen:Init(S)
	end
	for _, screen in order do
		screen:Start()
	end
	rig = { S = S, State = State }
	function rig.phase(phase, seconds, me)
		local previous = State.Round.phase
		State.Round.phase = phase
		State.Round.endsAt = State.Now() + seconds
		State.RoundChanged:Fire(State.Round, previous)
		if me then
			State.Me.state = me
			State.MeChanged:Fire(State.Me)
		end
	end
	function rig.run(frames)
		for _ = 1, frames do
			for _, screen in order do
				screen:Step(1 / 60)
			end
			Kit.Step(1 / 60)
			task.wait(1 / 60)
		end
	end
	return rig
end

local tests = {}

tests["louder noises reach further along the trace"] = function()
	expectEq(Hud.Reach(0), 0)
	expect(Hud.Reach(7) > 0.2, "a crouched step must be visible")
	expect(Hud.Reach(48) > Hud.Reach(24))
	expect(Hud.Reach(500) <= 1)
end

tests["the price of the next step follows stance, floor and the weekly rule"] = function()
	expectEq(Hud.Carry(0, "Tile", nil), 0)
	expectNear(Hud.Carry(2, "Tile", nil), 24, 1e-6)
	expectNear(Hud.Carry(3, "Glass", nil), 48 * 2.6, 1e-6)
	expectNear(Hud.Carry(2, "Carpet", Modifiers.Resolve("GlassHouse")), 24 * 2.6, 1e-6)
	expectNear(Hud.Carry(2, "Tile", Modifiers.Resolve("HardOfHearing")), 36, 1e-6)
	expectEq(Hud.Carry(3, "Metal", nil, true), 0)
end

tests["bearings turn with the camera"] = function()
	local here = Vector3.new(0, 3, 0)
	expectNear(Hud.Bearing(here, 0, Vector3.new(0, 0, -10)), 0, 1e-6)
	expectNear(Hud.Bearing(here, 0, Vector3.new(10, 0, 0)), 0.25, 1e-6)
	expectNear(Hud.Bearing(here, 0, Vector3.new(-10, 0, 0)), -0.25, 1e-6)
	-- Facing west, something in the west is straight ahead.
	expectNear(Hud.Bearing(here, math.pi / 2, Vector3.new(-10, 0, 0)), 0, 1e-6)
end

tests["the elimination line names people and escapes them"] = function()
	local list = { [1] = { id = 1, name = "a<b", colour = 1 }, [2] = { id = 2, name = "Kit", colour = 2 } }
	local function find(id)
		return list[id]
	end
	local text = Hud.FeedText({ id = 1, by = 2, cause = "Strike" }, find, 9)
	expect(text:find("struck", 1, true) ~= nil)
	expect(text:find("a&lt;b", 1, true) ~= nil, text)
	expect(Hud.FeedText({ id = 2, cause = "Circle" }, find, 2):find(">you<", 1, true) ~= nil)
end

tests["touch controls are big enough and never overlap"] = function()
	local list = Touch.Layout()
	local grown = math.clamp(math.min(Kit.Viewport.X, Kit.Viewport.Y) / 375, 1, 1.45)
	local function place(entry)
		return Touch.Place(entry) / grown -- back to a 375 px tall phone
	end
	for i, a in list do
		expect(a.radius * 2 >= 44, a.name .. " is too small")
		local at = place(a)
		expect(at.X - a.radius >= 4 and at.Y - a.radius >= 4, a.name .. " leaves the screen")
		expect(at.X + a.radius < 300, a.name .. " reaches the joystick side")
		for j = i + 1, #list do
			local b = list[j]
			local gap = (at - place(b)).Magnitude - a.radius - b.radius
			expect(gap >= 7, ("%s and %s are %.1f px apart"):format(a.name, b.name, gap))
		end
	end
end

tests["a banner fits its column and its height"] = function()
	for _, lines in {
		{ { text = "FIND" }, { text = "EACH OTHER" } },
		{ { text = "ELIMINATED BY", cap = 60 }, { text = "WWWWWWWWWWWWWWWWWWWW", cap = 150 } },
		{ { text = "I", cap = 46 }, { text = "0.8", cap = 205 }, { text = "STUDS FROM DEATH", cap = 60 } },
	} do
		local placed, height = Banner.Lockup(lines, 376, 330)
		expect(height <= 330.5, "too tall: " .. height)
		for index, line in lines do
			expect(Banner.Width(line.text) * placed[index].scale <= 377, line.text .. " is too wide")
			if index > 1 then
				expect(placed[index].y + 25.5 * placed[index].scale > placed[index - 1].y + 80 * placed[index - 1].scale, "lines collide")
			end
		end
	end
end

tests["the replay number follows the recorded gap"] = function()
	local function frame(t, x)
		return { t = t, e = { { id = 1, pos = Vector3.zero }, { id = 2, pos = Vector3.new(x, 0, 0) } } }
	end
	local clip = { a = 1, b = 2, frames = { frame(0, 12.4), frame(1, 4.4) } }
	expectNear(Banner.GapAt(clip, 0), 10, 1e-6)
	expectNear(Banner.GapAt(clip, 0.5), 6, 1e-6)
	expectNear(Banner.GapAt(clip, 9), 2, 1e-6)
	expectEq(Banner.GapAt({ a = 1, b = 7, frames = clip.frames }, 0), nil)
end

tests["bets open, stick, and close"] = function()
	local round = { phase = "Hunt", roster = roster({ [2] = true, [3] = true, [4] = true }) }
	local ledger, entries = GhostHud.Ledger(round, 1, nil)
	expectEq(ledger, "Open")
	expectEq(#entries, 3)
	ledger, entries = GhostHud.Ledger(round, 1, 3)
	expectEq(ledger, "Placed")
	expectEq(entries[1].id, 3)
	expectEq((GhostHud.Ledger(round, 1, 6)), "Lost")
	round.phase = "Silence"
	expectEq((GhostHud.Ledger(round, 1, nil)), "Closed")
	expectEq((GhostHud.Ledger(round, 1, 3)), "Placed")
end

tests["the instruction decides which control is named"] = function()
	expectEq(TutorialHud.ControlFor("Throw a bottle. Go the other way."), "Throw")
	expectEq(TutorialHud.ControlFor("Walk"), "Walk")
	expectEq(TutorialHud.ControlFor("Stand still"), nil)
end

tests["a round runs through every screen"] = function()
	local r = screens()
	local State = r.State
	r.run(3)
	expect(not Hud.Gui.Enabled, "nothing of the HUD in the lobby")

	r.phase("Drop", 4, "Alive")
	r.run(5)
	expect(Hud.Gui.Enabled)
	expectEq(Banner:Current() and Banner:Current().key, "Drop")

	r.phase("Hunt", 180)
	State.NoiseHeard:Fire({ k = Config.Noise.Step, p = Vector3.zero, r = 24, c = 1, w = true, t = State.Now() })
	State.NoiseHeard:Fire({ k = Config.Noise.Clap, p = Vector3.new(20, 0, 0), r = 75, c = 3, t = State.Now() })
	State.Self.item = "Decoy"
	State.Self.clapReadyAt = State.Now() + 1
	State.SelfChanged:Fire(State.Self)
	r.S.Listener.Proximity = 0.7
	r.run(20)
	expectEq(Hud.ReadLeft.Text, "24")
	expect(Hud.Timer.Visible)

	State.Round.roster[4].alive = false
	State.Eliminated:Fire({ id = 4, by = 2, cause = "Strike", alive = 5 })
	State.NoiseHeard:Fire({ k = Config.Noise.Scream, p = Vector3.new(0, 0, 40), r = 95, c = 13, t = State.Now() })
	State.Self.outside = 1.2
	State.SelfChanged:Fire(State.Self)
	r.run(10)
	expect(Hud.Return.Visible)
	expect(Hud.Feed.Text:find("struck", 1, true) ~= nil)
	State.Self.outside = 0
	State.SelfChanged:Fire(State.Self)

	r.phase("Silence", 9)
	r.run(10)
	expect(Hud.Timer.Text:find(".", 1, true) ~= nil, "tenths near the end: " .. Hud.Timer.Text)
end

tests["my death takes the screen from whatever was on it"] = function()
	local r = screens()
	r.phase("Hunt", 100, "Alive")
	r.run(3)
	r.State.Eliminated:Fire({ id = 1, by = 2, cause = "Strike", alive = 4 })
	r.State.Round.roster[1].alive = false
	r.State.Me.state = "Ghost"
	r.State.MeChanged:Fire(r.State.Me)
	r.run(40)
	expectEq(Banner:Current() and Banner:Current().key, "Dead")
	r.run(110)
	expect(not Hud.Gui.Enabled, "the living HUD has dropped away")
	expect(GhostHud.Gui.Enabled)
	expectEq(GhostHud._ledger, "Open")
end

tests["steady play creates no instances"] = function()
	local r = screens()
	r.State.Round.roster = roster()
	r.phase("Hunt", 100, "Alive")
	r.S.Listener.Proximity = 0.5
	r.State.Self.outside = 1
	r.State.SelfChanged:Fire(r.State.Self)
	r.run(30)
	local gui = Players.LocalPlayer.PlayerGui
	local before = #gui:GetDescendants()
	for _ = 1, 6 do
		r.State.NoiseHeard:Fire({ k = 1, p = Vector3.zero, r = 48, c = 1, w = true, t = 0 })
		r.State.NoiseHeard:Fire({ k = 1, p = Vector3.new(8, 0, 0), r = 24, c = 5, t = 0 })
		r.run(8)
	end
	expectEq(#gui:GetDescendants(), before)
	r.S.Listener.Proximity = 0
	r.State.Self.outside = 0
end

tests["the near miss counts down and freezes"] = function()
	local r = screens()
	r.phase("Replay", 13)
	local function frame(t, x)
		return { t = t, e = { { id = 1, pos = Vector3.zero }, { id = 2, pos = Vector3.new(x, 0, 0) } } }
	end
	local clip = {
		kind = "NearMiss", a = 1, b = 2, focus = 1, distance = 0.8, duration = 2,
		actors = { { id = 1, name = "Mara", colour = 3 }, { id = 2, name = "Kit", colour = 2 } },
		frames = { frame(0, 12.4), frame(1, 3.2), frame(2, 9) }, noises = {},
	}
	r.S.Replay.ClipStarted:Fire(clip)
	r.run(40)
	local now = Banner:Current()
	expectEq(now and now.key, "Clip")
	expect(now.number ~= "0.8", "still counting")
	r.S.Replay.Focus:Fire(clip)
	r.run(2)
	expectEq(now.number, "0.8")
	r.S.Replay.ClipEnded:Fire(clip)
	r.run(30)
	expect(Banner:Current() ~= now)
end

tests["touch buttons press and the tutorial speaks"] = function()
	local r = screens()
	r.S.Input.Device = "Touch"
	r.S.Input.DeviceChanged:Fire("Touch")
	r.phase("Hunt", 100, "Tutorial")
	r.run(4)
	expect(Touch.Gui.Enabled)
	Touch:_press(Touch.Controls.Crouch)
	expectEq(r.S.Input.presses[#r.S.Input.presses], "CrouchToggle")
	r.S.Tutorial.StepChanged:Fire(3, "Throw a bottle")
	r.run(4)
	expectEq(Touch._hint, "Throw")
	expect(TutorialHud.Gui.Enabled)
end

return tests
