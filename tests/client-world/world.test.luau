--!nonstrict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Signal = require(Shared.Signal)
local MapKit = require(Shared.MapKit)
local Palette = require(Shared.Palette)

local player = Players.LocalPlayer
local scripts = player and player:FindFirstChild("PlayerScripts")
local Client = (scripts and scripts:FindFirstChild("Client")) or game:GetService("StarterPlayer").StarterPlayerScripts.Client
local Ring = require(Client.World.Ring)
local Ramp = require(Client.World.Ramp)
local Rig = require(Client.World.Rig)
local Marks = require(Client.World.Marks)
local Quality = require(Client.World.Quality)

local KIND = Config.Noise
local ORDER = { "Audio", "World", "Echo", "Phantoms", "Listener", "House", "Zone", "Replay" }

local data = {
	id = "Test",
	bounds = { min = Vector3.new(-60, 0, -60), max = Vector3.new(60, 14, 60) },
	boxes = {
		{ cf = CFrame.new(0, -0.5, 0), size = Vector3.new(120, 1, 120), surface = "Tile", kind = "floor", lit = Color3.new(0.6, 0.5, 0.4) },
		{ cf = CFrame.new(0, 13, 0), size = Vector3.new(120, 1, 120), surface = "Tile", kind = "ceiling", lit = Color3.new(0.9, 0.9, 0.9) },
		{ cf = CFrame.new(20, 6, 0), size = Vector3.new(1, 12, 40), surface = "Concrete", kind = "wall", lit = Color3.new(0.3, 0.5, 0.4) },
	},
	hides = { { pos = Vector3.new(-40, 0, 40), front = Vector3.new(-36, 0, 40), yaw = 0 } },
	doors = { { hinge = Vector3.new(-20, 0, -10), along = Vector3.new(1, 0, 0), into = Vector3.new(0, 0, 1) } },
	lamps = { { pivot = Vector3.new(-10, 12.5, 10), drop = 3, boxes = {} } },
	rooms = { { name = "Hall", min = Vector3.new(-60, 0, -60), max = Vector3.new(60, 12, 60) } },
}

local rig
local function world()
	if rig then
		return rig
	end
	local State = {
		Round = { phase = "Hunt", endsAt = 0, modifier = "None", alive = 6, total = 6, roster = {} },
		Me = { id = 1, state = "Alive", colour = 1 },
		Self = {},
		Settings = { quality = "High", reducedFlash = false, volume = 1, palette = "Normal", cameraShake = 1 },
	}
	for _, name in { "RoundChanged", "MeChanged", "SettingsChanged", "ZoneChanged", "NoiseHeard", "Eliminated", "ReplayReady" } do
		State[name] = Signal.new()
	end
	function State.Now()
		return workspace:GetServerTimeNow()
	end
	local S = {
		State = State,
		Character = { Active = true, Position = Vector3.new(0, 3, 0) },
		Camera = { Mode = "Follow" },
	}
	function S.Camera:SetMode(mode)
		self.Mode = mode
	end
	function S.Camera:Shake() end
	for _, name in ORDER do
		S[name] = require(Client.Controllers[name])
	end
	for _, name in ORDER do
		S[name]:Init(S)
	end
	for _, name in ORDER do
		S[name]:Start()
	end
	local folder = MapKit.Build(data, workspace)
	folder.Name = "TestMap"
	S.World:Load(data, folder)
	-- A dense field of edges, far more than the pool holds.
	local segments = {}
	for x = -40, 40, 2 do
		for z = -40, 40, 2 do
			local a = Vector3.new(x, 0, z)
			table.insert(segments, { a = a, b = a + Vector3.new(0, 4, 0), mid = a + Vector3.new(0, 2, 0), hazard = x == 0, box = 1 })
		end
	end
	S.Echo:SetSegments(segments)
	workspace.CurrentCamera.CFrame = CFrame.lookAt(Vector3.new(0, 6, 12), Vector3.new(0, 3, 0))
	rig = { S = S, State = State, folder = folder }
	function rig.run(seconds, each)
		for _ = 1, math.ceil(seconds * 60) do
			for _, name in ORDER do
				S[name]:Step(1 / 60)
			end
			if each then
				each()
			end
		end
	end
	function rig.phase(phase, seconds)
		local previous = State.Round.phase
		State.Round.phase = phase
		State.Round.endsAt = State.Now() + (seconds or 10)
		State.RoundChanged:Fire(State.Round, previous)
	end
	return rig
end

local function noise(kind, extra)
	local event = { k = kind, p = Vector3.new(0, 0, 0), r = 45, c = 2, y = 0, s = 2, f = "Tile", t = 0 }
	for key, value in extra or {} do
		event[key] = value
	end
	return event
end

local function clip(kind)
	local frames = {}
	for index = 0, 60 do
		local t = index / 12
		local entries = {
			{ id = 1, pos = Vector3.new(-10 + 2 * t, 3, 0), yaw = -math.pi / 2, stance = 2 },
			{ id = 2, pos = Vector3.new(10 - 2 * t, 3, 1), yaw = math.pi / 2, stance = 1 },
			{ id = 255, pos = Vector3.new(0, 3, -20), yaw = 3.1, stance = 0 },
		}
		if kind == "FinalKill" and t > 4 then
			table.remove(entries, 1)
		end
		table.insert(frames, { t = t, e = entries })
	end
	return {
		kind = kind, a = 1, b = 2, focus = 4, distance = 2, duration = 5, frames = frames,
		actors = { { id = 1, name = "A", colour = 1 }, { id = 2, name = "B", colour = 2 }, { id = 255, name = "L", colour = 13 } },
		noises = { { t = 3.98, k = KIND.Strike, p = Vector3.new(2, 0, 1), r = 45, c = 2 } },
	}
end

return {
	["four beams make a circle"] = function()
		local ring = Ring.new(workspace)
		ring:Place(Vector3.zero, 0, ColorSequence.new(Color3.new(1, 1, 1)))
		ring:Set(20, 0, 0)
		local host = ring.Host.CFrame
		local count = 0
		for _, beam in ring.Host:GetChildren() do
			if beam:IsA("Beam") then
				count += 1
				local a, b = host * beam.Attachment0.CFrame, host * beam.Attachment1.CFrame
				local p0, p3 = a.Position, b.Position
				local p1, p2 = p0 + a.RightVector * beam.CurveSize0, p3 - b.RightVector * beam.CurveSize1
				for step = 0, 10 do
					local t = step / 10
					local u = 1 - t
					local point = p0 * u ^ 3 + p1 * 3 * u * u * t + p2 * 3 * u * t * t + p3 * t ^ 3
					expectNear(point.Magnitude, 20, 0.02, "on the circle")
					expectNear(point.Y, 0, 1e-3, "flat")
				end
			end
		end
		expectEq(count, 4)
		expectNear(Ring.Kappa(4), 0.5523, 1e-4)
		ring:Destroy()
	end,

	["a crescent faces the way the body faces"] = function()
		local ring = Ring.new(workspace)
		local yaw = 0.7
		ring:Place(Vector3.zero, yaw, ColorSequence.new(Color3.new(1, 1, 1)), 2)
		ring:Set(10, 0, 0)
		local sum, enabled = Vector3.zero, 0
		for _, beam in ring.Host:GetChildren() do
			if beam:IsA("Beam") and beam.Enabled then
				enabled += 1
				sum += (ring.Host.CFrame * beam.Attachment0.CFrame).Position + (ring.Host.CFrame * beam.Attachment1.CFrame).Position
			end
		end
		expectEq(enabled, 2)
		expect(sum.Unit:Dot(Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))) > 0.99, "front half")
		ring:Destroy()
	end,

	["ramps end in black and start brightest"] = function()
		local ramp = Ramp.Get(3, 1)
		expectEq(#ramp, Ramp.Steps)
		expectNear(ramp[Ramp.Steps].R + ramp[Ramp.Steps].G + ramp[Ramp.Steps].B, 0, 1e-6)
		for step = 2, Ramp.Steps do
			local before, now = ramp[step - 1], ramp[step]
			expect(now.R + now.G + now.B <= before.R + before.G + before.B, "never brightens")
		end
	end,

	["a ping lights edges, never past the pool, then goes out"] = function()
		local r = world()
		local Echo = r.S.Echo
		Echo:Clear()
		local peakEdges, peakRings = 0, 0
		local function watch()
			local stats = Echo:Stats()
			peakEdges, peakRings = math.max(peakEdges, stats.edges), math.max(peakRings, stats.rings)
			expect(stats.edges <= stats.edgePool and stats.edgePool <= Config.Echo.PoolHigh, "edge pool")
			expect(stats.rings <= stats.ringPool and stats.ringPool <= Config.Echo.RingsHigh, "ring pool")
		end
		for round = 1, 12 do
			for _, kind in KIND do
				r.State.NoiseHeard:Fire(noise(kind, { p = Vector3.new(round * 3 - 18, 0, 0), r = 70, c = round }))
			end
			r.run(0.1, watch)
		end
		expect(peakEdges > 200, "edges light up: " .. peakEdges)
		expect(peakRings > 10, "rings run: " .. peakRings)
		r.run(8, watch)
		local stats = Echo:Stats()
		expectEq(stats.edges, 0)
		expectEq(stats.rings, 0)
		expectEq(stats.waves, 0)
		expectEq(stats.marks, 0)
		for _, part in Echo.Folder:GetChildren() do
			if part.Name == "Edge" then
				expect(part.Position.Y > 1000, "parked")
			end
		end
	end,

	["edges light in the order the wave reaches them"] = function()
		local r = world()
		local Echo = r.S.Echo
		Echo:Clear()
		Echo:Ping(noise(KIND.Clap, { r = 40 }))
		r.run(0.1)
		local early = 0
		for _, part in Echo.Folder:GetChildren() do
			if part.Name == "Edge" and part.Position.Y < 1000 then
				early += 1
				expect(part.Position.Magnitude < 0.15 * Config.Echo.WaveSpeed + 4, "ahead of the wave")
			end
		end
		expect(early > 0)
		r.run(0.2)
		expect(Echo:Stats().edges > early)
		Echo:Clear()
		expectEq(Echo:Stats().edges, 0)
	end,

	["a sound lands on what it can reach, in order, and leaves nothing behind"] = function()
		local r = world()
		local Echo = r.S.Echo
		Echo:Clear()
		local function lit()
			local list = {}
			for _, part in Echo.Folder:GetChildren() do
				if part.Name == "Dash" and part.Position.Y < 1000 then
					table.insert(list, part.Position)
				end
			end
			return list
		end
		Echo:Ping(noise(KIND.Clap, { r = 60 }))
		r.run(0.12)
		local early = lit()
		expect(#early > 10, "nothing near was lit: " .. #early)
		for _, at in early do
			expect((at - Vector3.new(0, 1.7, 0)).Magnitude < 0.16 * Config.Echo.WaveSpeed + 1, "ahead of the front")
		end
		r.run(0.4)
		local late = lit()
		expect(#late > #early)
		for _, at in late do
			-- The test map has a wall at x = 20, from z = -20 to 20. Nothing straight behind it can have heard.
			expect(not (at.X > 21 and math.abs(at.Z) < 6 and at.Y < 11), "through the wall")
		end
		r.run(6)
		expectEq(#lit(), 0)
		expectEq(Echo:Stats().dashes, 0)
	end,

	["low quality shrinks every pool"] = function()
		local r = world()
		r.State.Settings.quality = "Low"
		r.State.SettingsChanged:Fire(r.State.Settings)
		local stats = r.S.Echo:Stats()
		expectEq(stats.edgePool, Config.Echo.PoolLow)
		expectEq(stats.ringPool, Config.Echo.RingsLow)
		local _, phantoms = r.S.Phantoms:Count()
		expectEq(phantoms, 4)
		r.State.NoiseHeard:Fire(noise(KIND.Clap))
		r.run(0.5)
		r.State.Settings.quality = "High"
		r.State.SettingsChanged:Fire(r.State.Settings)
		expectEq(r.S.Echo:Stats().edgePool, Config.Echo.PoolHigh)
		r.State.Settings.quality = "Auto"
		r.State.SettingsChanged:Fire(r.State.Settings)
		local before = Quality.Level
		for _ = 1, 200 do
			Quality.Step(1 / 20)
		end
		expect(Quality.Level < before, "steps down when slow")
		r.State.Settings.quality = "High"
		r.State.SettingsChanged:Fire(r.State.Settings)
	end,

	["feet reach the ground through the whole stride"] = function()
		for _, kind in { "Person", "Listener" } do
			local leg = Rig.Leg[kind]
			for step = 0, 20 do
				local forward = -1 + step / 10
				local down = leg[3] * 0.85
				local thigh, knee = Rig.SolveLeg(leg[1], leg[2], forward, down)
				local shin = thigh + knee
				expectNear(math.sin(thigh) * leg[1] + math.sin(shin) * leg[2], forward, 1e-4, "forward")
				expectNear(math.cos(thigh) * leg[1] + math.cos(shin) * leg[2], down, 1e-4, "down")
				expect(knee <= 0, "knees bend backwards only")
			end
		end
	end,

	["rigs stand on the floor, facing their yaw, in both modes"] = function()
		world()
		for _, make in { "NewRig", "NewListenerRig" } do
			local body = if make == "NewRig" then rig.S.Phantoms.NewRig(4, {}) else rig.S.Phantoms.NewListenerRig({})
			expectEq(body.Root.Size, Vector3.new(2, 2, 1))
			expect(body.Model:FindFirstChild("Head"), "has a Head")
			expect(#body.Model:GetDescendants() > 20)
			body:Pose(CFrame.new(5, 3, 5), 0, 0, 0)
			local low, high = math.huge, -math.huge
			for _, part in body.Model:GetDescendants() do
				if part:IsA("BasePart") and part ~= body.Root then
					expect(part.Anchored and not part.CanCollide)
					low, high = math.min(low, part.Position.Y), math.max(high, part.Position.Y)
				end
			end
			expect(low > 0 and low < 2, "feet near the floor: " .. low)
			local wanted = if make == "NewRig" then 5 else 7.5
			expect(high > wanted - 1 and high < wanted + 2, "height: " .. high)
			body:Act("Strike")
			for _ = 1, 40 do
				body:Pose(CFrame.new(5, 3, 5), 3, 19, 1 / 60)
			end
			body:SetGlow(0.4)
			body:Dissolve(0.5)
			body:Destroy()
		end
	end,

	["motors and direct frames give the same body"] = function()
		world()
		local a = rig.S.Phantoms.NewRig(1, {})
		for index, entry in a._motors do
			local motor = entry.motor
			expect(motor.Part0 and motor.Part1, "connected " .. index)
		end
		local first = a._motors[2]
		local chest = a.Root.CFrame * a._motors[1].motor.C0 * a._motors[1].motor.C1:Inverse()
		local byMotor = chest * first.motor.C0 * first.motor.C1:Inverse()
		local mainPart = first.motor.Part1
		a:Pose(a.Root.CFrame, 0, 0, 0)
		expectNear(byMotor.Position, mainPart.Position, 0.05)
		a:Destroy()
	end,

	["silhouettes are pooled, skip yourself, and dissolve"] = function()
		local r = world()
		local Phantoms = r.S.Phantoms
		Phantoms:Clear()
		r.State.NoiseHeard:Fire(noise(KIND.Step, { w = true }))
		expectEq(Phantoms:Count(), 0)
		for index = 1, 30 do
			r.State.NoiseHeard:Fire(noise(KIND.Step, { c = index % 8 + 1, p = Vector3.new(index, 0, 0) }))
		end
		local live, size = Phantoms:Count()
		expect(live == size and size <= 8)
		r.run(1.2)
		expectEq(Phantoms:Count(), 0)
		-- Clap echoes wait for the wave.
		r.State.NoiseHeard:Fire(noise(KIND.Clap, { w = true, e = { { p = Vector3.new(38, 3, 0), y = 0, s = 2, c = 5 } } }))
		local arrives = 38 / Config.Echo.WaveSpeed
		r.run(arrives * 0.7)
		expectEq(Phantoms:Count(), 0)
		r.run(arrives * 0.3 + 0.1)
		expectEq(Phantoms:Count(), 1)
		r.run(2)
		local highlights = 0
		for _, item in Phantoms.Folder:GetDescendants() do
			if item:IsA("Highlight") then
				highlights += 1
				expect(not item.Enabled)
			end
		end
		expect(highlights <= 12)
	end,

	["the Listener shows only while it is heard"] = function()
		local r = world()
		local Listener = r.S.Listener
		Listener:Clear()
		for step = 0, 3 do
			r.State.NoiseHeard:Fire(noise(KIND.ListenerStep, { p = Vector3.new(20 - step * 5, 0, 0), c = 13, r = 42 }))
			r.run(0.45)
			expect(Listener.Visible)
		end
		expect(Listener.Position.X < 11 and Listener.Position.X > 4, "between its last two steps")
		expect(Listener.Proximity > 0.6)
		r.run(1.5)
		expect(not Listener.Visible)
		expectEq(Listener.Position, nil)
		r.run(15)
		expect(Listener.Proximity < 0.05)
		r.State.NoiseHeard:Fire(noise(KIND.Snore, { c = 13 }))
		expect(not Listener.Visible, "asleep it is only a ring")
	end,

	["the circle follows the server"] = function()
		local r = world()
		local Zone = r.S.Zone
		local now = r.State.Now()
		r.State.Zone = { c = Vector3.zero, r0 = 100, r1 = 20, t0 = now - 5, t1 = now + 5 }
		expectNear(Zone.RadiusAt(r.State.Zone, now), 60, 1e-6)
		expectNear(Zone.RadiusAt(r.State.Zone, now + 99), 20, 1e-6)
		r.State.ZoneChanged:Fire(r.State.Zone)
		r.S.Character.Position = Vector3.new(90, 3, 0)
		r.run(1)
		expect(Zone.Active and Zone.Outside > 0.9)
		expectNear(Zone.Radius, 60, 5)
		r.S.Character.Position = Vector3.new(0, 3, 0)
		r.run(2)
		expect(Zone.Outside < 0.05)
		r.State.Zone = nil
		r.State.ZoneChanged:Fire(nil)
		expect(not Zone.Active)
		for _, item in Zone.Folder:GetDescendants() do
			if item:IsA("Beam") then
				expect(not item.Enabled)
			end
		end
	end,

	["replay plan always contains the moment and fits"] = function()
		local Replay = world().S.Replay
		for _, seconds in { 2.5, 5, 7 } do
			local from, to, spent = Replay.Plan(clip("NearMiss"), seconds)
			expect(from < 4 and to > 4)
			expect(spent <= math.max(seconds, 4) + 0.1, "too long: " .. spent)
		end
		expectNear(Replay.SpeedAt(clip("NearMiss"), 4), Config.Replay.SlowMotion, 1e-6)
		expectNear(Replay.SpeedAt(clip("NearMiss"), 1), 1, 1e-6)
	end,

	["the replay camera keeps both people in the middle third"] = function()
		local r = world()
		local Replay = r.S.Replay
		local started, focused, ended = {}, 0, 0
		local framing -- a failure inside a signal handler would not fail the test
		local connections = {
			Replay.ClipStarted:Connect(function(c)
				table.insert(started, c.kind)
			end),
			Replay.Focus:Connect(function(c)
				focused += 1
				local camera = workspace.CurrentCamera
				for _, at in { Vector3.new(-2, 3, 0), Vector3.new(2, 3, 1) } do
					local seen = camera.CFrame:PointToObjectSpace(at)
					local half = math.tan(math.rad(camera.FieldOfView / 2)) * -seen.Z
					if seen.Z >= 0 or math.abs(seen.X) >= half * 9 / 16 or math.abs(seen.Y) >= half then
						framing = c.kind .. " misses " .. tostring(at) .. " at " .. tostring(seen)
					end
				end
			end),
			Replay.ClipEnded:Connect(function()
				ended += 1
			end),
		}
		r.phase("Replay", 13)
		r.State.ReplayReady:Fire({ finalKill = clip("FinalKill"), nearMiss = clip("NearMiss") })
		expect(Replay.Active and r.S.World.LightsOn)
		expectEq(r.S.Camera.Mode, "Replay")
		r.run(12.8)
		expectEq(started, { "FinalKill", "NearMiss" })
		expectEq(focused, 2)
		expectEq(framing, nil)
		expectEq(ended, 2)
		expect(r.S.World.Light == 1 and r.S.World.CeilingsHidden)
		expectNear(workspace.TestMap["1"].Color.R, 0.6, 0.01, "lit colour")
		r.phase("Results", 9)
		r.run(3)
		expect(not r.S.World.LightsOn and r.S.World.Light == 0)
		expect(Replay.Active, "still holds the camera")
		r.phase("Lobby", 20)
		expect(not Replay.Active and not Replay.Playing)
		expectEq(workspace:FindFirstChild("Replay"), nil)
		expectEq(r.S.Echo.TimeScale, 1)
		r.run(1)
		expect(not r.S.World.CeilingsHidden)
		expect(workspace.TestMap["1"].Color.R < 0.3, "dark again")
		for _, connection in connections do
			connection:Disconnect()
		end
		r.phase("Hunt", 100)
	end,

	["an empty replay still turns the lights on"] = function()
		local r = world()
		r.phase("Replay", 13)
		r.State.ReplayReady:Fire({})
		r.run(2)
		expect(r.S.Replay.Active and r.S.World.LightsOn)
		r.phase("Lobby", 5)
		r.run(1.5)
		expect(not r.S.Replay.Active and not r.S.World.LightsOn)
		r.phase("Hunt", 100)
	end,

	["it shows the part that made the sound, and all of itself only at the end"] = function()
		local r = world()
		local Listener = r.S.Listener
		Listener:Clear()
		local function at(distance, extra)
			local event = noise(KIND.ListenerStep, { p = Vector3.new(0, 0, -distance), c = 13, r = 42 })
			for key, value in extra or {} do
				event[key] = value
			end
			r.State.NoiseHeard:Fire(event)
			r.run(0.1)
			local shown = 0
			for index = 1, #Listener.Rig._owner do
				if Listener.Rig._parts[index].Position.Y < 100 then
					shown += 1
				end
			end
			return shown
		end
		local all = #Listener.Rig._owner
		local step = at(25)
		expect(step > 0 and step < all / 2, "legs, no more")
		expect(not Listener.Whole)
		local horn = at(25, { f = "Click", s = 0 })
		expect(horn > 0 and horn < all / 2)
		expect(at(25, { f = "Breath", s = 0 }) < all / 2, "a hand and the horn")
		expectEq(at(12, { s = 3 }), all, "running at you, there is nothing left to hide")
		expect(Listener.Whole)
		Listener:Clear()
	end,

	["a step is one held picture, left foot and right in turn"] = function()
		local r = world()
		local Listener = r.S.Listener
		Listener:Clear()
		local function step(distance)
			r.State.NoiseHeard:Fire(noise(KIND.ListenerStep, { p = Vector3.new(0, 0, -distance), c = 13, r = 42 }))
			r.run(1 / 60)
			return Listener.Rig._parts[10].CFrame, Listener.Rig._parts[12].CFrame -- the shins
		end
		local left, right = step(12)
		r.run(0.3)
		expectNear(Listener.Rig._parts[10].Position, left.Position, 1e-3, "it does not march on the spot")
		expectNear(Listener.Rig._parts[12].Position, right.Position, 1e-3)
		local ahead = left.Position.Z > right.Position.Z
		left, right = step(8)
		expect((left.Position.Z > right.Position.Z) ~= ahead, "the other foot")
		Listener:Clear()
	end,

	["the horn shuts to listen, and opens to scream and to look down at you"] = function()
		local r = world()
		local body = r.S.Phantoms.NewListenerRig({ motors = false })
		local function wide(doing, seconds)
			body:Express(doing)
			for _ = 1, math.ceil(seconds * 60) do
				body:Pose(CFrame.new(0, 3, 0), 0, 0, 1 / 60)
			end
			return body._p.open
		end
		local rest = wide(nil, 1)
		expect(wide("Turn", 1) < rest * 0.6)
		expect(wide("Loom", 1.5) > rest * 1.8)
		expect(body.Bowing)
		wide("Breath", 0.5)
		expect(body.Bowing, "it breathes on you without straightening up")
		wide(nil, 2)
		expect(not body.Bowing)
		expect(wide("Scream", 0.3) > 0.8)
		expect(wide(nil, 3) < 0.45, "a scream is over by itself")
		body:Destroy()
	end,

	["a clap that comes back from it shows it, not somebody in its colour"] = function()
		local r = world()
		local Phantoms, Listener = r.S.Phantoms, r.S.Listener
		Phantoms:Clear()
		Listener:Clear()
		r.State.NoiseHeard:Fire(noise(KIND.Clap, { w = true, e = { { p = Vector3.new(26, 3, 0), y = 0, s = 2, c = 13 } } }))
		r.run(26 / Config.Echo.WaveSpeed + 0.1)
		expectEq(Phantoms:Count(), 0)
		expect(Listener.Visible and Listener.Whole)
		expectNear(Listener.Position, Vector3.new(26, 0, 0), 1e-3)
		Phantoms:Clear()
		Listener:Clear()
	end,

	["every colour has a head of its own, and a disguise wears it"] = function()
		local r = world()
		local seen = {}
		local body = r.S.Phantoms.NewRig(1, { motors = false })
		for colour = 1, #Palette.Players do
			body:SetColour(colour)
			local shape = {}
			for _, lock in body._hair do
				table.insert(shape, tostring(body._parts[lock.index].Size) .. tostring(body._offset[lock.index].Position))
			end
			local look = table.concat(shape, " ")
			expect(not seen[look], "two colours look alike from behind: " .. colour)
			seen[look] = true
		end
		body:Destroy()
	end,

	["every sound it makes has a figure, a voice and words"] = function()
		local r = world()
		local Captions = require(Client.UI.Captions)
		local source = {}
		for name in r.S.Echo.Tells do
			table.insert(source, name)
			expect(Captions.Tells[name], "no words for " .. name)
			local before = r.S.Audio:Stats()
			r.S.Audio:Noise(noise(KIND.ListenerStep, { p = Vector3.new(0, 0, -10), c = 13, r = 42, f = name, s = 0 }))
			local after = r.S.Audio:Stats()
			expect(after.playing + after.waiting > before.playing + before.waiting or before.playing == before.voices, "no voice for " .. name)
			r.run(3)
		end
		expect(#source >= 9)
	end,

	["it hangs head down from a real ceiling, and stands up again for the next step"] = function()
		local r = world()
		local Listener = r.S.Listener
		Listener:Clear()
		local node = Vector3.new(0, 0, -10)
		local ceiling = Instance.new("Part")
		ceiling.Anchored, ceiling.Size, ceiling.CFrame = true, Vector3.new(12, 1, 12), CFrame.new(node + Vector3.new(0, 15.5, 0))
		ceiling.Parent = r.S.World.Folder
		r.State.NoiseHeard:Fire(noise(KIND.ListenerStep, { p = node, c = 13, r = 60, f = "Above", s = 0 }))
		r.run(0.2)
		local horn, foot = Listener.Rig._parts[4].Position.Y, Listener.Rig._parts[10].Position.Y
		expect(foot > horn + 3 and foot < 15, "feet up: " .. foot)
		expect(horn > 4, "over your head: " .. horn)
		r.State.NoiseHeard:Fire(noise(KIND.ListenerStep, { p = node, c = 13, r = 60 }))
		r.run(0.1)
		expect(Listener.Rig._parts[10].Position.Y < Listener.Rig._parts[4].Position.Y, "on its feet")
		ceiling:Destroy()
		Listener:Clear()
	end,

	["lightning shows it for less than a second, and gentle mode not at all"] = function()
		local r = world()
		local Listener = r.S.Listener
		Listener:Clear()
		local event = noise(KIND.ListenerStep, { p = Vector3.new(0, 0, -30), c = 13, r = 60, f = "Stand", s = 0 })
		r.State.NoiseHeard:Fire(event)
		r.run(0.3)
		expect(Listener.Visible and Listener.Whole)
		r.run(0.7)
		expect(not Listener.Visible)
		r.State.Settings.gentle = true
		r.State.NoiseHeard:Fire(event)
		r.run(0.1)
		expect(not Listener.Visible)
		r.State.Settings.gentle = false
		Listener:Clear()
	end,

	["the horn is larger after everybody it takes, and starts again the next round"] = function()
		local r = world()
		local Listener = r.S.Listener
		local tip = Listener.Rig._spec.petals[1].inner + 1
		local size = Listener.Rig._parts[tip].Size.Z
		r.State.Eliminated:Fire({ id = 9, by = 2, cause = "Strike", alive = 5 })
		expectNear(Listener.Rig._parts[tip].Size.Z, size, 1e-4, "that was not its doing")
		for _ = 1, 9 do
			r.State.Eliminated:Fire({ id = 9, cause = "Listener", alive = 5 })
		end
		local grown = Listener.Rig._parts[tip].Size.Z
		expect(grown > size * 1.4 and grown < size * 1.6, "larger, up to a point")
		r.phase("Drop", 4)
		expectNear(Listener.Rig._parts[tip].Size.Z, size, 1e-3)
		r.phase("Hunt", 100)
	end,

	["when it stops, everything stops"] = function()
		local r = world()
		local Listener, Audio = r.S.Listener, r.S.Audio
		Listener:Clear()
		for step = 1, 5 do
			r.State.NoiseHeard:Fire(noise(KIND.ListenerStep, { p = Vector3.new(0, 0, -30 + step * 3), c = 13, r = 42 }))
			r.run(0.6)
			expectEq(Listener.Silence, 0)
		end
		r.run(0.9)
		expectEq(Listener.Silence, 1)
		expect(Audio.Hush > 0.8)
		r.run(0.5)
		expect(Audio:Stats().drone < 0.05, "the building holds its breath too")
		r.State.NoiseHeard:Fire(noise(KIND.ListenerStep, { p = Vector3.new(0, 0, -12), c = 13, r = 42 }))
		r.run(1 / 60)
		expectEq(Listener.Silence, 0)
		r.State.NoiseHeard:Fire(noise(KIND.ListenerStep, { p = Vector3.new(0, 0, -12), c = 13, r = 34, f = "Click", s = 0 }))
		r.run(1.5)
		expectEq(Listener.Silence, 0, "between two clicks it is only listening")
		r.run(12)
		expectEq(Listener.Silence, 0, "it does not last for ever")
		Listener:Clear()
	end,

	["the building lies once at most, and only into a long silence"] = function()
		local r = world()
		local Audio = r.S.Audio
		local flashes = 0
		local connection = r.State.NoiseHeard:Connect(function()
			flashes += 1
		end)
		r.S.Listener:Clear()
		r.phase("Drop", 4)
		r.phase("Hunt", 1000)
		r.run(40)
		expectEq(Audio.Lies, 0, "not this early")
		r.run(260)
		expect(Audio.Lies <= Config.Dread.Lies)
		expectEq(Audio.Lies, 1)
		expectEq(flashes, 0, "a lie is never lit")
		connection:Disconnect()
	end,

	["doors swing, lamps sway, and both come to rest"] = function()
		local r = world()
		local House = r.S.House
		local look = House:Look()
		expect(#look.doors >= 1 and #look.lamps >= 1)
		local door, lamp = look.doors[1], look.lamps[1]
		r.run(2)
		local before = door.angle
		r.State.NoiseHeard:Fire(noise(KIND.ListenerStep, { p = door.at - Vector3.new(0, door.at.Y, 0) + door.into, c = 13, r = 42 }))
		r.State.NoiseHeard:Fire(noise(KIND.Scream, { p = lamp.at - Vector3.new(12, lamp.at.Y, 0), c = 13, r = 95 }))
		local most, furthest = 0, 0
		r.run(1.5, function()
			most = math.max(most, math.abs(lamp.x) + math.abs(lamp.z))
			furthest = math.max(furthest, math.abs(door.angle - before))
		end)
		expect(most > 0.02 and furthest > 0.05, `lamp {most}, door {furthest}`)
		r.run(25)
		expect(math.abs(lamp.x) + math.abs(lamp.z) < 0.01, "still swinging")
		expect(math.abs(door.speed) < 0.02)
		r.S.Listener:Clear()
	end,

	["it knows when you are in a cupboard, and when that is worth something"] = function()
		local r = world()
		local House, character = r.S.House, r.S.Character
		local was = character.Position
		character.Position, character.Stance = Vector3.new(-40, 3, 40), 0
		r.run(0.05)
		expect(House.Inside and House.Hidden)
		character.Stance = 2
		r.run(0.05)
		expect(House.Inside and not House.Hidden)
		character.Position, character.Stance = was, nil
		r.run(0.05)
		expect(not House.Inside and not House.Hidden)
	end,

	["a door creaking is seen to move"] = function()
		local r = world()
		local door = r.S.House:Look().doors[1]
		r.run(6)
		local before, furthest = door.angle, 0
		r.State.NoiseHeard:Fire(noise(KIND.Hazard, { f = "Door", c = 14, p = door.hinge + door.along * 1.9, r = 30 }))
		r.run(1, function()
			furthest = math.max(furthest, math.abs(door.angle - before))
		end)
		expect(furthest > 0.08, "it moved " .. furthest)
	end,

	["it rains twice, and draws nothing but the building"] = function()
		local r = world()
		local House = r.S.House
		local start = 0
		local people = 0
		local connection = r.State.NoiseHeard:Connect(function()
			people += 1
		end)
		workspace.CurrentCamera.CFrame = CFrame.lookAt(Vector3.new(0, 6, 12), Vector3.new(0, 3, 0)) -- the replay leaves it anywhere
		r.State.Round.phase = "Drop"
		r.phase("Hunt", Config.Phase.Hunt * (1 - Config.Rain.At[1]) + 0.5)
		expectEq(House.RainLeft(r.State.Round.endsAt, r.State.Round.endsAt - Config.Phase.Hunt), 0)
		-- The test's clock stands still while the client steps, so move the end of the round instead.
		r.run(0.2)
		expect(not House.Raining)
		r.State.Round.endsAt -= 2
		r.S.Echo:Clear()
		r.run(1.5)
		expect(House.Raining)
		local stats = r.S.Echo:Stats()
		expect(stats.dashes > 30 and stats.edges > 30, `{stats.dashes} dashes, {stats.edges} edges`)
		r.State.Round.endsAt -= Config.Rain.Time
		r.run(0.1)
		expect(not House.Raining)
		expectEq(people, start)
		connection:Disconnect()
		r.phase("Drop", 5)
		r.phase("Hunt", 100)
	end,

	["every sound has a voice and the pool holds"] = function()
		local r = world()
		local Audio = r.S.Audio
		for name in Audio.Sounds do
			Audio:Play(name, { pos = Vector3.new(4, 0, 4) })
		end
		Audio:UI("NoSuchName")
		for _, kind in KIND do
			for _, floor in { "Tile", "Carpet", "Metal", "Glass", "Water", "Wood", "Bell" } do
				Audio:Noise(noise(kind, { f = floor, st = "Claws", p = Vector3.new(38, 0, 0) }))
			end
		end
		r.run(0.6, function()
			local stats = Audio:Stats()
			expect(stats.playing <= stats.voices and stats.voices <= 30)
		end)
		expectEq(Audio:Stats().waiting, 0)
		Audio:SetDrone(1)
		r.run(2)
		expect(Audio:Stats().drone > 0.8)
		Audio:SetDrone(0)
	end,

	["every elimination effect plays and clears"] = function()
		local r = world()
		r.S.Echo:Clear()
		for name in Marks.Effects do
			r.State.Eliminated:Fire({ id = 2, by = 1, cause = "Strike", alive = 3, effect = name })
			r.State.NoiseHeard:Fire(noise(KIND.Elim))
			r.run(0.1)
			expect(Marks.Live() > 0, name)
			r.run(3.5)
			expectEq(Marks.Live(), 0, name)
		end
	end,
}
