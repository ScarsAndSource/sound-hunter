--!nonstrict
-- The real controllers on the real corridor, with the server replaced by a list of what was sent to it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Codec = require(Shared.Codec)
local Config = require(Shared.Config)
local MapKit = require(Shared.MapKit)
local Net = require(Shared.Net)
local scripts = Players.LocalPlayer and Players.LocalPlayer:FindFirstChild("PlayerScripts")
local Client = (scripts and scripts:FindFirstChild("Client")) or game:GetService("StarterPlayer").StarterPlayerScripts.Client
local ORDER = { "Audio", "World", "Echo", "Phantoms", "Input", "Character", "Camera", "Listener", "Zone", "Lobby", "Ghost", "Replay", "Tutorial" }

local S
local sent = {}
local walk = Vector3.zero

local function boot()
	if S then
		return S
	end
	Net.Fire = function(name, ...)
		table.insert(sent, { name, ... })
	end
	S = { State = require(Client.State) }
	for _, name in ORDER do
		S[name] = require(Client.Controllers[name])
	end
	for _, name in ORDER do
		S[name]:Init(S)
	end
	local data = MapKit.Get("Corridor")
	if not workspace:FindFirstChild("Map") then
		MapKit.Build(data, workspace)
		workspace.Map:SetAttribute("MapId", "Corridor")
	end
	for _, name in ORDER do
		S[name]:Start()
	end
	S.Input.MoveVector = function()
		return walk
	end
	return S
end

local function run(seconds, each)
	local steps = math.ceil(seconds * 30)
	for _ = 1, steps do
		task.wait(1 / 30)
		for _, name in ORDER do
			if S[name].Step then
				S[name]:Step(1 / 30)
			end
		end
		if each and each() then
			return true
		end
	end
	return false
end

local function count(name, action)
	local total = 0
	for _, entry in sent do
		if entry[1] == name and (action == nil or entry[2] == action) then
			total += 1
		end
	end
	return total
end

local function round(phase, left)
	local previous = S.State.Round.phase
	S.State.Round = {
		phase = phase, endsAt = S.State.Now() + (left or 60), modifier = "None", map = "School", alive = 3, total = 3, round = 1,
		roster = {
			{ id = 1, name = "Me", colour = 1, alive = true }, { id = 2, name = "B", colour = 2, alive = true }, { id = 3, name = "C", colour = 5, alive = true },
		},
	}
	S.State.RoundChanged:Fire(S.State.Round, previous)
end

local function place(state, pos)
	S.State.SetMe({ id = 1, state = state, colour = 1 }, { id = 1, state = state, colour = 1, pos = pos, yaw = 0 })
end

local START = MapKit.Get("Corridor").marks.start + Vector3.new(0, Config.Body.RootHeight, 0)

return {
	["the lobby counts down in sand and lets the menu side stay empty"] = function()
		boot()
		place("Lobby")
		round("Lobby", 6)
		run(0.5)
		expect(S.Lobby.Shown)
		expectEq(S.Camera.Mode, "Lobby")
		S.State.LobbyPing:Fire(2)
		-- Composition on a 16:9 screen: the plate sits right of centre and nobody stands under the menu.
		local frame, fov = S.Lobby:View(0)
		local size = workspace.CurrentCamera.ViewportSize
		local tall = math.tan(math.rad(fov / 2))
		local function across(point)
			local at = frame:PointToObjectSpace(point)
			return 0.5 + 0.5 * at.X / -at.Z / (tall * size.X / size.Y)
		end
		local plate = across(Config.LobbyOrigin + Vector3.new(0, 3.3, 0))
		expect(plate > 0.62 and plate < 0.75, "plate at " .. plate)
		for turn = 1, 12 do
			local angle = turn / 12 * 2 * math.pi
			local x = across(Config.LobbyOrigin + Vector3.new(math.sin(angle) * 9.4, 3, math.cos(angle) * 9.4))
			expect(x > 0.4 and x < 1, "guest at " .. x)
		end
		-- The camera swings like a pendulum. Nothing in the room may come close to it anywhere along the way.
		local solid = 0
		for _, part in workspace.Lobby.Chamber:GetChildren() do
			if part:IsA("BasePart") and part.Transparency < 1 then
				solid += 1
				for step = -6, 6 do
					local angle = step / 6 * 0.6
					local eye = Config.LobbyOrigin + Vector3.new(math.sin(angle) * 31, frame.Position.Y, math.cos(angle) * 31)
					local at, half = part.CFrame:PointToObjectSpace(eye), part.Size / 2
					local gap = Vector3.new(math.max(math.abs(at.X) - half.X, 0), math.max(math.abs(at.Y) - half.Y, 0), math.max(math.abs(at.Z) - half.Z, 0))
					expect(gap.Magnitude > 4, part.Name .. " in front of the lens")
				end
			end
		end
		expect(solid > 100, "the room is furnished")
		local writing = workspace.Lobby.Chamber.Blackboard.Lines
		expectEq(#writing:GetChildren(), 20, "lines on the board")
		local seen = {}
		run(5.9, function()
			if S.Lobby.Digit then
				seen[S.Lobby.Digit] = true
			end
			return false
		end)
		for digit = 1, 5 do
			expect(seen[digit], "missing digit " .. digit)
		end
	end,
	["a spawned body is held for the drop, walks when live and reports it"] = function()
		boot()
		round("Drop", 1)
		place("Alive", START)
		walk = Vector3.new(0, 0, -1)
		run(0.8)
		expect(S.Character.Active)
		expect(S.Character.Rig.Root.Anchored, "the body moved during the drop")
		expectNear(S.Character.Position, START, 0.01)
		expect(Players.LocalPlayer.Character == S.Character.Rig.Model)
		expectEq(S.Camera.Mode, "Follow")
		expect(not S.Lobby.Shown)
		round("Hunt", 100)
		table.clear(sent)
		run(0.5)
		walk = Vector3.zero
		expect((S.Character.Position - START).Magnitude > 2.5, "the body did not walk")
		expect(not S.Character.Rig.Root.Anchored)
		expect(count("Move") >= 5 and count("Move") <= 14, "moves " .. count("Move"))
	end,
	["corrections move the body, and falling out of the world does not last"] = function()
		boot()
		S.State.Corrected:Fire(START + Vector3.new(4, 0, 0))
		run(0.1)
		expectNear(S.Character.Position.X, START.X + 4, 0.5)
		S.Character.Rig.Root.CFrame = CFrame.new(START - Vector3.new(0, 60, 0))
		run(1)
		expect(S.Character.Position.Y > START.Y - 5, "still falling at " .. S.Character.Position.Y)
	end,
	["presses are gated before they reach the server"] = function()
		boot()
		S.State.MergeSelf({ bottles = 1, item = false, clapReadyAt = 0, strikeReadyAt = 0 })
		table.clear(sent)
		S.Input:Press("Strike")
		S.Input:Press("Strike")
		S.Input:Press("Throw")
		S.Input:Press("Throw")
		S.Input:Press("Item")
		expectEq(count("Act", "Strike"), 1)
		expectEq(count("Act", "Throw"), 1)
		expectEq(count("Act", "UseItem"), 0)
		S.Input:Press("SprintToggle")
		expect(S.Input.WantSprint)
		S.Input:Press("CrouchToggle")
		expect(S.Input.WantCrouch and not S.Input.WantSprint)
		S.Input:Press("CrouchToggle")
	end,
	["death turns to sand, then to the view from above"] = function()
		boot()
		place("Ghost", S.Character.Position)
		run(0.4)
		expect(not S.Character.Active)
		expectEq(S.Camera.Mode, "Follow")
		run(1.2)
		expectEq(S.Camera.Mode, "Ghost")
		expect(S.Ghost.Shown)
		for step = 1, 6 do
			S.State.Snapshot:Fire(Codec.Encode(S.State.Now(), {
				{ id = 2, pos = START + Vector3.new(step, 0, 0), yaw = 0, stance = 2 },
				{ id = 255, pos = START + Vector3.new(20, 0, 0), yaw = 0, stance = 2 },
			}))
			run(0.09)
		end
		expect(S.Ghost.Bodies[2] and S.Ghost.Bodies[255])
		S.State.MergeSelf({ fakes = 2 })
		table.clear(sent)
		expect(S.Ghost:PlaceFake(START))
		expect(not S.Ghost:PlaceFake(START), "the cooldown was ignored")
		expectEq(count("Act", "GhostNoise"), 1)
		expect(S.World.CeilingsHidden)
		S.Ghost:Follow(2)
		expectEq(S.Ghost.Following, 2)
	end,
	["the tutorial can be finished"] = function()
		boot()
		round("Lobby", 60)
		place("Lobby")
		run(0.2)
		expect(not S.Ghost.Shown)
		expect(next(S.Ghost.Bodies) == nil)
		expect(not S.World.CeilingsHidden, "ceilings must come back for the next round")
		table.clear(sent)
		S.Tutorial:Begin()
		expectEq(count("Act", "EnterTutorial"), 1)
		place("Tutorial")
		run(0.3)
		expect(S.Tutorial.Running)
		expectEq(S.Tutorial.Current, 1)
		local marks = MapKit.Get("Corridor").marks
		local root = Vector3.new(0, Config.Body.RootHeight, 0)
		walk = Vector3.new(0, 0, -1) -- the camera starts out looking down the corridor
		expect(run(8, function()
			return S.Tutorial.Current == 2
		end), "stuck on the walk at " .. S.Character.Position.X)
		walk = Vector3.zero
		S.Character:Teleport(marks.stop + root)
		run(0.2)
		expect(run(12, function()
			return S.Tutorial.Current == 3
		end), "the Listener never passed")
		expect(S.State.Self.bottles > 0)
		S.Camera.Aim = Vector3.new(-1, 0.3, 0).Unit
		expect(S.Tutorial:Act("Throw"))
		expect(run(60, function()
			return S.Tutorial.Current == 4
		end), "the throw led nowhere")
		S.Character:Teleport(marks.exit + root)
		run(3)
		expectEq(count("Act", "TutorialDone"), 1)
		expect(count("Act", "LeaveTutorial") >= 1)
		place("Lobby")
		run(0.2)
		expect(not S.Tutorial.Running and not S.Character.Active)
		expect(S.World.Folder == workspace.Map)
		expect(not workspace:FindFirstChild("TutorialMap"))
	end,
	["skipping works at any moment"] = function()
		boot()
		place("Tutorial")
		run(0.2)
		table.clear(sent)
		S.Tutorial:Skip()
		run(0.2)
		expectEq(count("Act", "LeaveTutorial"), 1)
		place("Lobby")
		run(0.1)
		expect(not S.Tutorial.Running)
	end,
}
