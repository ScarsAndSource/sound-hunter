--!nonstrict
-- Motion and type shared by the menu, its screens and the results: big slit headlines, wandering sand,
-- the wave that carries old text off and the shake that settles new text in.
local TextService = game:GetService("TextService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)
local Chladni = require(Shared.Chladni)
local Kit = require(script.Parent.Parent.Kit)

local Fx = {}

-- Set by Menu and Results, so that screens can make a sound without knowing about Services.
Fx.Audio = nil
-- The nudge handler of whatever control has gamepad focus.
Fx.Focused = nil

function Fx.Sound(name: string)
	if Fx.Audio and Fx.Audio.UI then
		Fx.Audio:UI(name)
	end
end

function Fx.Play(name: string, options)
	if Fx.Audio and Fx.Audio.Play then
		Fx.Audio:Play(name, options)
	end
end

-- All measures are in design units (the canvas inside Kit's UIScale).
function Fx.Layout()
	local scale = Kit.Scale
	local compact = Kit.Compact
	local width, height = Kit.Viewport.X / scale, Kit.Viewport.Y / scale
	local margin = if compact then 96 else 40 -- a phone's notch lives in the left margin
	return {
		W = width,
		H = height,
		Compact = compact,
		X = margin,
		Right = width - margin,
		HeadX = if compact then 290 else margin, -- Roblox keeps its own buttons in the top left corner
		Mono = if compact then 27 else 17,
		Small = if compact then 25 else 15,
		Touch = math.max(46, math.ceil(44 / scale) + 1),
		Pick = function(wide, narrow)
			return if compact then narrow else wide
		end,
	}
end

function Fx.Mix(a: Color3, b: Color3, t: number): Color3
	return a:Lerp(b, math.clamp(t, 0, 1))
end

function Fx.Commas(value: number): string
	local text = tostring(math.floor(math.abs(value) + 0.5))
	local out = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if out:sub(1, 1) == "," then
		out = out:sub(2)
	end
	return if value < 0 then "-" .. out else out
end

-- Repeatable noise in [0, 1) for textures that must not change between frames.
function Fx.Hash(n: number): number
	local v = math.sin(n * 127.1 + 311.7) * 43758.5453
	return v - math.floor(v)
end

--[[
	A slit headline of any size. Roblox stops growing glyphs at TextSize 100, so the word is set at 100 and a UIScale
	does the rest. `Cap` is the height of the capitals, `Width` the widest it may get; `Position` is the vertical middle
	of the capitals at the word's left (or right) edge.
]]
local CAP = 54.7 -- capital height of Oswald at TextSize 100

-- Word widths at TextSize 100. Asked of TextService and not of a label, because a label's TextBounds may or may not
-- include the UIScales above it, and a size that depends on itself never settles.
local widths = {}

local function measure(text: string, font: Font, ready)
	local key = font.Weight.Name .. text
	if widths[key] then
		return widths[key]
	end
	task.spawn(function()
		local ok, bounds = pcall(function()
			local params = Instance.new("GetTextBoundsParams")
			params.Text = text
			params.Font = font
			params.Size = 100
			params.Width = 100000
			return TextService:GetTextBoundsAsync(params)
		end)
		if ok and bounds.X > 1 then
			widths[key] = bounds.X
			ready()
		end
	end)
	-- Already there if nothing had to load. Otherwise a fair guess until `ready`.
	return widths[key] or math.max(1, #text) * 36
end

local Headline = {}
Headline.__index = Headline

function Fx.Headline(parent: Instance, options)
	local right = options.Align == Enum.TextXAlignment.Right
	local room = math.max(#options.Text, options.Room or 0, 4) * 62 + 40
	local frame = Kit.New("Frame", {
		Name = options.Name or "Headline",
		AnchorPoint = Vector2.new(if right then 1 else 0, 0.5),
		Size = UDim2.fromOffset(room, 102),
		ZIndex = options.ZIndex or 1,
	})
	local scale = Kit.New("UIScale", { Parent = frame })
	local slit = Kit.Slit(frame, {
		Text = options.Text,
		TextSize = 100,
		Width = room,
		Height = 102,
		Slices = options.Slices or 20,
		Color = options.Color,
		Align = options.Align,
		Font = options.Font,
		Speed = options.Speed,
		Waves = options.Waves,
		ZIndex = options.ZIndex or 1,
	})
	local self = setmetatable({
		Instance = frame,
		Slit = slit,
		Text = options.Text,
		Position = options.Position,
		MaxCap = options.Cap or 1000,
		MaxWidth = options.Width,
		Amp = options.Amp or 1.5,
		Font = options.Font or Kit.Display,
		Fitted = options.Fitted,
		Scale = 1,
		_scale = scale,
	}, Headline)
	self:Fit()
	frame.Parent = parent
	return self
end

function Headline:Fit()
	local text = self.Text
	local fitting = true
	local bounds = measure(text, self.Font, function()
		if not fitting and self.Text == text and self.Instance.Parent then
			self:Fit()
			if self.Fitted then
				self.Fitted(self)
			end
		end
	end)
	fitting = false
	local scale = self.MaxCap / CAP
	if self.MaxWidth then
		scale = math.min(scale, self.MaxWidth / bounds)
	end
	self.Scale = scale
	self.Cap = scale * CAP
	self.Width = bounds * scale
	self._scale.Scale = scale
	self.Slit.Amp = self.Amp / scale
	self:Place(self.Position)
end

function Headline:Place(position: UDim2)
	self.Position = position
	-- Capitals sit a little below the middle of their line.
	self.Instance.Position = position - UDim2.fromOffset(0, 3.2 * self.Scale)
end

function Headline:Kick(pixels: number)
	self.Slit:Kick(pixels / self.Scale)
end

function Headline:SetText(text: string)
	if text ~= self.Text then
		self.Text = text
		self.Slit:SetText(text)
		self:Fit()
	end
end

function Headline:SetColor(color: Color3)
	self.Slit:SetColor(color)
end

--[[
	Sand that walks from one Chladni figure to the next, as if the plate had been bowed. It only costs anything
	while it is moving.
]]
local pointCache = {}

local function figure(n: number, m: number, count: number)
	local key = n * 1000000 + m * 10000 + count
	if not pointCache[key] then
		pointCache[key] = Chladni.Points(n, m, count)
	end
	return pointCache[key]
end
Fx.Figure = figure

function Fx.Grains(parent: Instance, options)
	local size, count = options.Size, options.Count or 130
	local grain = options.Grain or math.clamp(size / 62, 2, 5)
	local holder = Kit.New("Frame", {
		Name = "Grains",
		Size = UDim2.fromOffset(size, size),
		Position = options.Position or UDim2.new(),
		AnchorPoint = options.AnchorPoint or Vector2.zero,
		ZIndex = options.ZIndex or 1,
	})
	local dots, xs, ys, tx, ty, rate = {}, {}, {}, {}, {}, {}
	for index = 1, count do
		local span = grain * (0.7 + Fx.Hash(index) * 0.7)
		dots[index] = Kit.New("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundTransparency = 0,
			Size = UDim2.fromOffset(span, span),
			ZIndex = holder.ZIndex,
			Parent = holder,
		})
		xs[index], ys[index] = Fx.Hash(index * 3) * 2 - 1, Fx.Hash(index * 5) * 2 - 1
		tx[index], ty[index] = xs[index], ys[index]
		rate[index] = 3 + Fx.Hash(index * 7) * 7
	end
	local grains = { Instance = holder, Dots = dots }
	local stop, heat = nil, 0
	local function draw()
		for index, dot in dots do
			dot.Position = UDim2.fromScale(0.5 + xs[index] * 0.48, 0.5 + ys[index] * 0.48)
		end
	end
	local function wake()
		if stop then
			return
		end
		stop = Kit.OnStep(holder, function(dt)
			heat = math.max(0, heat - dt)
			for index = 1, count do
				local pull = 1 - math.exp(-dt * rate[index])
				local shake = heat * 0.05
				xs[index] += (tx[index] - xs[index]) * pull + (math.random() - 0.5) * shake
				ys[index] += (ty[index] - ys[index]) * pull + (math.random() - 0.5) * shake
			end
			draw()
			if heat <= 0 then
				local far = 0
				for index = 1, count do
					far = math.max(far, math.abs(tx[index] - xs[index]) + math.abs(ty[index] - ys[index]))
				end
				if far < 0.004 then
					stop()
					stop = nil
				end
			end
		end)
	end
	function grains:SetFigure(n: number, m: number, instant: boolean?)
		local points = figure(n, m, count)
		for index = 1, count do
			local point = points[(index - 1) % math.max(1, #points) + 1]
			if point then
				-- Sand lies in ridges with a width, heavier in the middle, not on a mathematical line.
				local spill = (Fx.Hash(index * 19) - 0.5) * (Fx.Hash(index * 23) + 0.2) * 0.09
				tx[index], ty[index] = point.X + spill, point.Y + spill * (Fx.Hash(index * 29) - 0.5) * 2
			end
			if instant then
				xs[index], ys[index] = tx[index], ty[index]
			end
		end
		if instant then
			draw()
		else
			heat = 0.5
			wake()
		end
	end
	function grains:SetColour(index: number, instant: boolean?)
		local entry = Palette.Players[index] or Palette.Players[1]
		self:SetColor(Palette.Get(index))
		self:SetFigure(entry.mode[1], entry.mode[2], instant)
	end
	function grains:SetColor(color: Color3)
		for _, dot in dots do
			dot.BackgroundColor3 = color
		end
	end
	function grains:Shake(amount: number)
		heat = math.max(heat, amount)
		wake()
	end
	draw()
	holder.Parent = parent
	return grains
end

--[[
	Arrival: every block drops in from just above and shivers until it finds its place, top lines first.
	Blocks wait far off to the left instead of being hidden, so a screen may toggle Visible whenever it likes.
]]
function Fx.Settle(frame: Instance, done)
	local blocks = {}
	local height = Kit.Viewport.Y / Kit.Scale
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") then
			table.insert(blocks, {
				object = child,
				rest = child.Position,
				delay = math.clamp((child.AbsolutePosition.Y / Kit.Scale) / height, 0, 1) * 0.2,
				seed = math.random() * 20,
				out = true,
			})
			child.Position = child.Position - UDim2.fromOffset(6000, 0)
		end
	end
	local clock = 0
	local length = if Kit.ReducedFlash then 0.2 else 0.5
	local reach = if Kit.ReducedFlash then 4 else 22
	local stop
	stop = Kit.OnStep(frame, function(dt)
		clock += dt
		local busy = false
		for _, block in blocks do
			if block.out then
				local t = (clock - block.delay) / length
				if t >= 1 then
					block.out = false
					block.object.Position = block.rest
				elseif t > 0 then
					local left = 1 - t
					block.object.Position = block.rest
						+ UDim2.fromOffset(
							math.sin(clock * 74 + block.seed) * reach * left * left,
							-reach * 1.4 * left * left * left
						)
				end
				busy = busy or block.out
			end
		end
		if not busy then
			stop()
			if done then
				done()
			end
		end
	end)
end

-- Departure: a wave passes down the page and throws each block off the left edge. Destroys the frame afterwards.
function Fx.Scatter(frame: Instance, done)
	local blocks = {}
	local width = Kit.Viewport.X / Kit.Scale
	local height = Kit.Viewport.Y / Kit.Scale
	if frame:IsA("GuiObject") then
		frame.Interactable = false
	end
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") then
			table.insert(blocks, {
				object = child,
				from = child.Position,
				y = math.clamp((child.AbsolutePosition.Y / Kit.Scale) / height, 0, 1),
			})
		end
	end
	local clock = 0
	local stop
	stop = Kit.OnStep(frame, function(dt)
		clock += dt
		for _, block in blocks do
			local t = math.max(0, clock - block.y * 0.1) / 0.24
			local x = -t * t * t * width * 1.1 + math.sin(block.y * 9 - clock * 26) * 34 * math.min(1, t * 2)
			block.object.Position = block.from + UDim2.fromOffset(x, 0)
		end
		if clock > 0.36 then
			stop()
			frame:Destroy()
			if done then
				done()
			end
		end
	end)
end

-- Whether `input` continues the press that `press` began. Touches are matched by object, since there may be several.
function Fx.SamePress(press: InputObject, input: InputObject): boolean
	if press.UserInputType == Enum.UserInputType.Touch then
		return input == press
	end
	return input.UserInputType == press.UserInputType or input.UserInputType == Enum.UserInputType.MouseMovement
end

function Fx.IsPress(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

-- Types a label out, one character at a time.
function Fx.Type(label: TextLabel, delay: number?, rate: number?)
	local length = utf8.len(label.Text) or #label.Text
	local clock = -(delay or 0)
	label.MaxVisibleGraphemes = 0
	local stop
	stop = Kit.OnStep(label, function(dt)
		clock += dt
		local shown = math.floor(math.max(0, clock) * (rate or 60))
		if shown >= length then
			label.MaxVisibleGraphemes = -1
			stop()
		elseif label.MaxVisibleGraphemes ~= shown then
			label.MaxVisibleGraphemes = shown
		end
	end)
end

-- Lets a control take left and right from a gamepad while it is selected. Selection cannot leave it sideways.
function Fx.Focus(button: GuiButton, nudge)
	button.Selectable = true
	button.NextSelectionLeft = button
	button.NextSelectionRight = button
	button.SelectionImageObject = Kit.New("Frame", {})
	button.SelectionGained:Connect(function()
		Fx.Focused = nudge
	end)
	local function release()
		if Fx.Focused == nudge then
			Fx.Focused = nil
		end
	end
	button.SelectionLost:Connect(release)
	button.Destroying:Connect(release)
end

-- A hairline with sand lying along it.
function Fx.SandLine(parent: Instance, options)
	local holder = Kit.New("Frame", {
		Name = "SandLine",
		Position = options.Position,
		Size = UDim2.fromOffset(options.Width, 7),
	})
	Kit.Line({ Position = UDim2.fromOffset(0, 5), BackgroundColor3 = Palette.Soot, Parent = holder })
	local count = options.Count or 46
	for index = 1, count do
		-- Sand gathers in heaps, so the spread is bent towards a few nodes.
		local at = Fx.Hash(index * 11 + (options.Seed or 0))
		at = math.clamp(at + math.sin(at * math.pi * 10) * 0.032, 0, 1)
		local size = 1.4 + Fx.Hash(index * 13) * 1.6
		Kit.New("Frame", {
			BackgroundTransparency = 0,
			BackgroundColor3 = options.Color or Palette.Ash,
			Position = UDim2.new(at, 0, 0, 5 - size - Fx.Hash(index * 17) ^ 3 * 4),
			Size = UDim2.fromOffset(size, size),
			Parent = holder,
		})
	end
	holder.Parent = parent
	return holder
end

return Fx
