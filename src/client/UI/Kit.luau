--!nonstrict
--[[
	The interface kit. Everything on screen is one of a few marks on the dark: scratch a word,
	rule a line, drag a ring, rub a block, shake sand into a figure. Colours, fonts and sizes come from Theme.
]]
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)
local Chladni = require(Shared.Chladni)
local Signal = require(Shared.Signal)
local Alphabet = require(script.Parent.Alphabet)
local Theme = require(script.Parent.Theme)

local Kit = {}


Kit.Base = Vector2.new(1280, 720) -- the canvas every offset is designed against
Kit.Scale = 1
Kit.Compact = false -- true on phone-sized screens
Kit.Viewport = Kit.Base
Kit.Resized = Signal.new() -- (viewport, scale)
Kit.ReducedFlash = false

Kit.Pressed = nil -- where the last button was pressed, in canvas units: the next page arrives from there

local steppers = {}
local screens = {}

-- The game's own setting, or the player's device asking for less movement.
function Kit.Reduce(settings)
	local ok, asked = pcall(function()
		return GuiService.ReducedMotionEnabled
	end)
	Kit.ReducedFlash = settings.reducedFlash == true or (ok and asked == true)
end

-- Repeatable noise in [0, 1): a crooked line has to be crooked the same way every time it is drawn.
local function hash(n: number): number
	local v = math.sin(n * 127.1 + 311.7) * 43758.5453
	return v - math.floor(v)
end
Kit.Hash = hash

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
		FontFace = Theme.Text,
		TextColor3 = Theme.Color.Text,
		TextSize = 18,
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
	Scratched lettering. A word is made of Alphabet's strokes, and a stroke is a bundle of scratches side by side: solid in the
	middle, faint and broken at the edges, a few running on past where they should have stopped. A flash passes through it when
	it arrives, and again whenever :Pulse() is called. Still until something shakes it, so a page of headlines costs nothing.
	options: Text, Cap (capital height in pixels), Color, Ground (what is behind it), Position, AnchorPoint, ZIndex, LayoutOrder,
	Weight, Amp (resting shake in pixels)
]]
local Lettering = {}
Lettering.__index = Lettering

function Kit.Lettering(parent: Instance, options)
	local holder = Kit.New("Frame", {
		Name = options.Name or "Lettering",
		AnchorPoint = options.AnchorPoint or Vector2.zero,
		Position = options.Position or UDim2.new(),
		LayoutOrder = options.LayoutOrder or 0,
		ZIndex = options.ZIndex or 1,
	})
	local self = setmetatable({
		Instance = holder,
		Cap = options.Cap or 40,
		Width = 0,
		Amp = options.Amp or 0,
		Weight = options.Weight or Theme.Stroke.Weight,
		Color = options.Color or Theme.Color.Text,
		Ground = options.Ground or Palette.Void,
		_pool = {},
		_strokes = {},
		_from = 0,
		_to = 1,
		_kick = 0,
		_tick = 0,
		_shaken = false,
	}, Lettering)
	self:SetText(options.Text or "")
	Kit.OnStep(holder, function(dt)
		self:_step(dt)
	end)
	holder.Parent = parent
	return self
end

-- Where each streak of a stroke lies: how far across it (-0.5 to 0.5), which part of its length, and how much it has faded.
local function streaks(count: number, seed: number)
	local out = table.create(count)
	for index = 1, count do
		local across = (index - 0.5) / count - 0.5
		local edge = math.abs(across) * 2
		local a, b, c = hash(seed + index * 3.1), hash(seed + index * 7.7), hash(seed + index * 5.3)
		local rim = count > 3 and (index == 1 or index == count)
		out[index] = {
			across = across,
			from = if rim then a * 0.42 else a * 0.05,
			to = if rim then 1 - b * 0.45 else 1 - b * 0.05,
			past = if a > 0.6 then 0.04 + c * 0.09 else 0, -- how far it overshoots, in capital heights
			fade = if rim then 0.5 + c * 0.3 else c * 0.34 + edge * 0.12,
		}
	end
	return out
end

function Lettering:_layout()
	local cap = self.Cap
	self.Width = Alphabet.Measure(self.Text) * cap
	self.Instance.Size = UDim2.fromOffset(self.Width, cap)
	local written = Alphabet.Knows(self.Text)
	if self._label then
		self._label.Visible = not written
	end
	local strokes = if written then Alphabet.Strokes(self.Text) else {}
	if not written then
		-- Names may use any script on earth. Those are set in the hand instead.
		if not self._label then
			self._label = Kit.Text({ Name = "Hand", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5), Parent = self.Instance })
		end
		self._label.Text = self.Text
		self._label.TextSize = math.min(100, cap / Theme.CapHeight)
		self._label.TextColor3 = self.Color
		self._label.Size = UDim2.fromOffset(self.Width, cap / Theme.CapHeight)
	end
	local thick = math.max(Theme.Stroke.Thinnest, cap * self.Weight)
	local count = math.clamp(math.floor(thick / 2.4 + 0.5), 2, 9)
	local total = 0
	for index, stroke in strokes do
		-- No two letters sit quite level.
		local seed = stroke.letter * 7.3 + #self.Text
		local lean = (hash(seed) - 0.5) * 0.09
		local lift = (hash(seed + 3) - 0.5) * 0.045 * cap
		local points = stroke.points
		local whole = #points / 2
		for at = 1, #points, 2 do
			local x, y = points[at], points[at + 1]
			points[at] = (x + (0.5 - y) * lean) * cap
			points[at + 1] = y * cap + lift
		end
		-- Which way is across, at every point.
		local normals, length = table.create(#points), 0
		for at = 1, whole do
			local before, after = math.max(at - 1, 1), math.min(at + 1, whole)
			local dx, dy = points[after * 2 - 1] - points[before * 2 - 1], points[after * 2] - points[before * 2]
			local size = math.max(math.sqrt(dx * dx + dy * dy), 1e-3)
			normals[at * 2 - 1], normals[at * 2] = -dy / size, dx / size
			if at > 1 then
				length += math.sqrt((points[at * 2 - 1] - points[at * 2 - 3]) ^ 2 + (points[at * 2] - points[at * 2 - 2]) ^ 2)
			end
		end
		stroke.normals, stroke.length, stroke.starts = normals, length, total
		stroke.streaks = streaks(count, seed + index * 1.3)
		stroke.at = points[1] / math.max(self.Width, 1)
		total += length
		local paths = self._pool[index]
		if not paths then
			paths = {}
			self._pool[index] = paths
		end
		stroke.paths = paths
		for n = 1, math.max(count, #paths) do
			local path = paths[n]
			if not path then
				path = Instance.new("Path2D")
				path.Parent = self.Instance
				paths[n] = path
			end
			path.Visible = false
			-- A little wider than its share, so the middle of the stroke closes up.
			path.Thickness = math.max(1, thick / count * 1.3)
		end
	end
	for index = #strokes + 1, #self._pool do
		for _, path in self._pool[index] do
			path.Visible = false
		end
	end
	self._strokes = strokes
	self._length = math.max(total, 1)
	self._thick = thick
	self:_paint()
	self:_draw(0)
end

local WHITE = Color3.new(1, 1, 1)

-- At rest a word is dimmer than its colour. Behind the front it burns, and cools.
function Lettering:_paint()
	local front = self._front
	for _, stroke in self._strokes do
		local heat = 0
		if front then
			local behind = front - stroke.at
			heat = if behind >= 0 then math.exp(-behind * 4.2) else 0
		end
		local rest = self.Color:Lerp(self.Ground, 0.2 * (1 - heat))
		local color = rest:Lerp(WHITE, heat * 0.75)
		for index, streak in stroke.streaks do
			stroke.paths[index].Color3 = color:Lerp(self.Ground, streak.fade * (1 - 0.6 * heat))
		end
	end
	if self._label then
		self._label.TextColor3 = self.Color
	end
end

-- Draws one streak from `from` to `to`, both parts of the stroke's length.
local function drag(path, stroke, across: number, from: number, to: number, amp: number, seed: number, past: number)
	local points, normals = stroke.points, stroke.normals
	local whole = #points / 2
	local control = {}
	local function put(at: number)
		local base = math.clamp(math.floor(at), 1, whole - 1)
		local part = at - base
		local a, b = base * 2 - 1, base * 2 + 1
		local x = points[a] + (points[b] - points[a]) * part + (normals[a] + (normals[b] - normals[a]) * part) * across
		local y = points[a + 1] + (points[b + 1] - points[a + 1]) * part + (normals[a + 1] + (normals[b + 1] - normals[a + 1]) * part) * across
		if amp > 0 then
			x += math.sin(at * 0.9 + seed) * amp
			y += math.cos(at * 0.7 + seed * 1.7) * amp
		end
		table.insert(control, Path2DControlPoint.new(UDim2.fromOffset(x, y)))
	end
	local first, last = 1 + from * (whole - 1), 1 + to * (whole - 1)
	put(first)
	for at = math.floor(first) + 1, math.ceil(last) - 1 do
		put(at)
	end
	put(last)
	if past > 0 then
		local a, b = points[whole * 2 - 3], points[whole * 2 - 2]
		local dx, dy = points[whole * 2 - 1] - a, points[whole * 2] - b
		local size = math.max(math.sqrt(dx * dx + dy * dy), 1e-3)
		local stop = control[#control].Position
		table.insert(control, Path2DControlPoint.new(stop + UDim2.fromOffset(dx / size * past, dy / size * past)))
	end
	path:SetControlPoints(control)
end

function Lettering:_draw(amp: number)
	local reach = self._length * self._to
	local wiped = self.Width * self._from
	local spread = self._thick * 0.86
	for index, stroke in self._strokes do
		local shown = math.clamp((reach - stroke.starts) / math.max(stroke.length, 0.01), 0, 1)
		if self._from > 0 and stroke.points[1] < wiped then
			shown = 0
		end
		local seed = if amp > 0 then self._tick * 2.3 + index * 1.9 else 0
		for n, streak in stroke.streaks do
			local path = stroke.paths[n]
			local to = math.min(streak.to, shown)
			local visible = to > streak.from + 0.01
			path.Visible = visible
			if visible then
				drag(path, stroke, streak.across * spread, streak.from, to, amp, seed, if shown >= 1 then streak.past * self.Cap else 0)
			end
		end
	end
	if self._label then
		self._label.TextTransparency = 1 - math.clamp(self._to, 0, 1) * (1 - math.clamp(self._from, 0, 1))
	end
end

function Lettering:_step(dt)
	if self._writing then
		self._writing += dt
		self._to = math.clamp(self._writing / self._writeTime, 0, 1)
		self._front = self._to
		if self._to >= 1 then
			self._writing = nil
			self._pace = 1 / self._writeTime
		end
		self:_paint()
		self:_draw(0)
	elseif self._front then
		self._front += dt * math.min(self._pace, 1.6)
		if self._front > 2.2 then
			self._front = nil
		end
		self:_paint()
	end
	self._kick *= math.exp(-dt * 5)
	local amp = math.min(self.Amp + self._kick * (if Kit.ReducedFlash then 0.25 else 1), self.Cap * 0.09)
	if amp < 0.25 then
		if self._shaken then
			self._shaken = false
			self:_draw(0)
		end
		return
	end
	self._shaken = true
	self._clock = (self._clock or 0) + dt
	if self._clock >= 1 / Theme.Motion.Boil then
		self._clock %= 1 / Theme.Motion.Boil
		self._tick += 1
		self:_draw(amp)
	end
end

-- Writes the word from nothing. Skipped when the player has asked for less movement.
function Lettering:Write(seconds: number?, delay: number?)
	self._from = 0
	if Kit.ReducedFlash then
		self._to, self._writing, self._front = 1, nil, nil
		self:_paint()
	else
		self._writing, self._writeTime, self._to = -(delay or 0), seconds or Theme.Motion.Write, 0
	end
	self:_draw(0)
end

-- Sends a flash through the word without moving it.
function Lettering:Pulse(seconds: number?)
	if not self._writing and not Kit.ReducedFlash then
		self._front, self._pace = 0, 1 / (seconds or 0.9)
	end
end

-- How much the dark has taken, from the left: 0 none, 1 all.
function Lettering:Wipe(amount: number)
	if amount ~= self._from then
		self._from = amount
		self:_draw(0)
	end
end

function Lettering:Kick(pixels: number)
	self._kick = math.max(self._kick, pixels * 0.12)
end

function Lettering:SetText(text: string)
	text = text:upper()
	if text ~= self.Text then
		self.Text = text
		self:_layout()
	end
end

function Lettering:SetCap(cap: number)
	if math.abs(cap - self.Cap) > 0.01 then
		self.Cap = cap
		self:_layout()
	end
end

function Lettering:SetColor(color: Color3, ground: Color3?)
	if color ~= self.Color or (ground and ground ~= self.Ground) then
		self.Color = color
		self.Ground = ground or self.Ground
		self:_paint()
	end
end

function Lettering:Destroy()
	self.Instance:Destroy()
end

-- A line ruled by hand: two passes that do not quite agree. `Width` is in pixels; `Vertical` turns it.
function Kit.Rule(parent: Instance, options)
	local width = options.Width
	local holder = Kit.New("Frame", {
		Name = options.Name or "Rule",
		Position = options.Position or UDim2.new(),
		AnchorPoint = options.AnchorPoint or Vector2.zero,
		Size = if options.Vertical then UDim2.fromOffset(6, width) else UDim2.fromOffset(width, 6),
		ZIndex = options.ZIndex or 1,
	})
	local rule = { Instance = holder, _paths = {} }
	local seed = options.Seed or width
	for pass = 1, 2 do
		local path = Instance.new("Path2D")
		path.Thickness = (options.Thickness or Theme.Stroke.Rule) * (if pass == 1 then 1 else 0.6)
		path.Parent = holder
		local control = {}
		local from, to = hash(seed + pass) * 6 * (pass - 1), width - hash(seed + pass * 5) * 14 * (pass - 1)
		for index = 0, 7 do
			local along = from + (to - from) * index / 7
			local off = 3 + (hash(seed + index * 3.3 + pass * 11) - 0.5) * 2 * Theme.Stroke.Crooked + (pass - 1) * 1.6
			table.insert(control, Path2DControlPoint.new(if options.Vertical then UDim2.fromOffset(off, along) else UDim2.fromOffset(along, off)))
		end
		path:SetControlPoints(control)
		rule._paths[pass] = path
	end
	function rule:SetColor(color: Color3)
		self._paths[1].Color3 = color
		self._paths[2].Color3 = color:Lerp(options.Ground or Palette.Void, 0.45)
	end
	rule:SetColor(options.Color or Theme.Color.Rule)
	holder.Parent = parent
	return rule
end

--[[
	A live trace, like an oscilloscope. trace:Draw(fn) samples fn(x) for x in [0, 1]; the result is in [-1, 1].
	Uses one Path2D, so it stays cheap on phones. Even at rest it wanders like a line somebody drew.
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
	local wear = table.create(points)
	for index = 1, points do
		wear[index] = (hash(index * 1.7 + points) - 0.5) * Theme.Stroke.Crooked
	end
	return setmetatable({ Instance = holder, Path = path, Points = points, _wear = wear }, Trace)
end

function Trace:Draw(sample)
	local control = table.create(self.Points)
	for index = 1, self.Points do
		local x = (index - 1) / (self.Points - 1)
		control[index] = Path2DControlPoint.new(UDim2.new(x, 0, 0.5 - sample(x) * 0.5, self._wear[index]))
	end
	self.Path:SetControlPoints(control)
end

function Trace:SetColor(color: Color3)
	self.Path.Color3 = color
end

-- A circle, or part of one, drawn freehand. `from` and `to` are turns (0 to 1), clockwise from the top.
-- A whole one runs past its own start and misses it.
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
		local whole = span >= 0.999
		if whole then
			span = 1.035
		end
		local count = math.max(2, math.ceil(span * 40) + 1)
		local control = table.create(count)
		for index = 1, count do
			local part = (index - 1) / (count - 1)
			local angle = (from + span * part) * 2 * math.pi
			local r = r * (1 + math.sin(angle * 2 + 0.6) * 0.012 + (if whole then (part - 0.5) * 0.045 else 0))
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
	A word you can press. Kind "Word" (the default) and "Tab" have a line underneath that shakes on hover or selection; a tab
	keeps its line while chosen. Kind "Primary" is a block scraped white, and is what the screen is for.
	Works with mouse, touch and gamepad selection. Presses sink a little and come back.
]]
function Kit.WordButton(parent: Instance, options)
	local primary = options.Kind == "Primary"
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
		Text = options.Text,
		TextSize = size,
		TextColor3 = if primary then options.LabelColor or Theme.Color.OnBlock else options.Color or Theme.Color.Text,
		TextXAlignment = if primary then Enum.TextXAlignment.Center else options.Align or Enum.TextXAlignment.Left,
		Size = if primary then UDim2.fromScale(1, 1) else UDim2.new(1, 0, 1, -6),
		ZIndex = 3,
		Parent = button,
	})
	local accent = options.Accent or Theme.Color.Text
	local onBlock = options.LabelColor or Theme.Color.OnBlock
	-- The block is a few broad strokes laid side by side, so its ends are ragged.
	local rubbed = {}
	if primary then
		local rows = 7
		for index = 1, rows do
			local path = Instance.new("Path2D")
			path.Thickness = height / rows + 1.5
			path.ZIndex = 1
			path.Parent = button
			local y = (index - 0.5) / rows
			path:SetControlPoints({
				Path2DControlPoint.new(UDim2.new(0, hash(index * 3 + width) * 10, y, -1)),
				Path2DControlPoint.new(UDim2.new(0.5, 0, y, (hash(index + width) - 0.5) * 3)),
				Path2DControlPoint.new(UDim2.new(1, -hash(index * 7 + width) * 11, y, 1)),
			})
			rubbed[index] = path
		end
	end
	local trace = Kit.Trace(button, {
		Position = UDim2.new(0, 0, 1, -13),
		Size = UDim2.new(1, 0, 0, 14),
		Thickness = 1.5,
		Points = 30,
		Color = Theme.Color.Rule,
		ZIndex = 2,
	})
	trace.Instance.Visible = not primary
	local self = { Instance = button, Label = label, Pressed = Signal.new(), Hovered = Signal.new(), Enabled = true, Active = false }
	local energy, target, press = 0, 0, 0
	local function flat()
		return 0
	end
	trace:Draw(flat)
	local function refresh()
		target = if self.Enabled and self._hover then 0.5 elseif self.Active then 0.12 else 0
		trace:SetColor(if self.Active or (self.Enabled and self._hover) then accent else Theme.Color.Rule)
		trace.Path.Thickness = if self.Active then 3 else 1.6
		if primary then
			label.TextColor3 = if self.Enabled then onBlock else Theme.Color.Muted
			local face = if not self.Enabled then Theme.Color.Rule elseif self._hover then accent:Lerp(Palette.Ash, 0.3) else accent
			for index, path in rubbed do
				path.Color3 = face:Lerp(options.Ground or Palette.Void, (if self.Enabled then 0 else 0.35) + hash(index * 2.9 + width) * 0.13)
			end
		else
			label.TextTransparency = if self.Enabled then 0 else 0.6
		end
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
			press = 1
			Kit.Pressed = (button.AbsolutePosition + button.AbsoluteSize / 2) / Kit.Scale
			self.Pressed:Fire()
		end
	end)
	local resting = true
	Kit.OnStep(button, function(dt, clock)
		if press > 0 then
			press = math.max(0, press - dt * Theme.Motion.Press)
			label.Position = UDim2.fromOffset(0, math.ceil(press * 3))
		end
		if primary then
			return
		end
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
	refresh()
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
