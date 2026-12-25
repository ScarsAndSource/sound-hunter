--!nonstrict
-- The room itself: which map is loaded, how dark it is, and the one time a round when somebody finds the light switch.
local Lighting = game:GetService("Lighting")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Kit = script.Parent.Parent.World
local Quality = require(Kit.Quality)
local Sonar = require(Kit.Sonar)
local Traces = require(Kit.Traces)

local World = {
	Data = nil,
	Folder = nil,
	Main = nil, -- { data, folder } of the arena; the tutorial corridor replaces Data and Folder for a while
	Parts = {}, -- [box index] = Part. Parts may arrive after Load
	LightsOn = false,
	Light = 0, -- 0 to 1, how far the lights have come up
	CeilingsHidden = false,
}

local S
local rgb = Color3.fromRGB
local PER_FRAME = 160 -- boxes recoloured per frame
local SHROUD = 620
local WARMUP = 1.3

-- Numbers are lerped, Color3s are blended. Dark first, lit second.
local LIGHTING = {
	Brightness = { 0, 1.5 },
	Ambient = { rgb(0, 0, 0), rgb(44, 48, 52) },
	OutdoorAmbient = { rgb(0, 0, 0), rgb(52, 57, 62) },
	ColorShift_Top = { rgb(0, 0, 0), rgb(10, 14, 18) },
	EnvironmentDiffuseScale = { 0, 0.25 },
	EnvironmentSpecularScale = { 0, 0.3 },
	FogColor = { rgb(0, 0, 0), rgb(26, 30, 34) },
	ExposureCompensation = { 0, 0.15 },
}
local GRADE = {
	Brightness = { 0, -0.03 },
	Contrast = { 0.1, 0.34 },
	-- With the lights on it looks like what a security camera would have kept.
	Saturation = { 0, -0.82 },
	TintColor = { rgb(255, 255, 255), rgb(226, 236, 242) },
}
local BLOOM = { Intensity = { 0.3, 0.2 }, Size = { 18, 18 }, Threshold = { 1.7, 2 } }
local DUSK = LIGHTING.FogColor[2]

local grade, bloom, depth, rays
local shroud, shroudAt = {}, nil
local shroudParts, shroudFrames = {}, {}
local recolour = {} -- box indexes waiting for a new colour
local recolourTo = false
local tubes = {}
local tubeFolder
local clock, switchedAt = 0, 0
local rampFrom, rampTime = 0, WARMUP
local applied = -1
local ceilingsAsked = false
local cachedSegments = setmetatable({}, { __mode = "k" })
local arrived
local rng = Random.new()

function World:Init(services)
	S = services
end

---------------------------------------------------------------- surfaces

-- In the dark a surface has no colour, only how much it gives back when the front lands on it.
local function colourOf(box, lit: boolean): Color3
	local color = box.lit or rgb(140, 136, 128)
	if lit then
		return color
	end
	local grey = (color.R + color.G + color.B) / 3
	local bare = color:Lerp(Color3.new(grey, grey, grey * 1.04), 1)
	return Color3.new(bare.R * 0.42, bare.G * 0.42, bare.B * 0.44)
end

-- What the surfaces turn out to be made of once somebody finds the switch. In the dark they stay as MapKit built them.
local MATERIAL = {
	Wood = Enum.Material.Wood,
	Concrete = Enum.Material.Plaster,
	Carpet = Enum.Material.Carpet,
}
local plain = {} -- [box index] = the material it has in the dark

local function dress(index: number)
	local box, part = World.Data.boxes[index], World.Parts[index]
	if not box or not part then
		return
	end
	part.Color = colourOf(box, recolourTo)
	local material = recolourTo and MATERIAL[box.surface] or plain[index]
	if material and part.Material ~= material then
		part.Material = material
	end
	if box.kind == "ceiling" then
		part.Transparency = if World.CeilingsHidden then 1 else 0
		part.CastShadow = not World.CeilingsHidden
	end
end

local function repaint(lit: boolean)
	recolourTo = lit
	table.clear(recolour)
	if World.Data then
		for index = #World.Data.boxes, 1, -1 do
			table.insert(recolour, index)
		end
	end
end

local function adopt(part: Instance)
	local index = tonumber(part.Name)
	if index and part:IsA("BasePart") then
		World.Parts[index] = part
		plain[index] = part.Material
		dress(index)
	end
end

-- Which map is being drawn. Also hands its edges to Echo.
function World:Load(data, folder: Instance?)
	if self.Data == data and self.Folder == folder then
		return
	end
	if arrived then
		arrived:Disconnect()
		arrived = nil
	end
	self.Data = data
	self.Folder = folder
	Sonar.SetTarget("Map", folder)
	self.Parts = {}
	table.clear(recolour)
	if folder then
		arrived = folder.ChildAdded:Connect(adopt)
		for _, part in folder:GetChildren() do
			adopt(part)
		end
	end
	local segments = cachedSegments[data]
	if not segments then
		segments = table.clone(require(Shared:WaitForChild("MapKit")).Segments(data, Config.Echo.SegmentLength))
		for _, stroke in data.strokes or {} do
			table.insert(segments, stroke)
		end
		for _, trace in Traces.For(data.id) do
			table.insert(segments, trace)
		end
		cachedSegments[data] = segments
	end
	if self.Data == data then -- working the edges out can take a moment
		S.Echo:SetSegments(segments)
	end
end

local function applyCeilings()
	local hide = ceilingsAsked or World.LightsOn or World.Light > 0
	if hide == World.CeilingsHidden then
		return
	end
	World.CeilingsHidden = hide
	if World.Data then
		for index, box in World.Data.boxes do
			if box.kind == "ceiling" then
				dress(index)
			end
		end
	end
	-- Seen from above, the far side of the building should not sink into the dark.
	Lighting.FogStart = if hide then 260 else 60
	Lighting.FogEnd = if hide then 1100 else 260
end

function World:HideCeilings(on: boolean)
	ceilingsAsked = on
	applyCeilings()
end

---------------------------------------------------------------- light

local function mix(pair, t: number)
	local a, b = pair[1], pair[2]
	if type(a) == "number" then
		return a + (b - a) * t
	end
	return a:Lerp(b, t)
end

local function applyLight(t: number)
	if math.abs(t - applied) < 0.004 and t ~= 0 and t ~= 1 or t == applied then
		return
	end
	applied = t
	for name, pair in LIGHTING do
		Lighting[name] = mix(pair, t)
	end
	for name, pair in GRADE do
		grade[name] = mix(pair, t)
	end
	for name, pair in BLOOM do
		bloom[name] = mix(pair, t)
	end
	rays.Intensity = 0.05 * t
	local sky = Color3.new(0, 0, 0):Lerp(DUSK, t)
	for _, slab in shroud do
		slab.Color = sky
	end
end

local function buildTubes()
	local data = World.Data
	if tubeFolder or not data or not data.rooms then
		return
	end
	tubeFolder = Instance.new("Folder")
	tubeFolder.Name = "Tubes"
	local most = if Quality.Level == 1 then 6 else 16
	for index, room in data.rooms do
		if index > most then
			break
		end
		local size = room.max - room.min
		local tube = Instance.new("Part")
		tube.Name = "Tube"
		tube.Size = if size.X > size.Z then Vector3.new(math.min(7, size.X * 0.4), 0.14, 0.3) else Vector3.new(0.3, 0.14, math.min(7, size.Z * 0.4))
		tube.CFrame = CFrame.new((room.min + room.max) / 2 * Vector3.new(1, 0, 1) + Vector3.new(0, room.max.Y - 0.8, 0))
		tube.Material = Enum.Material.Neon
		tube.Color = Color3.new()
		tube.Anchored = true
		tube.CanCollide = false
		tube.CanQuery = false
		tube.CanTouch = false
		tube.CastShadow = false
		local lamp = Instance.new("PointLight")
		lamp.Color = rgb(214, 232, 255)
		lamp.Range = math.clamp(math.max(size.X, size.Z) * 0.7, 14, 40)
		lamp.Brightness = 0
		lamp.Shadows = false
		lamp.Parent = tube
		tube.Parent = tubeFolder
		table.insert(tubes, { part = tube, lamp = lamp, wait = rng:NextNumber(0.04, 0.5), warm = rng:NextNumber(0.25, 0.75), seed = rng:NextInteger(1, 900), on = -1 })
	end
	tubeFolder.Parent = workspace
end

local function dropTubes()
	if tubeFolder then
		tubeFolder:Destroy()
		tubeFolder = nil
		table.clear(tubes)
	end
end

local TUBE = rgb(226, 238, 255)

-- Old fluorescent tubes catch at different moments and stutter before they hold.
local function stepTubes()
	local age = clock - switchedAt
	local calm = S.State.Settings.reducedFlash
	for _, tube in tubes do
		local on = 0
		if World.LightsOn then
			local since = age - tube.wait
			if calm then
				on = math.floor(math.clamp(since / 0.8, 0, 1) * 12) / 12
			elseif since > tube.warm then
				on = 1
			elseif since > 0 then
				local beat = math.sin((math.floor(since * 19) + tube.seed) * 78.233) * 43758.5453
				on = if beat - math.floor(beat) > 0.52 then 0.75 else 0.06
			end
		else
			on = math.floor(World.Light * 10) / 10
		end
		if on ~= tube.on then
			tube.on = on
			tube.part.Color = Color3.new(TUBE.R * on, TUBE.G * on, TUBE.B * on)
			tube.lamp.Brightness = on * 1.1
		end
	end
end

function World:SetLights(on: boolean, time: number?)
	if on == self.LightsOn then
		return
	end
	self.LightsOn = on
	switchedAt = clock
	rampFrom = self.Light
	rampTime = math.max(time or WARMUP, 0.01)
	if on then
		-- Nothing is lit yet, so the real colours can go on unseen.
		repaint(true)
		Lighting.ClockTime = 16.9
		buildTubes()
	end
	applyCeilings()
end

-- Depth of field for a camera that knows its subject. nil goes back to the resting focus.
function World:SetFocus(distance: number?, radius: number?)
	if not depth then
		return
	end
	depth.FocusDistance = distance or 14
	depth.InFocusRadius = radius or 48
	depth.FarIntensity = if distance then 0.45 else 0.1
	depth.NearIntensity = if distance then 0.2 else 0
end

---------------------------------------------------------------- life cycle

local function effect(class: string, props)
	local instance = Instance.new(class)
	for key, value in props do
		instance[key] = value
	end
	instance.Parent = Lighting
	return instance
end

local function buildShroud()
	-- The default night sky has stars and a glow of its own. Six black walls that follow the camera hide it.
	for index, axis in { Vector3.xAxis, -Vector3.xAxis, Vector3.yAxis, -Vector3.yAxis, Vector3.zAxis, -Vector3.zAxis } do
		local slab = Instance.new("Part")
		slab.Name = "Shroud"
		slab.Size = Vector3.new(SHROUD * 2 + 4, SHROUD * 2 + 4, SHROUD * 2 + 4) * (Vector3.one - axis:Abs()) + axis:Abs() * 2
		slab.Material = Enum.Material.Neon
		slab.Color = Color3.new()
		slab.Anchored = true
		slab.CanCollide = false
		slab.CanQuery = false
		slab.CanTouch = false
		slab.CastShadow = false
		slab.CFrame = CFrame.new(axis * SHROUD)
		slab.Parent = World.Holder
		shroud[index] = slab
		shroudParts[index] = slab
		shroudFrames[index] = slab.CFrame
	end
	shroudAt = Vector3.zero
end

local function moveShroud()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local position = camera.CFrame.Position
	if (position - shroudAt).Magnitude < 70 then
		return
	end
	for index, frame in shroudFrames do
		shroudFrames[index] = frame + (position - shroudAt)
	end
	shroudAt = position
	workspace:BulkMoveTo(shroudParts, shroudFrames, Enum.BulkMoveMode.FireCFrameChanged)
end

function World:Start()
	self.Holder = Instance.new("Folder")
	self.Holder.Name = "World"
	self.Holder.Parent = workspace
	pcall(function() -- newer than some Studio builds
		Lighting.LightingStyle = Enum.LightingStyle.Realistic
	end)
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.35
	Lighting.ClockTime = 0
	Lighting.FogStart = 60
	Lighting.FogEnd = 260
	grade = effect("ColorCorrectionEffect", { Name = "Grade" })
	bloom = effect("BloomEffect", { Name = "Glow" })
	rays = effect("SunRaysEffect", { Name = "Rays", Intensity = 0, Spread = 0.7 })
	depth = effect("DepthOfFieldEffect", { Name = "Depth" })
	self.Grade = grade
	self:SetFocus(nil)
	depth.Enabled = Quality.Level == 3
	Quality.Changed:Connect(function()
		depth.Enabled = Quality.Level == 3
	end)
	buildShroud()
	applyLight(0)

	S.State.MeChanged:Connect(function(me)
		if me.state ~= "Tutorial" and self.Main and self.Data ~= self.Main.data then
			self:Load(self.Main.data, self.Main.folder)
		end
	end)

	task.spawn(function()
		local folder = workspace:WaitForChild("Map")
		local id = folder:GetAttribute("MapId") or "School"
		local data = require(Shared:WaitForChild("MapKit")).Get(id)
		self.Main = { data = data, folder = folder }
		if not self.Data then
			self:Load(data, folder)
		end
	end)
end

function World:Step(dt)
	clock += dt
	moveShroud()
	if #recolour > 0 then
		for _ = 1, math.min(PER_FRAME, #recolour) do
			dress(table.remove(recolour))
		end
	end
	local goal = if self.LightsOn then 1 else 0
	if self.Light ~= goal then
		local t = math.clamp((clock - switchedAt) / rampTime, 0, 1)
		-- The sun waits for the tubes; on the way out everything goes together.
		local eased = if self.LightsOn then math.clamp((t - 0.3) / 0.7, 0, 1) ^ 2 else t * t * (3 - 2 * t)
		self.Light = if t >= 1 then goal else rampFrom + (goal - rampFrom) * eased
		applyLight(self.Light)
		if self.Light == 0 and not self.LightsOn then
			Lighting.ClockTime = 0
			repaint(false)
			dropTubes()
			applyCeilings()
		end
	end
	if #tubes > 0 then
		stepTubes()
	end
end

return World
