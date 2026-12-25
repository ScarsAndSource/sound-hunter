--!nonstrict
-- The view from above. The dead see everybody, and can tell two lies.
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Codec = require(Shared.Codec)
local Config = require(Shared.Config)
local MapKit = require(Shared.MapKit)
local Net = require(Shared.Net)
local Palette = require(Shared.Palette)
local Signal = require(Shared.Signal)
local Client = script.Parent.Parent
local Quality = require(Client.World.Quality)
local Blueprint = require(Client.Body.Blueprint)
local Interp = require(Client.Body.Interp)
local Motion = require(Client.Body.Motion)

local Ghost = {
	Shown = false,
	Bodies = {}, -- [actorId] = { Id, Rig, Position, Yaw, Stance, Speed, Colour }; 255 is the Listener
	Following = nil, -- actor id
	Level = 1, -- storey being looked at, 1 is the lowest
	Placed = Signal.new(), -- (Vector3) a fake noise was sent
	FollowChanged = Signal.new(), -- (actorId?)
}

local S
local FOV = 50
local HALF_TAN = math.tan(math.rad(FOV / 2))
local NEAR, FAR = 24, 130
local DELAY = 0.15 -- seconds behind the snapshots
local GONE_AFTER = 0.6 -- seconds without a snapshot before the picture is stale
local LIVE = { Hunt = true, Silence = true, Overtime = true }
local TICKS, CROSS = 40, 4

local history = Interp.new(DELAY)
local folder, reticle
local reticleFrames = {}
local blueprint, blueprintData
local focus = Vector3.zero
local fellAt -- where the server says this ghost began
local height, wantedHeight = 62, 62
local yaw = 0
local pointer -- floor position under the pointer
local tapAt, tapUntil = nil, 0
local pulse, refused = 1, 0
local fakeReady = 0
local lastSnapshot = -100
local hiddenParts = {}
local pickable = {}
local clock = 0
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include

function Ghost:Init(services)
	S = services
end

local function levelBase(): number
	return if blueprint then blueprint.Levels[Ghost.Level] or 0 else 0
end

---------------------------------------------------------------- storeys

-- Everything above the storey being watched is taken away on this client only.
local function applyLevel()
	for part in hiddenParts do
		part.LocalTransparencyModifier = 0
	end
	table.clear(hiddenParts)
	table.clear(pickable)
	local data, parts = S.World.Data, S.World.Parts
	if not Ghost.Shown or not data or not blueprint then
		return
	end
	local above = blueprint.Levels[Ghost.Level + 1]
	for index, part in parts do
		local box = data.boxes[index]
		if box then
			if above and part.Position.Y > above - 1.2 then
				part.LocalTransparencyModifier = 1
				hiddenParts[part] = true
			elseif box.kind ~= "ceiling" then
				table.insert(pickable, part)
			end
		end
	end
	blueprint:Show(Ghost.Level)
end

function Ghost:SetLevel(level: number)
	if not blueprint then
		return
	end
	level = math.clamp(level, 1, #blueprint.Levels)
	if level ~= self.Level then
		self.Level = level
		applyLevel()
	end
end

---------------------------------------------------------------- following

function Ghost:Follow(id: number?)
	if id == self.Following then
		return
	end
	self.Following = id
	if id then
		wantedHeight = math.min(wantedHeight, 48)
	end
	self.FollowChanged:Fire(id)
end

---------------------------------------------------------------- fakes

function Ghost:PlaceFake(position: Vector3): boolean
	local now = S.State.Now()
	local allowed = S.State.Me.state == "Ghost"
		and LIVE[S.State.Round.phase] == true
		and (S.State.Self.fakes or 0) > 0
		and now >= fakeReady
	if not allowed then
		refused = 1
		return false
	end
	fakeReady = now + Config.Ghost.FakeCooldown
	pulse = 0
	Net.Fire("Act", "GhostNoise", position)
	S.Input:Rumble(0.4, 0.1)
	self.Placed:Fire(position)
	return true
end

-- The floor under a point on the screen. nil means the middle of the screen.
function Ghost:_pick(at: Vector2?, fromMouse: boolean?): Vector3?
	local camera = workspace.CurrentCamera
	local data = S.World.Data
	if not camera or not data then
		return nil
	end
	local ray
	if not at then
		ray = camera:ViewportPointToRay(camera.ViewportSize.X / 2, camera.ViewportSize.Y / 2)
	elseif fromMouse then
		ray = camera:ViewportPointToRay(at.X, at.Y)
	else
		ray = camera:ScreenPointToRay(at.X, at.Y) -- input positions leave the top bar out
	end
	local point
	if #pickable > 0 then
		rayParams.FilterDescendantsInstances = pickable
		local hit = workspace:Raycast(ray.Origin, ray.Direction * 400, rayParams)
		point = hit and hit.Position
	end
	if not point then
		if ray.Direction.Y > -0.05 then
			return nil
		end
		point = ray.Origin + ray.Direction * ((levelBase() - ray.Origin.Y) / ray.Direction.Y)
	end
	local bounds = data.bounds
	if point.X < bounds.min.X or point.X > bounds.max.X or point.Z < bounds.min.Z or point.Z > bounds.max.Z then
		return nil
	end
	-- A click on a table or a wall means the floor beneath it.
	local base = levelBase()
	local floor = MapKit.FloorAt(data, Vector3.new(point.X, math.min(point.Y, base + 1.5), point.Z))
	return Vector3.new(point.X, floor or base, point.Z)
end

local function buildReticle()
	reticle = {}
	for index = 1, TICKS + CROSS do
		local part = Instance.new("Part")
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.Neon
		part.Size = if index > TICKS then Vector3.new(0.16, 0.06, 1.1) else Vector3.new(0.14, 0.05, if index % 5 == 0 then 1.9 else 0.8)
		part.Parent = folder
		reticle[index] = part
	end
end

function Ghost:_drawReticle(dt)
	pulse = math.min(1, pulse + dt * 1.5)
	refused = math.max(0, refused - dt * 3)
	local at
	if S.Input.MenuOpen then
		at = nil
	elseif clock < tapUntil then
		at = tapAt
	elseif S.Input.Device ~= "Touch" then
		at = pointer
	end
	if (S.State.Self.fakes or 0) <= 0 and pulse >= 1 and refused <= 0 then
		at = nil
	end
	if not at then
		for index = 1, #reticle do
			reticleFrames[index] = CFrame.new(0, -900, 0)
		end
	else
		-- The ring is as wide as the lie will carry, and grows out of the click when one is told.
		local eased = 1 - (1 - pulse) ^ 3
		local radius = Config.Ghost.FakeRadius * eased
		local shake = math.sin(clock * 70) * refused * 0.7
		local centre = at + Vector3.new(shake, 0.12, 0)
		for index = 1, TICKS do
			local angle = index / TICKS * 2 * math.pi + clock * 0.05
			local wobble = radius + math.sin(index * 2.4 + clock * 9) * 0.12
			reticleFrames[index] = CFrame.new(centre + Vector3.new(math.sin(angle) * wobble, 0, math.cos(angle) * wobble)) * CFrame.Angles(0, angle, 0)
		end
		for index = 1, CROSS do
			local angle = index / CROSS * 2 * math.pi + math.pi / 4
			reticleFrames[TICKS + index] = CFrame.new(centre + Vector3.new(math.sin(angle), 0, math.cos(angle)) * (1.1 + refused)) * CFrame.Angles(0, angle, 0)
		end
	end
	workspace:BulkMoveTo(reticle, reticleFrames, Enum.BulkMoveMode.FireCFrameChanged)

	local ready = S.State.Now() >= fakeReady and (S.State.Self.fakes or 0) > 0
	local color = Palette.Bone:Lerp(Color3.new(), if ready or pulse < 1 then 0.25 else 0.8)
	if reticle[1].Color ~= color then
		for _, part in reticle do
			part.Color = color
		end
	end
end

---------------------------------------------------------------- bodies

-- From above a dark figure is a few thin lines. Each one stands on a lit octagon with a pointer for where it is looking.
local function beacon(monster: boolean)
	local marks = {}
	local radius = if monster then 3 else 1.9
	local side = 2 * radius * math.tan(math.pi / 8)
	local function mark(size: Vector3, offset: CFrame)
		local part = Instance.new("Part")
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.Neon
		part.Size = size
		part.Parent = folder
		table.insert(marks, { Part = part, Offset = offset })
	end
	for index = 1, 8 do
		mark(Vector3.new(side, 0.08, 0.32), CFrame.Angles(0, index / 8 * 2 * math.pi, 0) * CFrame.new(0, 0, -radius))
	end
	mark(Vector3.new(0.36, 0.08, radius * 0.9), CFrame.new(0, 0, -radius * 1.55))
	return marks
end

local function paint(body, glow: number)
	body.Glow = glow
	local color = Color3.new():Lerp(Palette.Get(body.Colour), glow)
	for _, mark in body.Marks do
		mark.Part.Color = color
	end
end

local function dropBody(body)
	body.Rig:Destroy()
	for _, mark in body.Marks do
		mark.Part:Destroy()
	end
end

function Ghost:_clearBodies()
	for _, body in self.Bodies do
		dropBody(body)
	end
	table.clear(self.Bodies)
end

function Ghost:_body(id: number)
	local body = self.Bodies[id]
	local entry = S.State.RosterEntry(id)
	local colour = if id == Codec.ListenerId then Palette.ListenerIndex else (entry and entry.colour or 0)
	if not body then
		local options = { motors = false, parent = folder }
		local rig = if id == Codec.ListenerId then S.Phantoms.NewListenerRig(options) else S.Phantoms.NewRig(colour, options)
		body = { Id = id, Rig = rig, Colour = colour, Marks = beacon(id == Codec.ListenerId) }
		self.Bodies[id] = body
		paint(body, 1)
	elseif body.Colour ~= colour then
		body.Colour = colour
		body.Rig:SetColour(colour)
		paint(body, body.Glow)
	end
	return body
end

function Ghost:_drawBodies(dt)
	local sample = if clock - lastSnapshot < GONE_AFTER then history:Sample(S.State.Now()) else {}
	for id, state in sample do
		local body = self:_body(id)
		body.Position, body.Yaw, body.Stance, body.Speed = state.pos, state.yaw, state.stance, state.speed
		body.Rig:Pose(CFrame.new(state.pos) * CFrame.Angles(0, state.yaw, 0), state.stance, state.speed, dt)
		local glow = if self.Following and id ~= self.Following and id ~= Codec.ListenerId then 0.55 else 1
		body.Rig:SetGlow(glow)
		if body.Glow ~= glow then
			paint(body, glow)
		end
		local floor = CFrame.new(state.pos - Vector3.new(0, Config.Body.RootHeight - 0.15, 0)) * CFrame.Angles(0, state.yaw, 0)
		for _, mark in body.Marks do
			mark.Part.CFrame = floor * mark.Offset
		end
	end
	for id, body in self.Bodies do
		if not sample[id] then
			dropBody(body)
			self.Bodies[id] = nil
		end
	end
end

---------------------------------------------------------------- life cycle

function Ghost:_prepare()
	local data = S.World.Data
	if not data or blueprintData == data then
		return
	end
	if blueprint then
		blueprint:Destroy()
	end
	blueprintData = data
	blueprint = Blueprint.new(data, if Quality.Level == 1 then 260 else 700, folder)
end

function Ghost:SetShown(on: boolean)
	if on == self.Shown then
		return
	end
	self.Shown = on
	if on then
		folder.Parent = workspace
		self:_prepare()
		focus = fellAt or S.Character.Position
		height, wantedHeight, yaw = 62, 62, 0
		pointer, tapAt, tapUntil = nil, nil, 0
		pulse, refused = 1, 0
		S.Input:TakeDrag()
		S.World:HideCeilings(true)
		if blueprint then
			self.Level = Blueprint.LevelOf(blueprint.Levels, focus.Y - Config.Body.RootHeight)
		end
		applyLevel()
	else
		self:Follow(nil)
		self:_clearBodies()
		applyLevel()
		S.World:HideCeilings(false) -- the replay keeps them off by itself, through the lights
		folder.Parent = nil
	end
end

function Ghost:Start()
	folder = Instance.new("Folder")
	folder.Name = "Ghost"
	buildReticle()

	S.Camera.ModeChanged:Connect(function(mode)
		self:SetShown(mode == "Ghost")
	end)
	S.State.MeChanged:Connect(function(me, message)
		if message then
			fellAt = if me.state == "Ghost" then message.pos else nil
			if self.Shown and fellAt then
				focus = fellAt -- the camera may have switched before this handler ran
			end
		end
	end)
	S.State.NoiseHeard:Connect(function(event)
		local body = self.Shown and self.Bodies[Codec.ListenerId]
		if body and event.c == Palette.ListenerIndex then
			body.Rig:Express(if event.k == Config.Noise.Scream then "Scream" elseif event.k == Config.Noise.ListenerStep then event.f else nil)
		end
	end)
	S.State.Snapshot:Connect(function(packed)
		if S.State.Me.state ~= "Ghost" then
			return
		end
		local time, entries = Codec.Decode(packed)
		history:Push(time, entries)
		lastSnapshot = clock
	end)
	S.State.RoundChanged:Connect(function(round, previous)
		if round.phase ~= previous and round.phase == "Drop" then
			history:Clear()
			fakeReady = 0
		end
		local followed = self.Following and S.State.RosterEntry(self.Following)
		if self.Following and not (followed and followed.alive) then
			self:Follow(nil)
		end
	end)
	S.Input.Tapped:Connect(function(at)
		if not self.Shown or S.Input.MenuOpen then
			return
		end
		local point = self:_pick(at)
		if point then
			tapAt, tapUntil = point, clock + 0.9
			self:PlaceFake(point)
		end
	end)

	local function storey(name, step, ...)
		ContextActionService:BindActionAtPriority("SoundHunterStorey" .. name, function(_, state)
			if not self.Shown or S.Input.MenuOpen or GuiService.SelectedObject then
				return Enum.ContextActionResult.Pass
			end
			if state == Enum.UserInputState.Begin then
				self:Follow(nil)
				self:SetLevel(self.Level + step)
			end
			return Enum.ContextActionResult.Sink
		end, false, Enum.ContextActionPriority.High.Value + 1, ...)
	end
	storey("Up", 1, Enum.KeyCode.E, Enum.KeyCode.DPadUp)
	storey("Down", -1, Enum.KeyCode.Q, Enum.KeyCode.DPadDown)
end

function Ghost:Step(dt)
	clock += dt
	if not self.Shown then
		return
	end
	if S.World.Data ~= blueprintData then
		self:_prepare() -- the map finished loading after we died
		applyLevel()
	end
	if blueprint then
		blueprint:Step()
	end
	self:_drawBodies(dt)
	if S.Input.Device == "Keyboard" then
		pointer = self:_pick(UserInputService:GetMouseLocation(), true)
	elseif S.Input.Device == "Gamepad" then
		pointer = self:_pick(nil)
	else
		pointer = nil
	end
	self:_drawReticle(dt)
end

-- Camera frame, field of view and focus point.
function Ghost:View(dt): (CFrame, number, Vector3)
	local input = S.Input
	local drag, zoom = input:TakeDrag()
	local move, stick = input:MoveVector(), input:LookStick()
	if input.MenuOpen then
		drag, zoom = Vector2.zero, 0
	end
	local camera = workspace.CurrentCamera
	local tall = math.max(camera and camera.ViewportSize.Y or 720, 1)

	wantedHeight = math.clamp(wantedHeight * 0.86 ^ zoom * math.exp(-stick.Y * dt * 1.4), NEAR, FAR)
	height += (wantedHeight - height) * Motion.Blend(9, dt)
	yaw = Motion.Wrap(yaw - stick.X * dt * 1.6)

	-- One pixel of drag moves the floor by one pixel, whatever the zoom.
	local perPixel = 2 * height * HALF_TAN / tall
	local pan = Vector3.new(-drag.X * perPixel, 0, -drag.Y * perPixel * 1.15)
	pan += Vector3.new(move.X, 0, move.Z) * (height * 0.95 * dt)
	local body = self.Following and self.Bodies[self.Following]
	if pan.Magnitude > 0.001 then
		if self.Following and (move.Magnitude > 0 or drag.Magnitude > 3) then
			self:Follow(nil)
		end
		focus += CFrame.Angles(0, yaw, 0) * pan
	elseif body and body.Position then
		focus += (body.Position - focus) * Motion.Blend(5, dt)
		if blueprint then
			self:SetLevel(Blueprint.LevelOf(blueprint.Levels, body.Position.Y - Config.Body.RootHeight))
		end
	end
	local data = S.World.Data
	if data then
		local low, high = data.bounds.min, data.bounds.max
		focus = Vector3.new(math.clamp(focus.X, low.X, high.X), focus.Y, math.clamp(focus.Z, low.Z, high.Z))
	end
	focus += Vector3.new(0, (levelBase() + 1 - focus.Y) * Motion.Blend(5, dt), 0)

	-- Steeper from far away, so the plan reads like a plan; lower up close, where faces matter.
	local pitch = math.rad(56 + 10 * math.clamp((height - NEAR) / (FAR - NEAR), 0, 1))
	local frame = CFrame.new(focus) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(-pitch, 0, 0) * CFrame.new(0, 0, height)
	return frame, FOV, focus
end

return Ghost
