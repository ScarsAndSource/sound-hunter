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
}
