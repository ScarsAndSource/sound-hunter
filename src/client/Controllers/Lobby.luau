--!nonstrict
-- The waiting room is detention: everybody stands round a vibrating plate, and the chalk dust on it draws their names.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)
local Body = script.Parent.Parent.Body
local Quality = require(script.Parent.Parent.World.Quality)
local Sonar = require(script.Parent.Parent.World.Sonar)
local Chamber = require(Body.Chamber)
local Digits = require(Body.Digits)
local Motion = require(Body.Motion)
local Sand = require(Body.Sand)

local Lobby = {
	Shown = false,
	Digit = nil, -- 5 to 1 while the sand counts down
	Figure = nil, -- actor id whose figure is on the plate
}

local S
local CENTRE = Config.LobbyOrigin
local RING = 9.4 -- where people stand
local ARC = math.rad(290) -- the ring is left open towards the camera
local GRAINS_HIGH, GRAINS_LOW = 420, 180
local GRAIN = 0.125
local FIGURE_TIME = 7
local DRIVE_TIME = 2.6 -- how long the plate is driven hard after a change of figure
local BLAST_AT = 0.42 -- seconds before the drop
local FOV = 40
local HALF_TAN = math.tan(math.rad(FOV / 2))

local folder, set, sand
local grains, frames, order = {}, {}, {}
local slots = {} -- [actorId] = { rig, angle, goal, yaw, ... }
local marks = {}
local clock, figureClock, figureIndex = 0, 0, 0
local tint, tintAt, tintColor = 0, 0, Palette.Bone
local flash, flashColor = 0, Palette.Bone
local lookAt, lookUntil = nil, 0
local blasted = false
local rng = Random.new()
local nextWave, nextFault, faulty = 1.2, 4, 0
-- What the plate sends out by itself, every few seconds: enough to see the room by, for a moment.
local PLATE = { rings = {}, reveal = 0.9, share = 0.8, light = 1.5, fade = 1.7 }

function Lobby:Init(services)
	S = services
end

local function grainCount(): number
	return if Quality.Level == 1 then GRAINS_LOW else GRAINS_HIGH
end

local function neon(size: Vector3, color: Color3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Size = size
	part.Color = color
	part.Parent = parent
	return part
end

function Lobby:_pour()
	for _, grain in grains do
		grain:Destroy()
	end
	table.clear(grains)
	table.clear(frames)
	table.clear(order)
	local count = grainCount()
	sand = Sand.new(count, Chamber.PlateHalf)
	for index = 1, count do
		-- Uneven grains catch the eye less than a grid of equal ones.
		grains[index] = neon(Vector3.new(GRAIN, GRAIN * 0.8, GRAIN) * rng:NextNumber(0.7, 1.35), Palette.Bone, folder)
		frames[index] = CFrame.new(CENTRE)
		order[index] = index
	end
	rng:Shuffle(order)
	figureClock = FIGURE_TIME
end

function Lobby:_build()
	folder = Instance.new("Folder")
	folder.Name = "Lobby"
	set = Chamber.Build(CENTRE)
	set.Folder.Parent = folder
	set.Lamp.Shadows = Quality.Level == 3
	for index = 1, 16 do
		marks[index] = neon(Vector3.new(0.05, 0.03, 0.4), Palette.Bone, folder)
	end
	self:_pour()
end

function Lobby:SetShown(on: boolean)
	if on == self.Shown then
		return
	end
	self.Shown = on
	if on then
		if not folder then
			self:_build()
		end
		blasted = false
		self.Digit = nil
		sand:Release()
		self:_seat()
		folder.Parent = workspace
		Sonar.SetTarget("Lobby", set.Folder)
		nextWave = clock + 0.6
	else
		Sonar.SetTarget("Lobby", nil)
		-- Detached as a whole: nothing is drawn, moved or destroyed while a round is running.
		folder.Parent = nil
	end
end

local function place(angle: number, radius: number): Vector3
	return Vector3.new(math.sin(angle) * radius, 0, math.cos(angle) * radius)
end

-- One rig per roster entry. People slide along the ring as others come and go.
function Lobby:_seat()
	local roster = S.State.Round.roster or {}
	local present = {}
	for index, entry in roster do
		present[entry.id] = true
		local goal = math.pi + ((index - 0.5) / #roster - 0.5) * ARC
		local slot = slots[entry.id]
		if not slot then
			local rig = S.Phantoms.NewRig(entry.colour, { motors = false, parent = folder })
			rig.Model.Name = "Guest"
			slot = { id = entry.id, rig = rig, colour = entry.colour, angle = goal, yaw = goal, phase = rng:NextNumber(0, 10), glow = 0 }
			slots[entry.id] = slot
		end
		if slot.colour ~= entry.colour then
			slot.colour = entry.colour
			slot.rig:SetColour(entry.colour)
		end
		slot.goal = goal
	end
	for id, slot in slots do
		if not present[id] then
			slot.rig:Destroy()
			slots[id] = nil
		end
	end
end

function Lobby:_nextFigure()
	figureClock = 0
	local roster = S.State.Round.roster or {}
	local colour = S.State.Me.colour
	self.Figure = nil
	if #roster > 0 then
		figureIndex = figureIndex % #roster + 1
		colour = roster[figureIndex].colour
		self.Figure = roster[figureIndex].id
	end
	local entry = Palette.Players[colour] or Palette.Players[1]
	sand:SetFigure(entry.mode[1], entry.mode[2])
	tint, tintAt, tintColor = 0, 0, Palette.Echo(colour, 0.35)
end

-- Somebody clapped: a wave crosses the plate and everyone turns to look.
function Lobby:Ripple(actorId: number)
	local slot = slots[actorId]
	if not self.Shown or not slot then
		return
	end
	local at = place(slot.angle, RING)
	slot.rig:Act("Clap")
	slot.glow = 1
	sand:Clap(at.X, at.Z, 1.15)
	flash, flashColor = 1, Palette.Echo(slot.colour, 0.2)
	lookAt, lookUntil = actorId, clock + 2.4
	local event = { k = Config.Noise.Clap, p = CENTRE + at, r = 30, c = slot.colour, t = S.State.Now() }
	S.Echo:Ping(event)
	nextWave = clock + 5
	S.Audio:Noise(event)
end

function Lobby:Start()
	S.State.LobbyPing:Connect(function(actorId)
		self:Ripple(actorId)
	end)
	S.State.RoundChanged:Connect(function()
		if self.Shown then
			self:_seat()
		end
	end)
	Quality.Changed:Connect(function()
		if set then
			set.Lamp.Shadows = Quality.Level == 3
		end
		if folder and grainCount() ~= #grains then
			self:_pour()
		end
	end)
	S.State.SettingsChanged:Connect(function()
		tint, tintAt = 0, 0 -- the colourblind palette may have changed
		if self.Figure then
			local entry = S.State.RosterEntry(self.Figure)
			tintColor = Palette.Echo(entry and entry.colour, 0.35)
		end
		for _, slot in slots do
			slot.rig:SetColour(slot.colour)
		end
	end)
	S.Camera.ModeChanged:Connect(function(mode)
		self:SetShown(mode == "Lobby")
	end)
	self:SetShown(S.Camera.Mode == "Lobby")
end

-- Where the camera is around the plate. It drifts like a slow pendulum and never comes to rest.
local function swing(): number
	return math.sin(clock * 0.085) * 0.42 + math.sin(clock * 0.031 + 1) * 0.16
end

function Lobby:_countdown()
	local round = S.State.Round
	local left = if round.phase == "Lobby" then round.endsAt - S.State.Now() else math.huge
	if round.phase == "Drop" then
		left = 0
	end
	if left > 5 then
		if self.Digit or blasted then
			self.Digit, blasted = nil, false
			sand:Release()
			figureClock = FIGURE_TIME
		end
		return
	end
	if left <= BLAST_AT then
		if not blasted then
			blasted = true
			self.Digit = nil
			sand:Blast(34)
			flash, flashColor = 1, Palette.Bone
			S.Camera:Shake(0.55)
		end
		return
	end
	local digit = math.ceil(left)
	if digit == self.Digit then
		return
	end
	self.Digit = digit
	-- The numeral stands upright over the plate, square to whoever is watching.
	local angle = swing()
	local right = Vector3.new(math.cos(angle), 0, -math.sin(angle))
	local targets = Digits.Points(digit, sand.Count, rng)
	for index, point in targets do
		targets[index] = right * (point.X * 7) + Vector3.new(0, 4.4 + point.Y * 7, 0)
	end
	sand:Form(targets)
	S.Audio:Play("drum", { volume = 0.5, pitch = 0.7 + 0.09 * (5 - digit) })
	flash, flashColor = 0.7, Palette.Bone
	S.Camera:Shake(0.16)
end

function Lobby:_people(dt)
	local target = lookAt and clock < lookUntil and slots[lookAt]
	for _, slot in slots do
		slot.angle += Motion.Wrap(slot.goal - slot.angle) * Motion.Blend(3, dt)
		local at = place(slot.angle, RING)
		local facing = -at
		if self.Digit or blasted then
			facing = -at
		elseif target and target ~= slot then
			facing = place(target.angle, RING) - at
		end
		slot.yaw = Motion.Wrap(slot.yaw + Motion.Wrap(Motion.YawOf(facing) - slot.yaw) * Motion.Blend(4.5, dt))
		-- They cannot quite stand still, and no two sway together.
		local sway = math.noise(clock * 0.35, slot.phase) * 0.12
		local breath = math.sin(clock * 1.5 + slot.phase) * 0.035
		local root = CFrame.new(CENTRE + at + Vector3.new(0, Config.Body.RootHeight + breath, 0)) * CFrame.Angles(0, slot.yaw + sway, sway * 0.12)
		slot.rig:Pose(root, Config.Stance.Still, 0, dt)
		slot.glow = math.max(slot.glow - dt * 0.8, 0)
		local base = if slot.id == S.State.Me.id then 0.86 elseif slot.id == self.Figure then 0.8 else 0.7
		slot.rig:SetGlow(math.min(1, base + slot.glow))
	end

	-- Ticks around your own feet, because everybody looks alike in the dark.
	local mine = slots[S.State.Me.id]
	local list, cframes = marks, table.create(#marks)
	for index = 1, #marks do
		if mine then
			local angle = index / #marks * 2 * math.pi + clock * 0.12
			local at = CENTRE + place(mine.angle, RING) + place(angle, 1.75) + Vector3.new(0, 0.02, 0)
			cframes[index] = CFrame.new(at) * CFrame.Angles(0, angle, 0)
		else
			cframes[index] = CFrame.new(CENTRE - Vector3.new(0, 40, 0))
		end
	end
	local tone = mine and Palette.Echo(mine.colour, 0.3):Lerp(Color3.new(), 0.55)
	if mine and marks[1].Color ~= tone then
		for _, mark in marks do
			mark.Color = tone
		end
	end
	workspace:BulkMoveTo(list, cframes, Enum.BulkMoveMode.FireCFrameChanged)
end

function Lobby:Step(dt)
	if not self.Shown or not sand then
		return
	end
	clock += dt
	figureClock += dt
	self:_countdown()
	local counting = self.Digit ~= nil or blasted
	if not counting and figureClock >= FIGURE_TIME then
		self:_nextFigure()
	end
	sand.Energy = if counting then 1 else math.clamp(1.1 - (figureClock - DRIVE_TIME) * 0.6, 0.22, 1)
	sand:Step(dt)

	-- Colour spreads through the sand grain by grain, not all at once.
	if tintAt < #grains then
		tint += dt
		local reach = math.min(#grains, math.floor(tint / 1.1 * #grains))
		while tintAt < reach do
			tintAt += 1
			grains[order[tintAt]].Color = Palette.Bone:Lerp(tintColor, rng:NextNumber(0.4, 1)):Lerp(Color3.new(), rng:NextNumber(0.1, 0.35))
		end
	end

	local buzz = sand.Energy * (if counting then 0.05 else 0.022)
	local shake = Vector3.new(rng:NextNumber(-buzz, buzz) * 0.4, rng:NextNumber(-buzz, buzz), rng:NextNumber(-buzz, buzz) * 0.4)
	set.Plate.CFrame = set.PlateRest + shake
	local X, Y, Z = sand.X, sand.Y, sand.Z
	local base = CENTRE + Vector3.new(0, Chamber.PlateTop + GRAIN * 0.4, 0) + shake
	for index = 1, sand.Count do
		frames[index] = CFrame.new(base.X + X[index], base.Y + Y[index], base.Z + Z[index])
	end
	workspace:BulkMoveTo(grains, frames, Enum.BulkMoveMode.FireCFrameChanged)

	-- A wave from the plate shows the room, and everybody standing in it, then takes them away again.
	if clock >= nextWave then
		nextWave = clock + (if self.Digit then 1 else 4.6)
		S.Echo:Sound(CENTRE + Vector3.new(0, 1.7, 0), 34, 0, PLATE)
		flash, flashColor = math.max(flash, 0.5), Palette.Wave
		for _, slot in slots do
			slot.glow = math.max(slot.glow, 0.6)
		end
	end
	-- The lamp is on its way out.
	if clock >= nextFault then
		nextFault = clock + rng:NextNumber(2.5, 9)
		faulty = rng:NextNumber(0.12, 0.5)
	end
	faulty = math.max(0, faulty - dt)
	local lamp = if faulty > 0 and not S.State.Settings.reducedFlash then (if math.noise(clock * 23, 4) > 0 then 0.2 else 1) else 1
	set.Lamp.Brightness = 1.5 * lamp

	flash = math.max(flash - dt * 1.6, 0)
	local soft = if S.State.Settings.reducedFlash then 0.3 else 1
	set.Glow.Color = tintColor:Lerp(Palette.Bone, 0.45):Lerp(flashColor, flash)
	set.Glow.Brightness = 0.3 + sand.Energy * 0.15 + flash * 1.4 * soft
	set.Glow.Range = 16 + flash * 22 * soft
	self:_people(dt)
end

-- Camera frame, field of view and focus point.
function Lobby:View(_dt): (CFrame, number, Vector3)
	local camera = workspace.CurrentCamera
	local size = if camera then camera.ViewportSize else Vector2.new(16, 9)
	local aspect = math.max(size.X, 1) / math.max(size.Y, 1)
	-- Wide screens push the plate right, so the menu gets the dark side. Narrow ones centre it and step back.
	local side = 0.38 * math.clamp((aspect - 1.25) / 0.35, 0, 1)
	local room = HALF_TAN * aspect * (1 - side)
	local distance = math.clamp(11.5 / room, 29, 33)
	local angle = swing()
	local height = 15.5 + math.sin(clock * 0.06) * 1.6
	local eye = CENTRE + place(angle, distance) + Vector3.new(0, height, 0)
	local focus = CENTRE + Vector3.new(0, 5.2, 0)
	local frame = CFrame.lookAt(eye, focus) * CFrame.Angles(0, math.atan(side * HALF_TAN * aspect), 0)
	frame *= CFrame.Angles(math.noise(clock * 0.2, 3) * 0.006, math.noise(clock * 0.17, 9) * 0.006, 0)
	return frame, FOV, focus
end

return Lobby
