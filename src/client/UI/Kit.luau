--!nonstrict
--[[
	The interface kit. Everything on screen is built from five things a sound lab would own:
	a slit-scanned headline, a live trace, a Chladni sigil, a tally of strokes, and mono readouts.
	No cards, no pills, no rounded panels. Type sits straight on the dark.
]]
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)
local Chladni = require(Shared.Chladni)
local Signal = require(Shared.Signal)

local Kit = {}

Kit.Display = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Bold)
Kit.DisplayLight = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Light)
Kit.Mono = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Medium)
Kit.MonoBold = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold)

Kit.Base = Vector2.new(1280, 720) -- the canvas every offset is designed against
Kit.Scale = 1
Kit.Compact = false -- true on phone-sized screens
Kit.Viewport = Kit.Base
Kit.Resized = Signal.new() -- (viewport, scale)
Kit.ReducedFlash = false

local steppers = {}
local screens = {}

-- Runs fn(dt, clock) every frame until `owner` is destroyed or the returned function is called.
function Kit.OnStep(owner: Instance?, fn)
	local entry = { fn = fn }
	steppers[entry] = true
	local function stop()
		steppers[entry] = nil
	end
	if owner then
		owner.Destroying:Connect(stop)
	end
	return stop
end

function Kit.Step(dt: number)
	local clock = os.clock()
	local running = {}
	for entry in steppers do
		table.insert(running, entry)
	end
	for _, entry in running do
		if steppers[entry] then
			entry.fn(dt, clock)
		end
	end
end

-- Creates an instance. `props` may include Parent, which is always applied last.
function Kit.New(class: string, props, children)
	local instance = Instance.new(class)
	if instance:IsA("GuiObject") then
		instance.BorderSizePixel = 0
		instance.BackgroundTransparency = 1
	end
	if instance:IsA("GuiButton") then
		instance.AutoButtonColor = false
	end
	local parent
	for key, value in props or {} do
		if key == "Parent" then
			parent = value
		else
			instance[key] = value
		end
	end
	for _, child in children or {} do
		child.Parent = instance
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

function Kit.Screen(name: string, order: number)
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.DisplayOrder = order
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.None
	-- Content lives in `root`, which keeps clear of notches and scales with the window.
	local scale = Instance.new("UIScale")
	scale.Scale = Kit.Scale
	local root = Kit.New("Frame", { Name = "Root", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) })
	scale.Parent = root
	root.Parent = gui
	table.insert(screens, { gui = gui, root = root, scale = scale })
	Kit.Refresh()
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	return gui, root
end

function Kit.Refresh()
	local camera = workspace.CurrentCamera
	local viewport = if camera then camera.ViewportSize else Kit.Base
	if viewport.X < 2 then
		viewport = Kit.Base
	end
	Kit.Viewport = viewport
	Kit.Scale = math.clamp(math.min(viewport.X / Kit.Base.X, viewport.Y / Kit.Base.Y), 0.52, 2)
	Kit.Compact = viewport.Y < 520
	for _, screen in screens do
		screen.scale.Scale = Kit.Scale
		-- UIScale shrinks the root, so its size is divided back out to keep covering the window.
		screen.root.Size = UDim2.fromOffset(viewport.X / Kit.Scale, viewport.Y / Kit.Scale)
	end
	Kit.Resized:Fire(viewport, Kit.Scale)
end

function Kit.Text(props)
	local defaults = {
		FontFace = Kit.Mono,
		TextColor3 = Palette.Bone,
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		Text = "",
	}
	for key, value in props do
		defaults[key] = value
	end
	return Kit.New("TextLabel", defaults)
end

function Kit.Line(props)
	local defaults = { BackgroundTransparency = 0, BackgroundColor3 = Palette.Bone, Size = UDim2.new(1, 0, 0, 1) }
	for key, value in props do
		defaults[key] = value
	end
	return Kit.New("Frame", defaults)
end

function Kit.Tween(instance: Instance, time: number, goal, style: Enum.EasingStyle?, direction: Enum.EasingDirection?)
	local tween = TweenService:Create(
		instance,
		TweenInfo.new(time, style or Enum.EasingStyle.Quint, direction or Enum.EasingDirection.Out),
		goal
	)
	tween:Play()
	return tween
end

-- Critically damped by default. spring.Target can change at any time; call :Step(dt) and read .Value.
local Spring = {}
Spring.__index = Spring

function Kit.Spring(value: number, frequency: number?, damping: number?)
	return setmetatable({ Value = value, Target = value, Velocity = 0, Frequency = frequency or 5, Damping = damping or 1 }, Spring)
end

function Spring:Step(dt: number): number
	local omega = self.Frequency * 2 * math.pi
	local remaining = math.min(dt, 0.1)
	while remaining > 0 do -- small sub-steps keep a stiff spring stable at low frame rates
		local h = math.min(remaining, 1 / 120)
		remaining -= h
		local acceleration = omega * omega * (self.Target - self.Value) - 2 * self.Damping * omega * self.Velocity
		self.Velocity += acceleration * h
		self.Value += self.Velocity * h
	end
	return self.Value
end

function Spring:Kick(velocity: number)
	self.Velocity += velocity
end

--[[
	Slit-scan headline: the word is cut into horizontal slits and each slides sideways on a travelling wave.
	title.Amp is the resting distortion in pixels; title:Kick(n) jolts it like a loud sound.
]]
local Slit = {}
Slit.__index = Slit

function Kit.Slit(parent: Instance, options)
	local height = options.Height or math.floor(options.TextSize * 1.02)
	local count = options.Slices or math.clamp(math.floor(height / 5), 8, 30)
	local holder = Kit.New("Frame", {
		Name = "Slit",
		Size = UDim2.new(0, options.Width or 600, 0, height),
		Position = options.Position or UDim2.new(),
		AnchorPoint = options.AnchorPoint or Vector2.zero,
		LayoutOrder = options.LayoutOrder or 0,
		ZIndex = options.ZIndex or 1,
	})
	local self = setmetatable({
		Instance = holder,
		Amp = options.Amp or 1.5,
		Speed = options.Speed or 1.7,
		Waves = options.Waves or 2.2,
		_kick = 0,
		_strips = {},
		_labels = {},
		_seed = math.random() * 50,
	}, Slit)
	local stripHeight = height / count
	for index = 1, count do
		local top = math.floor((index - 1) * stripHeight + 0.5)
		local bottom = math.floor(index * stripHeight + 0.5)
		local strip = Kit.New("Frame", {
			ClipsDescendants = true,
			Position = UDim2.fromOffset(-60, top),
			Size = UDim2.new(1, 120, 0, bottom - top),
			ZIndex = holder.ZIndex,
			Parent = holder,
		})
		local label = Kit.Text({
			FontFace = options.Font or Kit.Display,
			Text = options.Text or "",
			TextSize = options.TextSize,
			TextColor3 = options.Color or Palette.Bone,
			TextXAlignment = options.Align or Enum.TextXAlignment.Left,
			Position = UDim2.fromOffset(60, -top),
			Size = UDim2.new(1, -120, 0, height),
			ZIndex = holder.ZIndex,
			Parent = strip,
		})
		self._strips[index] = strip
		self._labels[index] = label
	end
	Kit.OnStep(holder, function(dt, clock)
		self:_update(dt, clock)
	end)
	holder.Parent = parent
	return self
end

function Slit:_update(dt, clock)
	self._kick *= math.exp(-dt * 5)
	local amp = self.Amp + (if Kit.ReducedFlash then self._kick * 0.25 else self._kick)
	local count = #self._labels
	for index, label in self._labels do
		local at = index / count
		local wave = math.sin(at * math.pi * 2 * self.Waves + clock * self.Speed + self._seed)
			+ 0.5 * math.sin(at * math.pi * 7.3 - clock * self.Speed * 2.3)
		-- A narrow glitch band drifts down the word, so the motion never looks like a plain sine.
		local band = math.max(0, 1 - math.abs(((clock * 0.23 + self._seed) % 1.6) - at) * 14)
		label.Position = UDim2.fromOffset(60 + math.round(amp * wave + band * amp * 3), label.Position.Y.Offset)
	end
end

function Slit:Kick(pixels: number)
	self._kick = math.max(self._kick, pixels)
end

function Slit:SetText(text: string)
	for _, label in self._labels do
		label.Text = text
	end
end

function Slit:SetColor(color: Color3)
	for _, label in self._labels do
		label.TextColor3 = color
	end
end

function Slit:SetTransparency(value: number)
	for _, label in self._labels do
		label.TextTransparency = value
	end
end

function Slit:Destroy()
	self.Instance:Destroy()
end

--[[
	A live trace, like an oscilloscope. trace:Draw(fn) samples fn(x) for x in [0, 1]; the result is in [-1, 1].
	Uses one Path2D, so it stays cheap on phones.
]]
local Trace = {}
Trace.__index = Trace

function Kit.Trace(parent: Instance, options)
	local points = math.min(options.Points or 40, 50) -- Path2D warns beyond 50 control points
	local holder = Kit.New("Frame", {
		Name = "Trace",
		Position = options.Position or UDim2.new(),
		AnchorPoint = options.AnchorPoint or Vector2.zero,
		Size = options.Size or UDim2.fromOffset(300, 40),
		ZIndex = options.ZIndex or 1,
	})
	local path = Instance.new("Path2D")
	path.Thickness = options.Thickness or 2
	path.Color3 = options.Color or Palette.Bone
	path.ZIndex = options.ZIndex or 1
	path.Parent = holder
	holder.Parent = parent
	return setmetatable({ Instance = holder, Path = path, Points = points }, Trace)
end

function Trace:Draw(sample)
	local control = table.create(self.Points)
	for index = 1, self.Points do
		local x = (index - 1) / (self.Points - 1)
		control[index] = Path2DControlPoint.new(UDim2.fromScale(x, 0.5 - sample(x) * 0.5))
	end
	self.Path:SetControlPoints(control)
end

function Trace:SetColor(color: Color3)
	self.Path.Color3 = color
end

-- A circle, or part of one, drawn with Path2D. `from` and `to` are turns (0 to 1), clockwise from the top.
function Kit.Arc(parent: Instance, options)
	local path = Instance.new("Path2D")
	path.Thickness = options.Thickness or 2
	path.Color3 = options.Color or Palette.Bone
	path.ZIndex = options.ZIndex or 1
	path.Parent = parent
	local arc = { Path = path }
	function arc:Set(from: number, to: number, radius: number?)
		local r = radius or options.Radius or 0.5 -- fraction of the parent's size
		local span = math.clamp(to - from, 0, 1)
		if span <= 0.0005 then
			path.Visible = false
			return
		end
		path.Visible = true
		local count = math.max(2, math.ceil(span * 40) + 1)
		local control = table.create(count)
		for index = 1, count do
			local angle = (from + span * (index - 1) / (count - 1)) * 2 * math.pi
			control[index] = Path2DControlPoint.new(UDim2.fromScale(0.5 + math.sin(angle) * r, 0.5 - math.cos(angle) * r))
		end
		path:SetControlPoints(control)
	end
	arc:Set(options.From or 0, options.To or 1)
	return arc
end

-- The dotted Chladni figure that stands for a player colour. sigil:SetColour(index) redraws it.
function Kit.Sigil(parent: Instance, options)
	local size = options.Size or 48
	local count = options.Count or math.clamp(math.floor(size * 1.5), 36, 150)
	local grain = options.Grain or math.clamp(size / 34, 1.5, 4)
	local holder = Kit.New("Frame", {
		Name = "Sigil",
		Size = UDim2.fromOffset(size, size),
		Position = options.Position or UDim2.new(),
		AnchorPoint = options.AnchorPoint or Vector2.zero,
		LayoutOrder = options.LayoutOrder or 0,
		ZIndex = options.ZIndex or 1,
	})
	local dots = {}
	for index = 1, count do
		dots[index] = Kit.New("Frame", {
			BackgroundTransparency = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(grain, grain),
			ZIndex = holder.ZIndex,
			Parent = holder,
		})
	end
	local sigil = { Instance = holder, Dots = dots }
	function sigil:SetColour(index: number, color: Color3?)
		local entry = Palette.Players[index] or Palette.Players[1]
		local points = Chladni.Points(entry.mode[1], entry.mode[2], count)
		local tint = color or Palette.Get(index)
		for dotIndex, dot in dots do
			local point = points[(dotIndex - 1) % #points + 1]
			dot.Position = UDim2.fromScale(0.5 + point.X * 0.48, 0.5 + point.Y * 0.48)
			dot.BackgroundColor3 = tint
		end
	end
	function sigil:SetTransparency(value: number)
		for _, dot in dots do
			dot.BackgroundTransparency = value
		end
	end
	sigil:SetColour(options.Colour or 1, options.Color)
	holder.Parent = parent
	return sigil
end

--[[
	A word you can press. No box: a hairline underneath starts to vibrate on hover or selection, like a plucked string.
	Works with mouse, touch and gamepad selection.
]]
function Kit.WordButton(parent: Instance, options)
	local size = options.TextSize or 30
	local width = options.Width or 260
	local height = options.Height or math.max(math.floor(size * 1.45), 44) -- never smaller than a thumb
	local button = Kit.New("TextButton", {
		Name = options.Name or options.Text,
		Text = "",
		Size = UDim2.fromOffset(width, height),
		Position = options.Position or UDim2.new(),
		AnchorPoint = options.AnchorPoint or Vector2.zero,
		LayoutOrder = options.LayoutOrder or 0,
		ZIndex = options.ZIndex or 1,
		Selectable = true,
		SelectionImageObject = Kit.New("Frame", {}), -- the string is the focus indicator
	})
	local label = Kit.Text({
		FontFace = options.Font or Kit.Display,
		Text = options.Text,
		TextSize = size,
		TextColor3 = options.Color or Palette.Bone,
		TextXAlignment = options.Align or Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 1, -6),
		ZIndex = button.ZIndex,
		Parent = button,
	})
	local trace = Kit.Trace(button, {
		Position = UDim2.new(0, 0, 1, -13),
		Size = UDim2.new(1, 0, 0, 14),
		Thickness = 1.5,
		Points = 30,
		Color = Palette.Soot,
		ZIndex = button.ZIndex,
	})
	local self = { Instance = button, Label = label, Pressed = Signal.new(), Hovered = Signal.new(), Enabled = true, Active = false }
	local energy, target = 0, 0
	local function flat()
		return 0
	end
	trace:Draw(flat)
	local accent = options.Accent or Palette.Signal
	local function refresh()
		target = if self.Enabled and (self._hover or self.Active) then 0.55 else 0
		label.TextTransparency = if self.Enabled then 0 else 0.6
		trace:SetColor(if target > 0 then accent else Palette.Soot)
	end
	local function setHover(on)
		if on and not self._hover then
			energy = 1
			self.Hovered:Fire()
		end
		self._hover = on
		refresh()
	end
	button.MouseEnter:Connect(function()
		setHover(true)
	end)
	button.MouseLeave:Connect(function()
		setHover(false)
	end)
	button.SelectionGained:Connect(function()
		setHover(true)
	end)
	button.SelectionLost:Connect(function()
		setHover(false)
	end)
	button.Activated:Connect(function()
		if self.Enabled then
			energy = 1.6
			self.Pressed:Fire()
		end
	end)
	local resting = true
	Kit.OnStep(button, function(dt, clock)
		energy += (target - energy) * math.min(1, dt * 6)
		if energy < 0.01 then
			if not resting then
				resting = true
				trace:Draw(flat)
			end
			return
		end
		resting = false
		trace:Draw(function(x)
			return math.sin(x * math.pi) * math.sin(x * math.pi * 6) * math.sin(clock * 34) * energy
		end)
	end)
	function self:SetText(text: string)
		label.Text = text
	end
	function self:SetEnabled(on: boolean)
		self.Enabled = on
		button.Active = on
		refresh()
	end
	function self:SetActive(on: boolean)
		self.Active = on
		refresh()
	end
	button.Parent = parent
	return self
end

-- Item and action marks, drawn as strokes on a unit square. Coordinates run 0 to 1.
local GLYPHS = {
	Decoy = { { 0.18, 0.42, 0.82, 0.42, 0.82, 0.84, 0.18, 0.84, 0.18, 0.42 }, { 0.3, 0.42, 0.68, 0.12 }, { 0.3, 0.63, 0.5, 0.63 }, { 0.66, 0.56, 0.66, 0.7 } },
	Boots = { { 0.3, 0.14, 0.3, 0.62, 0.22, 0.8, 0.82, 0.8, 0.8, 0.66, 0.56, 0.56, 0.54, 0.14 }, { 0.2, 0.9, 0.84, 0.9 } },
	Flare = { { 0.14, 0.4, 0.14, 0.6, 0.34, 0.6, 0.72, 0.84, 0.72, 0.16, 0.34, 0.4, 0.14, 0.4 }, { 0.82, 0.36, 0.9, 0.5, 0.82, 0.64 } },
	Mimic = { { 0.16, 0.2, 0.5, 0.3, 0.84, 0.2, 0.8, 0.6, 0.5, 0.88, 0.2, 0.6, 0.16, 0.2 }, { 0.3, 0.44, 0.42, 0.48 }, { 0.58, 0.48, 0.7, 0.44 }, { 0.38, 0.66, 0.62, 0.66 } },
	Bottle = { { 0.42, 0.1, 0.42, 0.34, 0.3, 0.48, 0.3, 0.9, 0.7, 0.9, 0.7, 0.48, 0.58, 0.34, 0.58, 0.1, 0.42, 0.1 }, { 0.3, 0.6, 0.7, 0.6 } },
	Clap = { { 0.3, 0.86, 0.22, 0.5, 0.44, 0.22 }, { 0.7, 0.86, 0.78, 0.5, 0.56, 0.22 }, { 0.5, 0.02, 0.5, 0.12 }, { 0.2, 0.1, 0.28, 0.18 }, { 0.8, 0.1, 0.72, 0.18 } },
	Strike = { { 0.14, 0.86, 0.72, 0.28 }, { 0.56, 0.14, 0.86, 0.44 }, { 0.22, 0.62, 0.38, 0.78 } },
	Crouch = { { 0.2, 0.3, 0.5, 0.58, 0.8, 0.3 }, { 0.2, 0.58, 0.5, 0.86, 0.8, 0.58 } },
	Sprint = { { 0.18, 0.2, 0.46, 0.5, 0.18, 0.8 }, { 0.54, 0.2, 0.82, 0.5, 0.54, 0.8 } },
}

-- Returns { Instance, SetName(self, name), SetColor(self, color) }.
function Kit.Glyph(parent: Instance, options)
	local size = options.Size or 40
	local holder = Kit.New("Frame", {
		Name = "Glyph",
		Size = UDim2.fromOffset(size, size),
		Position = options.Position or UDim2.new(),
		AnchorPoint = options.AnchorPoint or Vector2.zero,
		ZIndex = options.ZIndex or 1,
	})
	local glyph = { Instance = holder, _paths = {}, _color = options.Color or Palette.Bone }
	function glyph:SetName(name: string?)
		for _, path in self._paths do
			path:Destroy()
		end
		self._paths = {}
		for _, stroke in GLYPHS[name] or {} do
			local path = Instance.new("Path2D")
			path.Thickness = options.Thickness or 2
			path.Color3 = self._color
			path.ZIndex = holder.ZIndex
			path.Parent = holder
			local control = {}
			for at = 1, #stroke, 2 do
				table.insert(control, Path2DControlPoint.new(UDim2.fromScale(stroke[at], stroke[at + 1])))
			end
			path:SetControlPoints(control)
			table.insert(self._paths, path)
		end
	end
	function glyph:SetColor(color: Color3)
		self._color = color
		for _, path in self._paths do
			path.Color3 = color
		end
	end
	glyph:SetName(options.Name)
	holder.Parent = parent
	return glyph
end

-- Formats seconds as 2:07, or 09.4 when under ten seconds and `tenths` is set.
function Kit.Clock(seconds: number, tenths: boolean?): string
	seconds = math.max(0, seconds)
	if tenths and seconds < 10 then
		return ("%04.1f"):format(seconds)
	end
	local whole = math.ceil(seconds)
	return ("%d:%02d"):format(whole // 60, whole % 60)
end

local function watch(camera)
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(Kit.Refresh)
	end
end
watch(workspace.CurrentCamera)
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	watch(workspace.CurrentCamera)
	Kit.Refresh()
end)
Kit.Refresh()

return Kit
