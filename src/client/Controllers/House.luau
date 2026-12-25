--!nonstrict
--[[
	The parts of the school that move: doors, hanging lamps, dust, and rain on the roof. All of it is scenery on this client.
	It stops nobody, it makes no noise the game counts, and it answers only what this player heard, so a swinging lamp never
	knows more than you do. The rain is the exception everybody shares: it comes at fixed moments, and while it falls the
	Listener hears badly too.
]]
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Kit = script.Parent.Parent.World
local Quality = require(Kit.Quality)
local Ramp = require(Kit.Ramp)
local Sonar = require(Kit.Sonar)

local House = {
	Raining = false,
	Inside = nil, -- the cupboard you are in: { pos, front, yaw }
	Hidden = false, -- in it, and still enough that it works
}

local S
local N = Config.Noise
local PARK = CFrame.new(0, 6000, 0)
local LAST = Ramp.Steps
local LIVE = { Hunt = true, Silence = true, Overtime = true }
local DOOR = Vector3.new(3.4, 8.6, 0.2)
local OPEN = { 1.15, 1.75 } -- radians, about where a door that nobody shut comes to rest
local FORGET = 22 -- seconds out of sight before a door may have changed its mind
local GLOW = 1.5 -- seconds a lit edge lasts
local RIM = 8 -- pieces round a lampshade
local SPECKS = 34

local folder
local doors, lamps, specks = {}, {}, {}
local mapParts, moved = {}, {}
local clock = 0
local loaded
local moveParts, moveFrames = {}, {}
local rng = Random.new()
local rainOwed, washAt, struckAt = 0, 0, -100
local sky -- { host, lights }: lightning, coming in from everywhere at once

function House:Init(services)
	S = services
end

local function part(name: string, size: Vector3, glow: boolean): Part
	local made = Instance.new("Part")
	made.Name = name
	made.Size = size
	made.Material = if glow then Enum.Material.Neon else Enum.Material.SmoothPlastic
	made.Color = Color3.new()
	made.Anchored = true
	made.CanCollide = false
	made.CanQuery = false
	made.CanTouch = false
	made.CastShadow = false
	made.CFrame = PARK
	made.Parent = folder
	return made
end

local function place(item, frame: CFrame)
	table.insert(moveParts, item)
	table.insert(moveFrames, frame)
end

-- A thing that lights when a front reaches it: { strips, litAt, ramp, level }.
local function kindle(thing, event)
	local distance = (event.p - thing.at).Magnitude
	if distance > event.r then
		return
	end
	thing.litAt = clock + distance / Config.Echo.WaveSpeed
	thing.ramp = Ramp.Get(event.c or 0, 1)
	thing.first = 1 + math.floor(6 * distance / event.r)
end

local function glow(thing)
	local level = LAST
	if thing.litAt and clock >= thing.litAt then
		level = thing.first + math.floor((clock - thing.litAt) / GLOW * (LAST - thing.first))
		if level >= LAST then
			thing.litAt = nil
			level = LAST
		end
	end
	if level ~= thing.level then
		thing.level = level
		local color = if thing.ramp and level < LAST then thing.ramp[level] else Color3.new()
		for _, strip in thing.strips do
			strip.Color = color
		end
	end
end

---------------------------------------------------------------- doors

local function buildDoor(entry)
	local door = {
		hinge = entry.hinge, along = entry.along, into = entry.into,
		at = entry.hinge + entry.along * 1.7 + Vector3.new(0, 4.3, 0),
		angle = rng:NextNumber(OPEN[1], OPEN[2]), speed = 0, rest = 0, unseen = 0, creakAt = 0,
		strips = {}, level = LAST,
		leaf = part("Door", DOOR, false),
	}
	door.rest = door.angle
	-- Its outline, a panel seam and a handle, as offsets from the middle of the leaf.
	local w, h = DOOR.X / 2, DOOR.Y / 2
	door.lines = {
		{ CFrame.new(w, 0, 0), Vector3.new(0.05, h * 2, 0.22) }, { CFrame.new(-w, 0, 0), Vector3.new(0.05, h * 2, 0.22) },
		{ CFrame.new(0, h, 0), Vector3.new(w * 2, 0.05, 0.22) }, { CFrame.new(0, 0.3, 0), Vector3.new(w * 1.5, 0.035, 0.23) },
		{ CFrame.new(w - 0.35, -0.6, 0), Vector3.new(0.4, 0.07, 0.5) },
	}
	for index, line in door.lines do
		door.strips[index] = part("Line", line[2], true)
	end
	return door
end

local function drawDoor(door)
	local out = door.along * math.cos(door.angle) + door.into * math.sin(door.angle)
	local middle = door.hinge + out * (DOOR.X / 2) + Vector3.new(0, DOOR.Y / 2, 0)
	local frame = CFrame.fromMatrix(middle, out, Vector3.yAxis, out:Cross(Vector3.yAxis))
	door.at = middle
	place(door.leaf, frame)
	for index, line in door.lines do
		place(door.strips[index], frame * line[1])
	end
	door.drawn = door.angle
end

-- push: radians per second. Only a real swing creaks.
local function swing(door, push: number, loud: number)
	door.speed += push
	door.rest = math.clamp(door.angle + push * 0.45, 0.25, 1.95)
	if loud > 0 and clock >= door.creakAt and math.abs(push) > 0.5 then
		door.creakAt = clock + 2.2
		S.Audio:Murmur("hinge", door.at, loud, rng:NextNumber(0.82, 1.12))
	end
end

local function inSight(position: Vector3): boolean
	local camera = workspace.CurrentCamera.CFrame
	local offset = position - camera.Position
	return offset.Magnitude < 60 and offset.Unit:Dot(camera.LookVector) > 0.35
end

local function stepDoor(door, dt: number, body: Vector3?, quick: number)
	if body then
		local offset = body - door.at
		if math.abs(offset.Y) < 6 and Vector3.new(offset.X, 0, offset.Z).Magnitude < 2.6 and quick > 2 and math.abs(door.speed) < 0.6 then
			local side = offset:Dot(door.into)
			-- Silent: if you went through it on your feet, the server says so, and then everybody hears it.
			swing(door, (if side > 0 then -1 else 1) * math.clamp(quick / 7, 0.6, 2.4), 0)
		end
	end
	if inSight(door.at) then
		door.unseen = 0
	else
		door.unseen += dt
		if door.unseen > FORGET then
			-- You left it like that. You are fairly sure.
			door.unseen = rng:NextNumber(-20, 0)
			door.rest = if rng:NextNumber() < 0.35 then rng:NextNumber(0.2, 0.5) else rng:NextNumber(OPEN[1], OPEN[2])
			door.angle, door.speed = door.rest, 0
		end
	end
	door.speed += ((door.rest - door.angle) * 5 - door.speed * 2.6) * dt
	door.angle = math.clamp(door.angle + door.speed * dt, 0.15, 2)
	if math.abs(door.angle - (door.drawn or -1)) > 0.004 then
		drawDoor(door)
	end
	glow(door)
end

---------------------------------------------------------------- lamps

local function buildLamp(entry)
	local lamp = {
		pivot = entry.pivot, drop = entry.drop, boxes = entry.boxes,
		at = entry.pivot - Vector3.new(0, entry.drop + 0.4, 0),
		x = 0, z = 0, vx = 0, vz = 0, clinkAt = 0, strips = {}, level = LAST,
	}
	lamp.strips[1] = part("Flex", Vector3.new(0.05, entry.drop, 0.05), true)
	local length = 2 * 1.3 * math.sin(math.pi / RIM)
	for index = 1, RIM do
		lamp.strips[index + 1] = part("Rim", Vector3.new(0.05, 0.05, length), true)
	end
	return lamp
end

local function drawLamp(lamp)
	local top = CFrame.new(lamp.pivot) * CFrame.Angles(lamp.z, 0, lamp.x)
	place(lamp.strips[1], top * CFrame.new(0, -lamp.drop / 2, 0))
	for index = 1, RIM do
		local angle = (index - 0.5) / RIM * 2 * math.pi
		place(lamp.strips[index + 1], top * CFrame.new(math.cos(angle) * 1.26, -lamp.drop - 0.7, math.sin(angle) * 1.26) * CFrame.Angles(0, -angle, 0))
	end
	-- The real flex and shade are parts of the map. On this client they may hang where they like.
	for _, index in lamp.boxes do
		local box = mapParts[index]
		if box and box.Parent then
			place(box, top * lamp.rest[index])
			moved[box] = lamp.home[index]
		end
	end
end

local function shove(lamp, from: Vector3, strength: number)
	local offset = lamp.at - from
	local flat = Vector3.new(offset.X, 0, offset.Z)
	flat = if flat.Magnitude > 0.5 then flat.Unit else Vector3.xAxis
	lamp.vx += flat.X * strength
	lamp.vz -= flat.Z * strength
	if clock >= lamp.clinkAt and strength > 0.16 then
		lamp.clinkAt = clock + 3.5
		S.Audio:Murmur("chain", lamp.at, math.min(0.6, strength), rng:NextNumber(0.9, 1.1))
	end
end

local function stepLamp(lamp, dt: number)
	if math.abs(lamp.x) + math.abs(lamp.z) + math.abs(lamp.vx) + math.abs(lamp.vz) > 0.0015 then
		local pull = 22 / lamp.drop
		lamp.vx += (-lamp.x * pull - lamp.vx * 0.42) * dt
		lamp.vz += (-lamp.z * pull - lamp.vz * 0.42) * dt
		lamp.x = math.clamp(lamp.x + lamp.vx * dt, -0.7, 0.7)
		lamp.z = math.clamp(lamp.z + lamp.vz * dt, -0.7, 0.7)
		drawLamp(lamp)
	end
	glow(lamp)
end

---------------------------------------------------------------- dust

-- Plaster, shaken off the ceiling. It falls slowly enough to be watched.
local function shed(at: Vector3, count: number)
	for _, speck in specks do
		if count <= 0 then
			return
		end
		if not speck.live then
			count -= 1
			speck.live = true
			speck.born = clock + rng:NextNumber(0, 0.5)
			speck.life = rng:NextNumber(1.8, 3.4)
			speck.at = at + Vector3.new(rng:NextNumber(-5, 5), rng:NextNumber(4, 8), rng:NextNumber(-5, 5))
			speck.drift = Vector3.new(rng:NextNumber(-0.5, 0.5), -rng:NextNumber(1.6, 3), rng:NextNumber(-0.5, 0.5))
		end
	end
end

local function stepDust()
	local ramp = Ramp.Get(0, 1)
	for _, speck in specks do
		if speck.live and clock >= speck.born then
			local age = clock - speck.born
			if age > speck.life then
				speck.live = false
				place(speck.part, PARK)
			else
				speck.part.Color = ramp[math.clamp(9 + math.floor(age / speck.life * (LAST - 9)), 9, LAST)]
				place(speck.part, CFrame.new(speck.at + speck.drift * age + Vector3.new(math.sin(age * 3 + speck.life) * 0.2, 0, 0)))
			end
		end
	end
end

---------------------------------------------------------------- rain

--[[
	Seconds of rain left at a server time, or 0. The moments are shares of the hunt, the same for everybody.
]]
function House.RainLeft(endsAt: number, time: number): number
	local from = endsAt - Config.Phase.Hunt
	for _, share in Config.Rain.At do
		local start = from + share * Config.Phase.Hunt
		if time >= start and time < start + Config.Rain.Time then
			return start + Config.Rain.Time - time
		end
	end
	return 0
end

-- Two strokes, close together, then a grey that hangs on while it rains. With reduced flashing only the grey.
local function stepSky(wet: boolean)
	local age = clock - struckAt
	local soft = S.State.Settings.reducedFlash == true
	local flash = if soft then 0 else math.exp(-age * 7) + (if age > 0.28 then 0.8 * math.exp(-(age - 0.28) * 2.6) else 0)
	local level = if wet then flash * 2.6 + 0.22 * math.min(1, age * 2) else 0
	for index, light in sky.lights do
		light.Enabled = level > 0.02
		light.Brightness = level / (if index == 1 then 1 else 1.4)
	end
	if wet then
		sky.host.CFrame = CFrame.new(workspace.CurrentCamera.CFrame.Position + Vector3.new(0, 5, 0))
	end
end

local function stepRain(dt: number, playing: boolean)
	local round = S.State.Round
	local left = if playing and round.phase == "Hunt" then House.RainLeft(round.endsAt, S.State.Now()) else 0
	local wet = left > 0
	if wet and not House.Raining then
		S.Audio:Play("thunder", { volume = 0.8 })
		S.Audio.Murmured:Fire("thunder")
		S.Audio:Play("rain", { volume = 0.9, delay = 0.5 })
		S.Audio.Murmured:Fire("rain")
		for _, lamp in lamps do
			shove(lamp, lamp.at + Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1)), 0.14)
		end
		washAt = clock + 0.6
		struckAt = clock
	end
	House.Raining = wet
	stepSky(wet)
	if not wet then
		return
	end
	-- Every drop is a very small noise on whatever is highest underneath it.
	if clock >= washAt and left > 1.5 then
		washAt = clock + 1.6
		S.Echo:Wash(1.7) -- the whole building in lines, again and again, wherever you have got to
	end
	local eye = workspace.CurrentCamera.CFrame.Position
	local strength = math.min(1, left / 1.8, (Config.Rain.Time - left) / 0.7)
	rainOwed += dt * strength * (if Quality.Level == 1 then 45 elseif Quality.Level == 2 then 130 else 300)
	local ramp = Ramp.Get(0, 1)
	while rainOwed >= 1 do
		rainOwed -= 1
		local angle, reach = rng:NextNumber(0, 6.28), 3 + 42 * rng:NextNumber() ^ 0.7
		Sonar.Drop(eye + Vector3.new(math.cos(angle) * reach, rng:NextNumber(4, 7), math.sin(angle) * reach), {
			radius = 60, speed = 1000, reveal = rng:NextNumber(0.75, 1), life = rng:NextNumber(0.7, 1.5), length = rng:NextNumber(0.15, 0.6), width = 1.8, ramp = ramp,
		})
	end
end

---------------------------------------------------------------- life

local function clear()
	for box, home in moved do
		if box.Parent then
			box.CFrame = home
		end
	end
	table.clear(moved)
	for _, list in { doors, lamps } do
		for _, thing in list do
			if thing.leaf then
				thing.leaf:Destroy()
			end
			for _, strip in thing.strips do
				strip:Destroy()
			end
		end
		table.clear(list)
	end
end

local function load(data)
	clear()
	loaded = data
	mapParts = S.World.Parts or {}
	if not data then
		return
	end
	for _, entry in data.doors or {} do
		local door = buildDoor(entry)
		table.insert(doors, door)
		drawDoor(door)
	end
	for _, entry in data.lamps or {} do
		local lamp = buildLamp(entry)
		lamp.rest, lamp.home = {}, {}
		for _, index in entry.boxes do
			lamp.home[index] = data.boxes[index].cf
			lamp.rest[index] = CFrame.new(entry.pivot):Inverse() * data.boxes[index].cf
		end
		table.insert(lamps, lamp)
		drawLamp(lamp)
	end
end

function House:Start()
	folder = Instance.new("Folder")
	folder.Name = "House"
	folder.Parent = workspace
	for index = 1, SPECKS do
		specks[index] = { part = part("Dust", Vector3.new(0.05, 0.05, 0.05), true), live = false }
	end
	local host = part("Sky", Vector3.new(0.05, 0.05, 0.05), false)
	host.Transparency = 1
	sky = { host = host, lights = {} }
	for index, offset in { Vector3.zero, Vector3.new(0, 4, 26), Vector3.new(0, 4, -26) } do
		local at = Instance.new("Attachment")
		at.Position = offset
		at.Parent = host
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(196, 212, 230)
		light.Range = 60
		light.Shadows = false
		light.Enabled = false
		light.Parent = at
		sky.lights[index] = light
	end
	S.State.NoiseHeard:Connect(function(event)
		if S.World.LightsOn or not event.p or not event.r then
			return
		end
		for _, door in doors do
			kindle(door, event)
		end
		for _, lamp in lamps do
			kindle(lamp, event)
		end
		if event.k == N.Hazard and event.f == "Door" then
			for _, door in doors do
				if (door.hinge + door.along * 1.9 - event.p).Magnitude < 2 and math.abs(door.speed) < 0.8 then
					swing(door, rng:NextNumber(0.9, 1.5) * (if rng:NextNumber() < 0.5 then -1 else 1), 0)
				end
			end
		end
		if event.k ~= N.ListenerStep and event.k ~= N.Scream then
			return
		end
		if event.f == "Above" then
			shed(event.p + Vector3.new(0, 7, 0), 7) -- the only warning there is, for anybody who looks up
		end
		local screaming = event.k == N.Scream
		if event.k == N.ListenerStep and (event.s or 0) == 0 and event.f ~= "Loom" then
			return -- it is only standing there
		end
		-- It is heavy. Whatever hangs near it knows.
		for _, lamp in lamps do
			local away = (lamp.at - event.p).Magnitude
			local reach = if screaming then 80 else 26
			if away < reach then
				shove(lamp, event.p, (if screaming then 0.5 else 0.2) * (1 - away / reach))
			end
		end
		for _, door in doors do
			if math.abs(door.hinge.Y - event.p.Y) < 4 and Vector3.new(door.at.X - event.p.X, 0, door.at.Z - event.p.Z).Magnitude < 5 then
				swing(door, rng:NextNumber(0.8, 1.6) * (if (event.p - door.at):Dot(door.into) > 0 then -1 else 1), 0.5)
			end
		end
		local character = S.Character
		if character and character.Active and (character.Position - event.p).Magnitude < (if screaming then 50 else 15) then
			shed(character.Position:Lerp(event.p, 0.5), if screaming then 20 else 5)
		end
	end)
end

function House:Step(dt)
	clock += dt
	local data = S.World.Data
	if data ~= loaded then
		load(data)
	end
	folder.Parent = if S.World.LightsOn then nil else workspace
	local character = S.Character
	local active = character ~= nil and character.Active == true
	local playing = LIVE[S.State.Round.phase] == true and S.State.Me.state ~= "Lobby" and S.State.Me.state ~= "Tutorial"
	self.Inside, self.Hidden = nil, false
	if active and playing then
		local feet = character.Position - Vector3.new(0, Config.Body.RootHeight, 0)
		for _, hide in data and data.hides or {} do
			local offset = feet - hide.pos
			if math.abs(offset.Y) < 3 and Vector3.new(offset.X, 0, offset.Z).Magnitude < Config.Body.HideReach then
				self.Inside = hide
				self.Hidden = (character.Stance or 0) == Config.Stance.Still
			end
		end
	end
	for _, door in doors do
		stepDoor(door, dt, active and character.Position or nil, active and character.Speed or 0)
	end
	for _, lamp in lamps do
		stepLamp(lamp, dt)
	end
	stepDust()
	stepRain(dt, playing)
	if #moveParts > 0 then
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
		table.clear(moveParts)
		table.clear(moveFrames)
	end
end

-- For tests.
function House:Look()
	return { doors = doors, lamps = lamps, specks = specks }
end

return House
