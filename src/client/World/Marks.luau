--!nonstrict
-- What a sound leaves behind: glowing footprints, skidding shards, dust, and grains that settle into a figure.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Chladni = require(Shared.Chladni)
local Palette = require(Shared.Palette)
local Ramp = require(script.Parent.Ramp)

local Marks = {}

local PARK = CFrame.new(0, 6000, 0)
local PRINT_LIFE = 2.6
local PRINT_PARTS = 4
local LAST = Ramp.Steps
local rng = Random.new()

-- Each print is up to four flat pieces: { x, z, width, length, turn }. Forward is -Z, x is mirrored for the left foot.
local PRINTS = {
	Shoe = { { 0, -0.22, 0.36, 0.62, 0 }, { -0.02, 0.36, 0.28, 0.26, 0 } },
	Paw = { { 0, 0.12, 0.36, 0.3, 0 }, { -0.22, -0.22, 0.1, 0.24, 0.35 }, { 0, -0.34, 0.1, 0.28, 0 }, { 0.22, -0.22, 0.1, 0.24, -0.35 } },
	Bar = { { 0, 0, 0.12, 1.3, 0 } },
	Dot = { { 0, 0, 0.24, 0.24, math.pi / 4 } },
	Ring = { { 0, -0.36, 0.52, 0.07, 0 }, { 0, 0.36, 0.52, 0.07, 0 }, { -0.36, 0, 0.07, 0.52, 0 }, { 0.36, 0, 0.07, 0.52, 0 } },
}
Marks.Prints = PRINTS

local folder
local prints, motes = {}, {}
local nextPrint, nextMote = 1, 1
local liveMotes = 0
local feet = {} -- [colour] = 1 or -1, so consecutive prints alternate
local moveParts, moveFrames = {}, {}
local clock = 0

local function neon(size: Vector3): Part
	local part = Instance.new("Part")
	part.Name = "Mark"
	part.Size = size
	part.Material = Enum.Material.Neon
	part.Color = Color3.new()
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = PARK
	part.Parent = folder
	return part
end

function Marks.Resize(parent: Instance, tier)
	Marks.Clear()
	folder = parent
	while #prints < tier.prints do
		local pieces = {}
		for index = 1, PRINT_PARTS do
			pieces[index] = neon(Vector3.new(0.1, 0.03, 0.1))
		end
		table.insert(prints, { pieces = pieces, live = false, used = 0, born = 0, level = 0, ramp = nil })
	end
	while #prints > tier.prints do
		for _, piece in table.remove(prints).pieces do
			piece:Destroy()
		end
	end
	while #motes < tier.shards do
		table.insert(motes, { part = neon(Vector3.new(0.08, 0.08, 0.4)), live = false })
	end
	while #motes > tier.shards do
		table.remove(motes).part:Destroy()
	end
	nextPrint, nextMote = 1, 1
end

function Marks.Counts(): (number, number)
	return #prints * PRINT_PARTS, #motes
end

function Marks.Footprint(position: Vector3, yaw: number, style: string?, colour: number, strength: number)
	local layout = PRINTS[style] or PRINTS.Shoe
	local slot = prints[nextPrint]
	if not slot then
		return
	end
	nextPrint = nextPrint % #prints + 1
	local side = -(feet[colour] or 1)
	feet[colour] = side
	local base = CFrame.new(position + Vector3.new(0, 0.06, 0)) * CFrame.Angles(0, yaw, 0) * CFrame.new(side * 0.4, 0, 0)
	slot.live = true
	slot.born = clock
	slot.level = 0
	slot.first = 4 + math.floor((1 - math.clamp(strength, 0, 1)) * 5)
	slot.ramp = Ramp.Get(colour, 1)
	slot.used = #layout
	for index, piece in slot.pieces do
		local shape = layout[index]
		if shape then
			piece.Size = Vector3.new(shape[3], 0.03, shape[4])
			piece.CFrame = base * CFrame.new(shape[1] * side, 0, shape[2]) * CFrame.Angles(0, shape[5] * side, 0)
		else
			piece.CFrame = PARK
		end
	end
end

--[[
	One grain of light travelling from `from` to `to`. options: life, travel (seconds spent moving), lift (height of its arc),
	size, spin, delay, colour, first (how bright it starts), pull (accelerates instead of slowing down)
]]
function Marks.Mote(from: Vector3, to: Vector3, options)
	local mote = motes[nextMote]
	if not mote then
		return
	end
	nextMote = nextMote % #motes + 1
	if not mote.live then
		liveMotes += 1
	end
	mote.live = true
	mote.from, mote.to = from, to
	mote.born = clock + (options.delay or 0)
	mote.life = options.life or 0.9
	mote.travel = options.travel or mote.life
	mote.lift = options.lift or 0
	mote.pull = options.pull or false
	mote.first = options.first or 1
	mote.level = 0
	mote.ramp = Ramp.Get(options.colour or 0, options.band or 1)
	local flat = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	local facing = if flat.Magnitude > 0.01 then CFrame.lookAt(Vector3.zero, flat) else CFrame.identity
	mote.turn = facing * CFrame.Angles(options.tilt or 0, options.spin or 0, 0)
	mote.part.Size = options.size or Vector3.new(0.07, 0.07, 0.5)
end

local function around(angle: number, distance: number): Vector3
	return Vector3.new(math.cos(angle) * distance, 0, math.sin(angle) * distance)
end

-- Glass skittering over the floor.
function Marks.Shards(position: Vector3, colour: number, count: number, reach: number)
	local start = rng:NextNumber(0, 6)
	for index = 1, count do
		local angle = start + index * 2.39996 -- golden angle: evenly spread, never a visible pattern
		local distance = reach * rng:NextNumber(0.45, 1)
		local length = rng:NextNumber(0.18, 0.75)
		Marks.Mote(position + around(angle, 0.3) + Vector3.new(0, 0.1, 0), position + around(angle, distance) + Vector3.new(0, 0.08, 0), {
			colour = colour,
			life = rng:NextNumber(0.7, 1.25),
			travel = 0.55,
			lift = rng:NextNumber(0, 1.4),
			spin = rng:NextNumber(-0.6, 0.6),
			size = Vector3.new(0.05, 0.05, length),
		})
	end
end

local GRAIN = Vector3.new(0.13, 0.13, 0.13)

-- What the person you eliminate turns into. Keys are the values of the Effect cosmetics.
local EFFECTS = {
	Shatter = function(position, colour, count)
		Marks.Shards(position + Vector3.new(0, 2.4, 0), colour, count, 9)
	end,
	["Chalk Dust"] = function(position, _, count)
		for _ = 1, count do
			local angle, distance = rng:NextNumber(0, 6.28), rng:NextNumber(0.2, 3.2)
			local from = position + Vector3.new(0, rng:NextNumber(0.4, 5), 0) + around(angle, 0.3)
			Marks.Mote(from, from + around(angle, distance) + Vector3.new(0, rng:NextNumber(-0.4, 1.8), 0), {
				colour = 0, first = 6, life = rng:NextNumber(1.3, 2.2), size = GRAIN * rng:NextNumber(0.6, 2.4),
			})
		end
	end,
	Sand = function(position, colour, count)
		-- The grains fall and settle on the victim's own figure.
		local entry = Palette.Players[colour] or Palette.Players[1]
		local points = Chladni.Points(entry.mode[1], entry.mode[2], count)
		for index, point in points do
			Marks.Mote(position + Vector3.new(point.X * 0.5, 1 + (index % 9) * 0.5, point.Y * 0.4), position + Vector3.new(point.X * 3.4, 0.08, point.Y * 3.4), {
				colour = colour, life = 2.8, travel = 0.8, lift = 0.6, delay = (index % 9) * 0.03, size = GRAIN, first = 2,
			})
		end
	end,
	["Tuning Fork"] = function(position, colour, count)
		for index = 1, count do
			local side = if index % 2 == 0 then 0.55 else -0.55
			local height = 0.4 + 5 * index / count
			local from = position + Vector3.new(side, height, 0)
			Marks.Mote(from + Vector3.new(side * 0.35, 0, 0), from, {
				colour = colour, life = 1.9, travel = 0.25, size = Vector3.new(0.09, 5 / count + 0.1, 0.09), delay = index / count * 0.12,
			})
		end
	end,
	["Lights Out"] = function(position, _, count)
		for index = 1, count do
			local height = 0.2 + 5.2 * index / count
			Marks.Mote(position + Vector3.new(0, height, 0), position + Vector3.new(0, 2.6, 0), {
				colour = 0, life = 0.3, travel = 0.24, pull = true, size = Vector3.new(0.12, 5.2 / count, 0.12),
			})
		end
	end,
	Feedback = function(position, colour, count)
		for index = 1, count do
			local x = (index / count - 0.5) * 7
			local spike = math.abs(math.sin(index * 2.7)) * 4.6 + 0.3
			Marks.Mote(position + Vector3.new(x, 2.6, 0), position + Vector3.new(x * 1.15, 2.6, 0), {
				colour = colour, life = rng:NextNumber(0.35, 1), delay = math.abs(x) * 0.04, size = Vector3.new(0.09, spike, 0.09),
			})
		end
	end,
	Undertow = function(position, colour, count)
		for index = 1, count do
			local angle = index * 2.39996
			Marks.Mote(position + around(angle, rng:NextNumber(3, 6)) + Vector3.new(0, rng:NextNumber(0.1, 3.4), 0), position - Vector3.new(0, 0.6, 0), {
				colour = colour, life = 1.3, travel = 1.2, pull = true, delay = rng:NextNumber(0, 0.35), size = Vector3.new(0.06, 0.06, 0.7), first = 3,
			})
		end
	end,
	["Dead Channel"] = function(position, _, count)
		for _ = 1, count do
			local at = position + Vector3.new(rng:NextNumber(-1.1, 1.1), rng:NextNumber(0.2, 5.4), rng:NextNumber(-0.5, 0.5))
			Marks.Mote(at, at + Vector3.new(rng:NextNumber(-1.4, 1.4), 0, 0), {
				colour = 0, life = rng:NextNumber(0.1, 0.5), delay = rng:NextNumber(0, 0.7), size = Vector3.new(rng:NextNumber(0.1, 0.9), 0.07, 0.07),
			})
		end
	end,
}
Marks.Effects = EFFECTS

function Marks.Eliminate(effect: string?, position: Vector3, colour: number)
	local play = EFFECTS[effect] or EFFECTS.Shatter
	play(position, colour, math.min(#motes, 26))
end

function Marks.Step(dt: number)
	clock += dt
	for _, slot in prints do
		if slot.live then
			local level = slot.first + math.floor((clock - slot.born) / PRINT_LIFE * (LAST - slot.first))
			if level >= LAST then
				slot.live = false
				for index = 1, slot.used do
					slot.pieces[index].CFrame = PARK
				end
			elseif level ~= slot.level then
				slot.level = level
				for index = 1, slot.used do
					slot.pieces[index].Color = slot.ramp[level]
				end
			end
		end
	end
	if liveMotes == 0 then
		return
	end
	table.clear(moveParts)
	table.clear(moveFrames)
	local count = 0
	for _, mote in motes do
		local age = clock - (mote.born or 0)
		if mote.live and age >= 0 then
			count += 1
			moveParts[count] = mote.part
			local level = mote.first + math.floor(age / mote.life * (LAST - mote.first))
			if level >= LAST then
				mote.live = false
				liveMotes -= 1
				moveFrames[count] = PARK
			else
				local t = math.min(1, age / mote.travel)
				local eased = if mote.pull then t * t * t else 1 - (1 - t) ^ 3
				local position = mote.from:Lerp(mote.to, eased) + Vector3.new(0, mote.lift * 4 * t * (1 - t), 0)
				moveFrames[count] = mote.turn + position
				if level ~= mote.level then
					mote.level = level
					mote.part.Color = mote.ramp[level]
				end
			end
		end
	end
	if count > 0 then
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

function Marks.Clear()
	for _, slot in prints do
		slot.live = false
		for _, piece in slot.pieces do
			piece.CFrame = PARK
		end
	end
	for _, mote in motes do
		mote.live = false
		mote.part.CFrame = PARK
	end
	liveMotes = 0
	table.clear(feet)
end

function Marks.Live(): number
	local count = liveMotes
	for _, slot in prints do
		if slot.live then
			count += 1
		end
	end
	return count
end

return Marks
