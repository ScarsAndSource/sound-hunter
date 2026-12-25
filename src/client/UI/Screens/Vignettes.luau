--!nonstrict
-- The Locker's small moving pictures: feet crossing the plate, and a person coming apart in eight different ways.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)
local Kit = require(script.Parent.Parent.Kit)
local Theme = require(script.Parent.Parent.Theme)
local Fx = require(script.Parent.Fx)

local Vignettes = {}

-- Footprints. Each mark is a list of ellipses: x, y, width, height on a 40 unit square, `hollow` draws only the rim.
local PRINTS = {
	Shoe = { { 0, -7, 15, 22 }, { 0, 13, 12, 11 } },
	Paw = { { 0, 5, 18, 15 }, { -12, -8, 7, 10 }, { -4, -13, 7, 10 }, { 5, -13, 7, 10 }, { 13, -8, 7, 10 } },
	Bar = { { 0, 0, 26, 5, square = true } },
	Dot = { { 0, 0, 11, 11 } },
	Ring = { { 0, 0, 28, 28, hollow = true }, { 0, 0, 12, 12, hollow = true } },
}
local MARKS = 8

function Vignettes.Steps(parent: Instance, size: number, color: Color3)
	local frame = Kit.New("Frame", { Name = "Steps", Size = UDim2.fromOffset(size, size), Parent = parent })
	local unit = size / 250
	local prints = {}
	for index = 1, MARKS do
		local holder = Kit.New("Frame", { Size = UDim2.fromOffset(40 * unit, 40 * unit), AnchorPoint = Vector2.new(0.5, 0.5), Parent = frame })
		local parts = {}
		for part = 1, 5 do
			local shape = Kit.New("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Visible = false, Parent = holder })
			local corner = Kit.New("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = shape })
			local rim = Kit.New("UIStroke", { Thickness = 2 * unit, Enabled = false, Parent = shape })
			parts[part] = { shape = shape, corner = corner, rim = rim }
		end
		prints[index] = { holder = holder, parts = parts, age = 99 }
	end
	local self = { Instance = frame }
	local value, step, wait, heard = nil, 0, 0, 0
	local function tint(print, amount)
		local shade = Fx.Mix(Theme.Color.Surface, color, amount)
		for _, part in print.parts do
			part.shape.BackgroundColor3 = shade
			part.rim.Color = shade
		end
	end
	function self:Set(new)
		value, step, wait, heard = new, 0, 0.15, 0
		local marks = PRINTS[new.print] or PRINTS.Shoe
		for _, print in prints do
			print.age = 99
			for index, part in print.parts do
				local mark = marks[index]
				part.shape.Visible = mark ~= nil
				if mark then
					part.shape.Position = UDim2.new(0.5, mark[1] * unit, 0.5, mark[2] * unit)
					part.shape.Size = UDim2.fromOffset(mark[3] * unit, mark[4] * unit)
					part.shape.BackgroundTransparency = if mark.hollow then 1 else 0
					part.rim.Enabled = mark.hollow == true
					part.corner.CornerRadius = if mark.square then UDim.new() else UDim.new(0.5, 0)
				end
			end
			tint(print, 0)
		end
	end
	function self:Step(dt)
		if not value then
			return
		end
		wait -= dt
		if wait <= 0 then
			wait += 0.44
			local print = prints[step % MARKS + 1]
			local side = if step % 2 == 0 then -1 else 1
			print.age = 0
			print.holder.Position = UDim2.new(0.5, (side * 24 + (Fx.Hash(step) - 0.5) * 8) * unit, 0.9, -(step % MARKS) * 0.115 * size)
			step += 1
			-- Eight steps are enough to judge a shoe by. After that it walks in silence.
			if heard < MARKS then
				heard += 1
				Fx.Play(value.sound, { volume = 0.5, pitch = value.pitch * (0.96 + math.random() * 0.08) })
			end
		end
		for _, print in prints do
			if print.age < 4 then
				print.age += dt
				tint(print, math.exp(-print.age * 0.9) * math.clamp(4 - print.age, 0, 1))
			end
		end
	end
	return self
end

-- A person made of 84 grains. Coordinates are fractions of the box, y downwards.
local GRAINS = 84
local FLOOR = 0.92

local function body(index: number): (number, number)
	local a, b = Fx.Hash(index * 3.1), Fx.Hash(index * 7.7)
	if index <= 16 then
		local turn = a * math.pi * 2
		return 0.5 + math.cos(turn) * 0.062, 0.2 + math.sin(turn) * 0.075
	elseif index <= 50 then
		return 0.5 + (a - 0.5) * (0.23 - b * 0.07), 0.31 + b * 0.29
	end
	local side = if index % 2 == 0 then -1 else 1
	return 0.5 + side * (0.052 + b * 0.02) + (a - 0.5) * 0.045, 0.61 + b * (FLOOR - 0.61)
end

local function flicker(clock: number, index: number): number
	local rate = if Kit.ReducedFlash then 3 else 18
	return Fx.Hash(math.floor(clock * rate) * 91 + index * 5.3)
end

-- Each takes (grain, time 0 to 1 since the blow, home x, home y, clock) and returns x, y and brightness.
local ENDINGS = {
	Shatter = function(index, t, x, y)
		local chunk = math.floor(Fx.Hash(math.floor(x * 9) * 7 + math.floor(y * 9)) * 1000)
		local dx, dy = Fx.Hash(chunk) - 0.5, Fx.Hash(chunk + 5) - 0.75
		return x + dx * t * 1.1, math.min(FLOOR, y + dy * t * 0.8 + t * t * 1.3), 1 - t * 0.75
	end,
	["Chalk Dust"] = function(index, t, x, y)
		local out = 1 - (1 - t) ^ 3
		local turn = Fx.Hash(index) * math.pi * 2
		return x + math.cos(turn) * out * 0.34, y + math.sin(turn) * out * 0.2 - t * 0.08, (1 - t) ^ 1.4
	end,
	Sand = function(index, t, x, y)
		local fall = math.clamp(t * 2.2 - Fx.Hash(index) * 0.5, 0, 1)
		local slide = math.clamp(t * 2 - 0.9, 0, 1) ^ 0.5
		local points = Fx.Figure(2, 5, GRAINS)
		local point = points[(index - 1) % #points + 1]
		-- The plate is seen from low down, so the figure lies flat on the floor.
		return x + (0.5 + point.X * 0.42 - x) * slide, y + (0.86 + point.Y * 0.1 - y) * fall * fall, 1
	end,
	["Tuning Fork"] = function(index, t, x, y, clock)
		local prong = if index % 2 == 0 then -1 else 1
		local pull = math.min(1, t * 5)
		local stem = Fx.Hash(index * 7.7)
		local ring = math.sin(clock * 60) * 0.035 * math.exp(-t * 3) * (1 - stem)
		local fx, fy = 0.5 + prong * 0.07 + prong * ring, 0.2 + stem * 0.42
		if index % 7 == 0 then
			fx, fy = 0.5 + (Fx.Hash(index) - 0.5) * 0.02, 0.62 + stem * 0.28
		end
		return x + (fx - x) * pull, y + (fy - y) * pull, math.clamp(1.6 - t * 1.6, 0, 1)
	end,
	["Lights Out"] = function(index, t, x, y)
		if index ~= 40 then
			return x, y, 0
		end
		return x, y + (FLOOR - y) * math.min(1, t * 2.4) ^ 2, 1 - math.clamp(t * 2 - 1, 0, 1)
	end,
	Feedback = function(index, t, x, y, clock)
		local row = math.floor(y * 22)
		local reach = math.min(t * 1.5, 1) ^ 2 * 0.42
		return math.clamp(x + (flicker(clock, row) - 0.5) * 2 * reach, 0, 1), y, if t > 0.82 then 0 else 1
	end,
	Undertow = function(index, t, x, y)
		local sink = math.clamp(t * 1.5 - (FLOOR - y) * 0.5, 0, 1)
		local swirl = sink * math.pi * 2 + index
		local wide = 0.3 * sink * (1 - sink)
		return x + math.cos(swirl) * wide, y + (FLOOR - y) * sink, 1 - math.max(0, sink - 0.75) * 4
	end,
	["Dead Channel"] = function(index, t, x, y, clock)
		local spread = math.min(1, t * 3)
		local sx, sy = 0.3 + flicker(clock, index) * 0.4, 0.12 + flicker(clock, index + 300) * 0.8
		return x + (sx - x) * spread, y + (sy - y) * spread, (0.3 + flicker(clock, index + 600) * 0.7) * math.clamp(3.4 - t * 3.4, 0, 1)
	end,
}
Vignettes.Endings = ENDINGS

local HOLD, BREAK, REST = 0.8, 1.7, 0.5

function Vignettes.Effect(parent: Instance, size: number, color: Color3)
	local frame = Kit.New("Frame", { Name = "Effect", Size = UDim2.fromOffset(size, size), Parent = parent })
	Kit.Line({ Position = UDim2.new(0, 0, FLOOR, 4), BackgroundColor3 = Theme.Color.Rule, Parent = frame })
	local dots = {}
	local grain = math.max(3, size / 72)
	for index = 1, GRAINS do
		dots[index] = Kit.New("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundTransparency = 0,
			Size = UDim2.fromOffset(grain, grain),
			Parent = frame,
		})
	end
	local self = { Instance = frame }
	local ending, clock = ENDINGS.Shatter, 0
	function self:Set(name: string)
		ending = ENDINGS[name] or ENDINGS.Shatter
		clock = 0.35
	end
	function self:Step(dt)
		clock = (clock + dt) % (HOLD + BREAK + REST)
		local t = math.clamp((clock - HOLD) / BREAK, 0, 1)
		for index, dot in dots do
			local x, y = body(index)
			local light = 1
			if t > 0 then
				x, y, light = ending(index, t, x, y, clock)
				light *= 1 - math.clamp((clock - HOLD - BREAK) / REST, 0, 1)
			else
				light = math.clamp(clock * 6, 0, 1)
			end
			dot.Visible = light > 0.02
			dot.Position = UDim2.fromScale(x, y)
			dot.BackgroundColor3 = Fx.Mix(Theme.Color.Surface, color, light)
		end
	end
	return self
end

-- A colour is its figure in sand, struck again and again.
function Vignettes.Plate(parent: Instance, size: number, colour: number)
	local frame = Kit.New("Frame", { Name = "Plate", Size = UDim2.fromOffset(size, size), Parent = parent })
	local rings = {}
	for index = 1, 2 do
		rings[index] = Kit.Arc(frame, { Radius = 0.5, Thickness = 2 })
	end
	local grains = Fx.Grains(frame, { Size = size * 0.72, Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), Count = 150 })
	grains:SetColour(colour, true)
	local self = { Instance = frame, Grains = grains }
	local clock, tint = 0, Palette.Get(colour)
	function self:Set(index: number)
		tint = Palette.Get(index)
		grains:SetColour(index)
		clock = 0
	end
	function self:Step(dt)
		clock += dt
		for index, ring in rings do
			local t = (clock / 2.2 + (index - 1) * 0.5) % 1
			if clock / 2.2 < (index - 1) * 0.5 then
				t = 0
			end
			local out = 1 - (1 - t) ^ 2
			ring:Set(0, if t > 0 then 1 else 0, 0.37 + out * 0.13)
			ring.Path.Color3 = Fx.Mix(tint, Theme.Color.Surface, t)
		end
	end
	return self
end

return Vignettes
