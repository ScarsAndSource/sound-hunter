--!nonstrict
-- Shared by the menu, its screens and the results: headlines that fit, the board they are written on, wandering sand,
-- a page that is written in line by line and an eraser that takes it off again.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)
local Chladni = require(Shared.Chladni)
local Alphabet = require(script.Parent.Parent.Alphabet)
local Kit = require(script.Parent.Parent.Kit)
local Theme = require(script.Parent.Parent.Theme)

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
	local margin = if compact then Theme.Space.MarginCompact else Theme.Space.Margin -- a phone's notch lives in the left margin
	local column = if compact then 2 else 1
	return {
		W = width,
		H = height,
		Compact = compact,
		X = margin,
		Right = width - margin,
		HeadX = if compact then 290 else margin, -- Roblox keeps its own buttons in the top left corner
		Body = Theme.Type.Body[column],
		Small = Theme.Type.Small[column],
		Type = function(name)
			return Theme.Type[name][column]
		end,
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

Fx.Hash = Kit.Hash

--[[
	A headline that fits. `Cap` is the height of the capitals, `Width` the widest it may get; `Position` is the vertical
	middle of the capitals at the word's left (or right) edge. The alphabet is ours, so its width is known at once.
]]
local Headline = {}
Headline.__index = Headline

function Fx.Headline(parent: Instance, options)
	local right = options.Align == Enum.TextXAlignment.Right
	local text = options.Text:upper()
	local self = setmetatable({
		Text = text,
		Position = options.Position,
		MaxCap = options.Cap or 1000,
		MaxWidth = options.Width,
		Scale = 1,
	}, Headline)
	self.Lettering = Kit.Lettering(parent, {
		Name = options.Name or "Headline",
		Text = text,
		Cap = 40,
		Color = options.Color,
		Ground = options.Ground or Theme.Color.Surface,
		Weight = options.Weight,
		Amp = options.Amp,
		AnchorPoint = Vector2.new(if right then 1 else 0, 0.5),
		ZIndex = options.ZIndex or 1,
	})
	self.Instance = self.Lettering.Instance
	self:Fit()
	return self
end

function Headline:Fit()
	local cap = self.MaxCap
	if self.MaxWidth then
		cap = math.min(cap, self.MaxWidth / Alphabet.Measure(self.Text))
	end
	self.Scale, self.Cap = cap, cap
	self.Lettering:SetCap(cap)
	self.Width = self.Lettering.Width
	self:Place(self.Position)
end

function Headline:Place(position: UDim2)
	self.Position = position
	self.Instance.Position = position
end

function Headline:Kick(pixels: number)
	self.Lettering:Kick(pixels)
end

function Headline:Write(seconds: number?, delay: number?)
	self.Lettering:Write(seconds, delay)
end

function Headline:SetText(text: string)
	text = text:upper()
	if text ~= self.Text then
		self.Text = text
		self.Lettering:SetText(text)
		self:Fit()
	end
end

function Headline:SetColor(color: Color3)
	self.Lettering:SetColor(color)
end

--[[
	The dark behind a page, with the last of an echo standing in it: arcs round the corner the page was opened from, so faint
	that they are felt more than seen.
]]
function Fx.Board(parent: Instance, L)
	local board = Kit.New("Frame", {
		Name = "Board",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Color.Surface,
		BackgroundTransparency = 0.05,
		ZIndex = 0,
		Parent = parent,
	})
	for index = 1, 5 do
		local across = L.H * (0.7 + index * 0.62)
		local ring = Kit.New("Frame", {
			Name = "Echo",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(1, 1),
			Size = UDim2.fromOffset(across, across),
			ZIndex = 0,
			Parent = board,
		})
		Kit.Arc(ring, { Thickness = 1.5, Color = Theme.Color.Surface:Lerp(Theme.Color.Text, 0.11 - index * 0.016), From = 0.74, To = 1.01 })
	end
	return board
end

-- A front crossing the page from `from` (canvas units): one ring and its fainter follower.
local REACH = 1.15 -- seconds to cross a whole screen
function Fx.Wave(parent: Instance, from: Vector2)
	if Kit.ReducedFlash then
		return
	end
	local size = Kit.Viewport / Kit.Scale
	local far = size.Magnitude
	local rings = {}
	for index = 1, 2 do
		local frame = Kit.New("Frame", { Name = "Wave", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(from.X, from.Y), ZIndex = 15, Parent = parent })
		rings[index] = { frame = frame, arc = Kit.Arc(frame, { Thickness = if index == 1 then 3 else 1.5 }) }
	end
	local clock, stop = 0, nil
	stop = Kit.OnStep(rings[1].frame, function(dt)
		clock += dt
		for index, ring in rings do
			local t = math.max(0, clock - (index - 1) * 0.07) / REACH
			ring.frame.Visible = t > 0 and t < 1
			ring.frame.Size = UDim2.fromOffset(t * far * 2, t * far * 2)
			ring.arc.Path.Color3 = Theme.Color.Surface:Lerp(Palette.Wave, math.max(0, 1 - t * 1.3) ^ 1.6 * (if index == 1 then 0.8 else 0.4))
		end
		if clock > REACH + 0.1 then
			stop()
			for _, ring in rings do
				ring.frame:Destroy()
			end
		end
	end)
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
	Arrival: a front crosses the page from wherever you pressed, and each block is there once it has gone over it.
	Blocks wait far off to the left instead of being hidden, so a screen may toggle Visible whenever it likes.
]]
function Fx.Settle(frame: Instance, done)
	local blocks = {}
	local height = Kit.Viewport.Y / Kit.Scale
	local width = Kit.Viewport.X / Kit.Scale
	local spread = if Kit.ReducedFlash then 0 else 0.62
	local from = Kit.Pressed or Vector2.new(0, height)
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") then
			table.insert(blocks, {
				object = child,
				rest = child.Position,
				delay = math.clamp((Vector2.new(
					math.clamp(from.X, child.AbsolutePosition.X / Kit.Scale, (child.AbsolutePosition.X + child.AbsoluteSize.X) / Kit.Scale),
					math.clamp(from.Y, child.AbsolutePosition.Y / Kit.Scale, (child.AbsolutePosition.Y + child.AbsoluteSize.Y) / Kit.Scale)
				) - from).Magnitude / Vector2.new(width, height).Magnitude, 0, 1) * spread,
				out = true,
			})
			child.Position = child.Position - UDim2.fromOffset(6000, 0)
		end
	end
	local clock = 0
	local stop
	stop = Kit.OnStep(frame, function(dt)
		clock += dt
		local busy = false
		for _, block in blocks do
			if block.out and clock >= block.delay then
				block.out = false
				block.object.Position = block.rest
			end
			busy = busy or block.out
		end
		if not busy then
			stop()
			if done then
				done()
			end
		end
	end)
end

-- Departure: an eraser crosses the page and takes each block with it. Destroys the frame afterwards.
function Fx.Scatter(frame: Instance, done)
	local blocks = {}
	local width = Kit.Viewport.X / Kit.Scale
	if frame:IsA("GuiObject") then
		frame.Interactable = false
	end
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") then
			table.insert(blocks, { object = child, x = math.clamp((child.AbsolutePosition.X + child.AbsoluteSize.X * 0.35) / Kit.Scale / width, 0, 0.92) })
		end
	end
	local felt = Kit.New("Frame", {
		Name = "Eraser",
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.new(0, 260, 1, 0),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.Color.Text,
		ZIndex = 20,
		Parent = frame,
	})
	Kit.New("UIGradient", {
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.9, 0.9), NumberSequenceKeypoint.new(1, 0.96) }),
		Parent = felt,
	})
	local clock = 0
	local stop
	stop = Kit.OnStep(frame, function(dt)
		clock += dt
		local at = clock / Theme.Motion.Wipe
		felt.Position = UDim2.fromOffset(at * (width + 260), 0)
		for _, block in blocks do
			if block.object.Visible and at > block.x then
				block.object.Visible = false
			end
		end
		if at >= 1 then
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

-- A ruled line with chalk dust lying along it.
function Fx.SandLine(parent: Instance, options)
	local holder = Kit.New("Frame", {
		Name = "SandLine",
		Position = options.Position,
		Size = UDim2.fromOffset(options.Width, 7),
	})
	Kit.Rule(holder, { Width = options.Width, Position = UDim2.fromOffset(0, 2), Color = options.Color or Theme.Color.Muted, Ground = Theme.Color.Surface, Seed = options.Seed })
	for index = 1, options.Count or 26 do
		-- Dust gathers in heaps, so the spread is bent towards a few nodes.
		local at = Fx.Hash(index * 11 + (options.Seed or 0))
		at = math.clamp(at + math.sin(at * math.pi * 10) * 0.032, 0, 1)
		local size = 1.4 + Fx.Hash(index * 13) * 1.4
		Kit.New("Frame", {
			BackgroundTransparency = 0,
			BackgroundColor3 = Theme.Color.Muted,
			Position = UDim2.new(at, 0, 0, 9 + Fx.Hash(index * 17) ^ 2 * 12),
			Size = UDim2.fromOffset(size, size),
			Parent = holder,
		})
	end
	holder.Parent = parent
	return holder
end

return Fx
