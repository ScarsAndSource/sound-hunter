--!nonstrict
-- The final silence. The edge of the safe circle is a harp: tall strings that shiver, and shiver harder next to you.
-- Past it there is only static.
local Lighting = game:GetService("Lighting")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)
local Kit = script.Parent.Parent.World
local Quality = require(Kit.Quality)
local Ring = require(Kit.Ring)

local Zone = {
	Active = false,
	Radius = 0, -- now, in studs
	Centre = Vector3.zero,
	Outside = 0, -- 0 to 1, eased: how far gone you are
	Pressure = 0, -- 0 to 1: how much of the shrinking is done
}

local S
local TAU = 2 * math.pi
local SLOTS = 128 -- places for a string around the whole circle; a power of two, so it thins out evenly
local SPACING = 2.4 -- strings are skipped rather than closer together than this
local PLACE_EVERY = 1 / 20
local STATIC_RATE, STATIC_RATE_CALM = 12, 3
local FLECK_COLOR = Palette.Ash
local PARK = Ring.Park

local holder, host, ring, haze
local strings, flecks = {}, {}
local fleckFrames, fleckParked = {}, true
local clock, sincePlace, sinceStatic = 0, 0, 0
local shownSkip = 0
local rng = Random.new()

function Zone:Init(services)
	S = services
end

-- The radius goes linearly from r0 to r1 between t0 and t1. Same sum as the server's.
function Zone.RadiusAt(state, time: number): number
	local span = state.t1 - state.t0
	local t = if span > 0 then math.clamp((time - state.t0) / span, 0, 1) else 1
	return state.r0 + (state.r1 - state.r0) * t
end

local function newString()
	local low, high = Instance.new("Attachment"), Instance.new("Attachment")
	local beam = Instance.new("Beam")
	beam.Attachment0, beam.Attachment1 = low, high
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Transparency = NumberSequence.new(0)
	beam.Color = ColorSequence.new(Palette.Bone)
	beam.Segments = 12
	beam.Width0, beam.Width1 = 0.05, 0.05
	beam.Enabled = false
	low.Parent, high.Parent, beam.Parent = host, host, host
	return { low = low, high = high, beam = beam, key = -1, bright = 0, near = 0 }
end

local function newFleck(): Part
	local part = Instance.new("Part")
	part.Name = "Static"
	part.Size = Vector3.new(rng:NextNumber(0.05, 0.5), 0.05, 0.05)
	part.Material = Enum.Material.Neon
	part.Color = FLECK_COLOR
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = PARK
	part.Parent = holder
	return part
end

local function parkFlecks()
	if not fleckParked then
		fleckParked = true
		for index = 1, #flecks do
			fleckFrames[index] = PARK
		end
		workspace:BulkMoveTo(flecks, fleckFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

local function build(tier)
	while #strings < tier.strings do
		table.insert(strings, newString())
	end
	while #strings > tier.strings do
		local last = table.remove(strings)
		last.beam:Destroy()
		last.low:Destroy()
		last.high:Destroy()
	end
	while #flecks < tier.flecks do
		table.insert(flecks, newFleck())
		table.insert(fleckFrames, PARK)
	end
	while #flecks > tier.flecks do
		table.remove(flecks):Destroy()
		table.remove(fleckFrames)
	end
	shownSkip = 0 -- every string looks for its place again
end

function Zone:Hide()
	if not self.Active then
		return
	end
	self.Active = false
	self.Outside, self.Pressure = 0, 0
	for _, entry in strings do
		entry.key = -1
		entry.beam.Enabled = false
	end
	ring:Hide()
	haze.Enabled = false
	parkFlecks()
end

function Zone:_show()
	self.Active = true
	sincePlace = PLACE_EVERY
	shownSkip = 0
	ring:Place(self.Centre + Vector3.new(0, 0.3, 0), 0, ColorSequence.new(Palette.Bone))
end

function Zone:Start()
	holder = Instance.new("Folder")
	holder.Name = "Zone"
	host = Instance.new("Part")
	host.Name = "Strings"
	host.Size = Vector3.new(0.05, 0.05, 0.05)
	host.Transparency = 1
	host.Anchored = true
	host.CanCollide = false
	host.CanQuery = false
	host.CanTouch = false
	host.CastShadow = false
	host.CFrame = CFrame.identity
	host.Parent = holder
	ring = Ring.new(holder, { count = 8, segments = 14 })
	haze = Instance.new("ColorCorrectionEffect")
	haze.Name = "Static"
	haze.Enabled = false
	haze.Parent = Lighting
	holder.Parent = workspace
	self.Folder = holder
	build(Quality.Tier)
	Quality.Changed:Connect(build)
	S.State.ZoneChanged:Connect(function(zone)
		if not zone then
			self:Hide()
		end
	end)
end

-- Strings keep their places on the circle; the camera only decides which part of the harp is strung.
local function placeStrings(eye: Vector3)
	local radius, centre = Zone.Radius, Zone.Centre
	local skip = 1
	while skip < 16 and TAU * radius / SLOTS * skip < SPACING do
		skip *= 2
	end
	if skip ~= shownSkip then
		shownSkip = skip
		for _, entry in strings do
			entry.key = -1
			entry.beam.Enabled = false
		end
	end
	local places = SLOTS // skip
	local count = math.min(#strings, places)
	local middle = math.floor(math.atan2(eye.Z - centre.Z, eye.X - centre.X) / TAU * places + 0.5)
	local bounds = S.World.Data and S.World.Data.bounds
	local bottom = if bounds then bounds.min.Y else centre.Y - 1
	local top = if bounds then bounds.max.Y else centre.Y + 14
	for offset = 0, count - 1 do
		local place = (middle - count // 2 + offset) % places
		local entry = strings[place % #strings + 1]
		local angle = place / places * TAU
		local radial = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local at = Vector3.new(centre.X, 0, centre.Z) + radial * radius
		if entry.key ~= place then
			entry.key = place
			-- CurveSize pushes along X, so X points out of the circle and the string bows in and out.
			local turn = CFrame.fromMatrix(Vector3.zero, radial, Vector3.yAxis)
			entry.low.CFrame = turn + at + Vector3.new(0, bottom, 0)
			entry.high.CFrame = turn + at + Vector3.new(0, top, 0)
			entry.beam.Enabled = true
		else
			entry.low.Position = at + Vector3.new(0, bottom, 0)
			entry.high.Position = at + Vector3.new(0, top, 0)
		end
		local away = (Vector3.new(eye.X, 0, eye.Z) - at).Magnitude
		entry.near = math.clamp(1 - away / 60, 0, 1)
	end
end

local function stepStatic(dt: number, amount: number, eye: CFrame)
	local calm = S.State.Settings.reducedFlash
	haze.Enabled = true
	haze.Saturation = -0.85 * amount
	haze.Contrast = 0.25 * amount
	sinceStatic += dt
	if sinceStatic < 1 / (if calm then STATIC_RATE_CALM else STATIC_RATE) then
		return
	end
	sinceStatic = 0
	haze.Brightness = if calm then 0.02 * amount else rng:NextNumber(0, 0.07) * amount
	fleckParked = false
	local shown = math.ceil(#flecks * amount)
	for index = 1, #flecks do
		fleckFrames[index] = if index <= shown
			then eye * CFrame.new(rng:NextNumber(-13, 13), rng:NextNumber(-7, 7), -rng:NextNumber(5, 24))
			else PARK
	end
	workspace:BulkMoveTo(flecks, fleckFrames, Enum.BulkMoveMode.FireCFrameChanged)
end

function Zone:Step(dt)
	clock += dt
	local state = S.State.Zone
	if not state or S.World.LightsOn then
		self:Hide()
		return
	end
	local now = S.State.Now()
	self.Centre = state.c
	self.Radius = Zone.RadiusAt(state, now)
	self.Pressure = math.clamp((now - state.t0) / math.max(state.t1 - state.t0, 0.01), 0, 1)
	if not self.Active then
		self:_show()
	end
	local camera = workspace.CurrentCamera.CFrame
	sincePlace += dt
	if sincePlace >= PLACE_EVERY then
		sincePlace = 0
		placeStrings(camera.Position)
	end

	-- The harp is struck with every heartbeat, so it also counts the time down.
	local beat = Config.Silence.HeartbeatEvery
	local period = beat[1] + (beat[2] - beat[1]) * self.Pressure
	local struck = math.exp(-((clock % period) / period) * 4)
	for index, entry in strings do
		if entry.key >= 0 then
			local near = entry.near
			local swing = (0.05 + 0.6 * near * near) * (0.35 + 0.65 * struck)
			local wave = math.sin(clock * (31 + index % 5) + index * 1.7) * swing
			-- Every third string sounds its octave: an S instead of a bow.
			entry.beam.CurveSize0 = wave
			entry.beam.CurveSize1 = if index % 3 == 0 then wave else -wave
			local bright = 0.25 + 1.5 * near * (0.5 + 0.5 * struck)
			if math.abs(bright - entry.bright) > 0.05 then
				entry.bright = bright
				entry.beam.Brightness = bright
			end
		end
	end
	ring:Set(math.max(self.Radius, 0.1), 0, 0)
	ring:SetLook(0.7 + 1.4 * struck, 0.35)

	local gone = 0
	local character = S.Character
	if S.State.Me.state == "Alive" and character and character.Active then
		local offset = character.Position - self.Centre
		gone = if Vector3.new(offset.X, 0, offset.Z).Magnitude > self.Radius then 1 else 0
	end
	self.Outside += (gone - self.Outside) * (1 - math.exp(-dt * 5))
	if self.Outside > 0.03 then
		stepStatic(dt, self.Outside, camera)
	elseif haze.Enabled then
		haze.Enabled = false
		parkFlecks()
	end
end

return Zone
