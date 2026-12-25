--!nonstrict
-- The layer that closes in, and the moment it closes.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Signal = require(Shared.Signal)
local player = game:GetService("Players").LocalPlayer
local scripts = player and player:FindFirstChild("PlayerScripts")
local UI = ((scripts and scripts:FindFirstChild("Client")) or game:GetService("StarterPlayer").StarterPlayerScripts.Client).UI
local Dread = require(UI.Dread)
local Kit = require(UI.Kit)

local State = { Round = { phase = "Hunt" }, Me = { id = 1, state = "Alive" }, NoiseHeard = Signal.new(), Eliminated = Signal.new(), RoundChanged = Signal.new() }
local S = { State = State, Listener = { Proximity = 0 } }
local started = false
local function begin()
	if not started then
		started = true
		Dread:Init(S)
		Dread:Start()
	end
	Kit.ReducedFlash = false
	State.Round.phase, State.Me.state = "Hunt", "Alive"
end
local function run(seconds)
	for _ = 1, math.ceil(seconds * 60) do
		Dread:Step(1 / 60)
	end
end

return {
	["the dark comes in as it comes nearer, and never covers the middle"] = function()
		begin()
		S.Listener.Proximity = 0
		run(3)
		local far = Dread.Edges[1].frame.Size.X.Scale
		S.Listener.Proximity = 1
		run(1)
		local near = Dread.Edges[1].frame.Size.X.Scale
		expect(near > far)
		State.NoiseHeard:Fire({ k = Config.Noise.Scream })
		State.NoiseHeard:Fire({ k = Config.Noise.Elim })
		run(1 / 60)
		expect(Dread.Edges[1].frame.Size.X.Scale < 0.56, "too much of the screen is gone")
		S.Listener.Proximity = 0
	end,
	["only the Listener bites, it lets go, and it is over quickly"] = function()
		begin()
		State.Eliminated:Fire({ id = 1, by = 2, cause = "Strike" })
		expect(not Dread.Biting)
		State.Eliminated:Fire({ id = 3, cause = "Listener" })
		expect(not Dread.Biting, "that was somebody else")
		State.Eliminated:Fire({ id = 1, cause = "Listener" })
		expect(Dread.Biting and Dread.BiteGui.Enabled)
		run(0.4)
		expect(Dread.Black.BackgroundTransparency < 0.05, "black while it is shut")
		run(1)
		expect(not Dread.Biting and not Dread.BiteGui.Enabled)
	end,
	["how it found you decides how it ends"] = function()
		begin()
		workspace.CurrentCamera.CFrame = CFrame.lookAt(Vector3.new(0, 5, 8), Vector3.new(0, 5, 0)) -- looking along -Z
		S.Character = { Position = Vector3.zero, Stance = Config.Stance.Walk }
		local function caught(at, stance, looming)
			S.Listener.LastHeard, S.Listener.Quiet, S.Listener.Looming = at, 0.1, looming
			S.Character.Stance = stance
			run(0.1)
			State.Eliminated:Fire({ id = 1, cause = "Listener" })
			local kind = Dread.Kind
			run(0.15)
			expect(Dread.Mouth.Visible, kind)
			run(2)
			expect(not Dread.Biting, kind .. " lets go")
			S.Listener.Looming = false
			S.Listener.Quiet = 100
			run(0.1)
			return kind
		end
		expectEq(caught(Vector3.new(0, 0, -10), Config.Stance.Walk, false), "Mouth")
		expectEq(caught(Vector3.new(0, 0, 10), Config.Stance.Walk, false), "Hands")
		expectEq(caught(Vector3.new(0, 0, -10), Config.Stance.Sprint, false), "Drag")
		expectEq(caught(Vector3.new(0, 0, -3), Config.Stance.Walk, true), "Swallow")
		S.Character = nil
	end,
	["the red is on the side it was heard, and it says what to do"] = function()
		begin()
		workspace.CurrentCamera.CFrame = CFrame.lookAt(Vector3.new(0, 5, 8), Vector3.new(0, 5, 0))
		S.Character = { Position = Vector3.zero, Stance = 0 }
		S.Listener.Proximity, S.Listener.Quiet, S.Listener.LastHeard = 0.8, 0.2, Vector3.new(12, 0, 0)
		run(1)
		local clear = {}
		for index, cue in Dread.Cues do
			clear[index] = cue.edge.frame.BackgroundTransparency
		end
		expect(clear[2] < 0.6, "right") -- ahead, right, behind, left
		expect(clear[4] > 0.98 and clear[3] > 0.9 and clear[1] > 0.9, "nowhere else")
		expect(not Dread.Order.Instance.Visible)
		S.Listener.Looming = true
		run(0.1)
		expect(Dread.Order.Instance.Visible)
		S.Listener.Looming, S.Listener.Proximity, S.Listener.LastHeard, S.Listener.Quiet = false, 0, nil, nil
		run(3)
		expect(not Dread.Order.Instance.Visible and Dread.Cues[2].edge.frame.BackgroundTransparency > 0.98)
		S.Character = nil
	end,
	["with a bottle in your hand it says there is another way, three times at most"] = function()
		begin()
		local said = 0
		for try = 1, 5 do
			State.Self = { bottles = if try == 1 then 0 else 1 }
			S.Listener.Looming = true
			run(1.5)
			local shown = Dread.Word.TextTransparency < 0.1
			expect(not shown or Dread.Word.Text:find("bottle"))
			expect(try > 1 or not shown, "there is nothing to throw")
			said += if shown then 1 else 0
			S.Listener.Looming = false
			run(0.2)
			expect(Dread.Word.TextTransparency > 0.95, "gone with it")
		end
		expectEq(said, 3)
		State.Self = nil
	end,
	["inside a cupboard you look out between slats, never through the middle"] = function()
		begin()
		S.House = { Inside = { yaw = 0 }, Hidden = false }
		run(1)
		for _, slat in Dread.Slats do
			local y = slat.Position.Y.Scale
			expect(slat.BackgroundTransparency < 0.2, "a slat is missing")
			expect(math.abs(y - 0.5) > 0.2, "the middle has to stay clear")
		end
		expect(Dread.Word.Text:find("Stand still"))
		S.House.Hidden = true
		run(0.2)
		expect(Dread.Word.Text:find("Hidden") and Dread.Word.TextTransparency < 0.1)
		run(4)
		expect(Dread.Word.TextTransparency > 0.95, "said once")
		S.House.Inside, S.House.Hidden = nil, false
		run(2)
		expect(Dread.Slats[1].BackgroundTransparency > 0.95)
		S.House = nil
	end,
	["less movement means a fade instead of teeth"] = function()
		begin()
		Kit.ReducedFlash = true
		Dread:Bite()
		run(0.1)
		expect(not Dread.Mouth.Visible)
		run(2)
		Kit.ReducedFlash = false
	end,
	["it stays out of the lobby"] = function()
		begin()
		State.Round.phase, State.Me.state = "Lobby", "Lobby"
		run(4)
		expect(not Dread.Gui.Enabled)
	end,
	["captions say what and where, and only when asked"] = function()
		begin()
		local Captions = require(UI.Captions)
		local here = Vector3.new(0, 3, 0)
		expectEq(Captions.Where(here, 0, Vector3.new(0, 0, -30)), "ahead")
		expectEq(Captions.Where(here, 0, Vector3.new(30, 0, 0)), "right")
		expectEq(Captions.Where(here, 0, Vector3.new(0, 0, 60)), "behind, far")
		expectEq(Captions.Where(here, 0, Vector3.new(-9, 0, 0)), "left, close")
		State.Settings = { captions = false }
		S.Character = { Active = true, Position = here }
		S.Camera = { Yaw = 0 }
		Captions:Init(S)
		Captions:Start()
		State.NoiseHeard:Fire({ k = Config.Noise.ListenerStep, f = "Click", p = Vector3.new(0, 0, -30), r = 34, c = 13 })
		Captions:Step(1 / 60)
		expect(not Captions.Gui.Enabled)
		State.Settings.captions = true
		State.NoiseHeard:Fire({ k = Config.Noise.ListenerStep, f = "Click", p = Vector3.new(0, 0, -30), r = 34, c = 13 })
		State.NoiseHeard:Fire({ k = Config.Noise.Clap, p = Vector3.new(30, 0, 0), r = 75, c = 2, w = true })
		Captions:Step(1 / 60)
		local shown = {}
		for _, line in Captions._lines do
			if line.label.Visible then
				table.insert(shown, line.label.Text)
			end
		end
		expectEq(shown, { "It clicks, searching  (ahead)" })
		State.Settings, S.Character, S.Camera = nil, nil, nil
	end,
}
