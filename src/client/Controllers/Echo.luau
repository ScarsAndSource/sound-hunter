--!nonstrict
-- Sound made visible. A noise is a front that crosses the building: it flashes on every surface it lands on (World/Sonar),
-- catches the edges as it goes by, and leaves the dark to close behind it.
-- Everything is pooled: after start-up nothing here creates or destroys an instance until the quality tier changes.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)
local Kit = script.Parent.Parent.World
local Marks = require(Kit.Marks)
local Quality = require(Kit.Quality)
local Ramp = require(Kit.Ramp)
local Ring = require(Kit.Ring)
local Sonar = require(Kit.Sonar)

local Echo = {
	TimeScale = 1, -- the replay slows rings down together with the bodies
}

local S
local KIND = Config.Noise
local SPEED = Config.Echo.WaveSpeed
local LAST = Ramp.Steps
local CELL = 12
local STRIDE = 4096 -- cell key = x * STRIDE + z
local PARK = Ring.Park
local AMBER = 14
local BUCKETS = 160 -- one per stud travelled; the longest radius is 95
local SCORE_BINS = 64
local HELD = 4 -- how brightly a held edge burns: a step of the ramp
local FAINT = 0.3 -- how bright a ring is next to the numbers below: the surfaces are the picture, the ring only leads the eye
local THIN = 0.5

--[[
	The figure each noise draws. rings = { delay, speed, width, brightness, wobble, mode }. Modes:
	jag (torn edge), crescent (front half only), breathe (swells and sinks), collapse (runs inwards).
	reveal: how brightly edges catch the wave. share: how much of the edge pool one noise may use. light: pulse of real light.
]]
local FIGURES = {
	[KIND.Step] = { rings = { { 0, 1, 0.3, 1.5, 0.006 }, { 0.055, 1, 0.12, 0.6, 0.012, trail = true } }, reveal = 0.6, share = 0.3, light = 0.5, fade = 0.85 },
	[KIND.Clap] = { rings = { { 0, 1, 0.55, 3.4, 0.004 }, { 0.09, 1, 0.3, 1.8, 0.01 }, { 0.13, 1, 0.1, 0.9, 0.02, trail = true } }, reveal = 1, share = 0.85, light = 1.5, fade = 1.35 },
	[KIND.Bottle] = { rings = { { 0, 1.05, 0.4, 2.6, 0.02 }, { 0.05, 0.8, 0.1, 1.2, 0.05, trail = true } }, reveal = 0.88, share = 0.6, light = 1.1, fade = 1.05, shards = 14 },
	[KIND.Strike] = { rings = { { 0, 1.2, 0.7, 3, 0.01, "crescent" }, { 0.03, 1, 0.16, 1, 0.01 } }, reveal = 0.75, share = 0.45, light = 0.9, fade = 0.8 },
	[KIND.Elim] = { rings = { { 0, 1, 0.8, 4, 0.01 }, { 0.12, 0.7, 0.3, 2, 0.03 }, { 0, 0.5, 0.35, 3, 0.02, "collapse" } }, reveal = 0.95, share = 0.7, light = 1.7, fade = 1.5 },
	[KIND.Flare] = { rings = { { 0, 1.3, 1, 4, 0.004 }, { 0.14, 1.3, 0.5, 2.4, 0.008 }, { 0.28, 1.3, 0.25, 1.4, 0.012 } }, reveal = 0, share = 0, light = 2, fade = 1.5 },
	[KIND.ListenerStep] = { rings = { { 0, 0.85, 0.75, 2.2, 0.015 }, { 0.16, 0.85, 0.22, 1, 0.03, trail = true } }, reveal = 0.8, share = 0.45, light = 1.1, fade = 1 },
	[KIND.Scream] = { rings = { { 0, 1.05, 0.3, 4.2, 0.045, "jag" }, { 0.1, 0.95, 0.2, 2.4, 0.07, "jag" }, { 0.2, 0.85, 0.2, 1.4, 0.03 } }, reveal = 1, share = 0.85, light = 2, fade = 1.6 },
	[KIND.Hazard] = { rings = { { 0, 1, 0.45, 2.6, 0.02 }, { 0.09, 0.95, 0.2, 1.4, 0.04 }, { 0.18, 0.9, 0.1, 0.9, 0.06, trail = true } }, reveal = 0.85, share = 0.5, light = 1.1, fade = 1.2, colour = AMBER },
	[KIND.Hum] = { rings = { { 0, 0.14, 0.14, 1, 0.01, "breathe" } }, reveal = 0.22, share = 0.05, light = 0.3, fade = 1.4 },
	[KIND.Heartbeat] = { rings = { { 0, 0.75, 0.36, 2, 0.004 }, { 0.24, 0.75, 0.2, 1.2, 0.004 } }, reveal = 0.45, share = 0.2, light = 0.5, fade = 0.7 },
	[KIND.Snore] = { rings = { { 0, 0.16, 0.5, 0.8, 0.03, "breathe" } }, reveal = 0.2, share = 0.12, light = 0.35, fade = 1.8 },
}

local function steps(rings, reveal, light)
	return { rings = rings, reveal = reveal, share = 0.3, light = light, fade = 0.9 }
end

-- What the floor does to a footstep.
local SURFACES = {
	Carpet = steps({ { 0, 0.8, 0.16, 0.8, 0 } }, 0.42, 0.25),
	Metal = steps({ { 0, 1.1, 0.24, 1.8, 0.03 }, { 0.05, 1.1, 0.16, 1.3, 0.05 }, { 0.1, 1.1, 0.1, 1, 0.07 }, { 0.15, 1.1, 0.07, 0.7, 0.09, trail = true } }, 0.72, 0.7),
	Water = steps({ { 0, 0.6, 0.26, 1.6, 0.012 }, { 0.15, 0.6, 0.2, 1.1, 0.018 }, { 0.3, 0.6, 0.12, 0.8, 0.024 } }, 0.58, 0.5),
	Glass = steps({ { 0, 1, 0.3, 2, 0.02 }, { 0.05, 1.05, 0.08, 1.2, 0.08, trail = true } }, 0.72, 0.8),
}
SURFACES.Glass.shards = 6

local HAZARDS = {
	Bell = { rings = { { 0, 1, 0.4, 2.6, 0.01 }, { 0.13, 1, 0.3, 2, 0.015 }, { 0.26, 1, 0.22, 1.5, 0.02 }, { 0.39, 1, 0.14, 1.1, 0.025, trail = true } }, reveal = 0.9, share = 0.6, light = 1.2, fade = 1.6, colour = AMBER },
	Door = { rings = { { 0, 0.9, 0.2, 1.7, 0.03 }, { 0.14, 0.9, 0.14, 1.2, 0.04 }, { 0.3, 0.9, 0.08, 0.8, 0.05, trail = true } }, reveal = 0.62, share = 0.3, light = 0.7, fade = 1.2, colour = AMBER },
	Drip = { rings = { { 0, 0.3, 0.12, 1.3, 0.004 }, { 0.2, 0.3, 0.09, 0.9, 0.004 }, { 0.4, 0.3, 0.06, 0.6, 0.004, trail = true } }, reveal = 0.4, share = 0.12, light = 0.3, fade = 1.1, colour = AMBER },
	Cymbal = { rings = { { 0, 1.15, 0.3, 2.8, 0.06 }, { 0.05, 1.1, 0.2, 2, 0.08 }, { 0.1, 1.05, 0.12, 1.4, 0.1, trail = true } }, reveal = 0.9, share = 0.55, light = 1.2, fade = 1.3, colour = AMBER },
}
-- The Listener's other sounds. Small: a click shows you a horn and an arm's length of wall.
local TELLS = {
	Click = { rings = { { 0, 1.5, 0.2, 1.6, 0.01, "crescent" }, { 0.09, 1.5, 0.14, 1.2, 0.01, "crescent" }, { 0.17, 1.5, 0.1, 0.9, 0.01, "crescent", trail = true } }, reveal = 0.5, share = 0.16, light = 0.55, fade = 0.6 },
	Turn = { rings = { { 0, 0.4, 0.12, 0.7, 0.04, "breathe" } }, reveal = 0.3, share = 0.06, light = 0.35, fade = 0.8 },
	Drag = { rings = { { 0, 0.8, 0.14, 1.1, 0.07 }, { 0.2, 0.8, 0.1, 0.8, 0.07, trail = true } }, reveal = 0.55, share = 0.18, light = 0.6, fade = 1.1 },
	Loom = { rings = { { 0, 0.5, 0.4, 1.6, 0.03, "breathe" } }, reveal = 0.7, share = 0.3, light = 0.9, fade = 2.4 },
	Tune = { rings = { { 0, 0.3, 0.12, 0.8, 0.02, "breathe" } }, reveal = 0.3, share = 0.07, light = 0.4, fade = 0.9 },
	-- As big as yours, and red.
	Answer = { rings = { { 0, 0.9, 0.5, 2.8, 0.02 }, { 0.1, 0.9, 0.26, 1.6, 0.03 }, { 0.2, 0.9, 0.1, 0.9, 0.04, trail = true } }, reveal = 0.9, share = 0.6, light = 1.3, fade = 1.3 },
	Stand = { rings = {}, reveal = 0.3, share = 0.04, light = 0.3, fade = 0.5 }, -- the lightning does the rest
	Above = { rings = { { 0, 0.2, 0.14, 0.6, 0.02, "breathe" } }, reveal = 0.4, share = 0.1, light = 0.5, fade = 1.6 },
	Breath = { rings = { { 0, 0.2, 0.18, 0.6, 0.02, "breathe" } }, reveal = 0.22, share = 0.05, light = 0.2, fade = 1.5 },
}
Echo.Figures = FIGURES
Echo.Tells = TELLS

local folder
local clock = 0
local limit = 0
local reducedFlash = false

-- Edges of the current map, laid out as parallel arrays so that waves touch no tables of tables.
local segmentCount = 0
local segMid, segFrame, segLength, segHazard = {}, {}, {}, {}
local segTwin = {} -- where the second, lighter pass of the stroke lies
local grid = {}
local slotOf = {} -- [segment] = slot, or 0

-- Slots: one neon part each.
local parts = {}
local twins = {} -- [slot] = the second pass, for as many slots as the machine can afford
local slotSegment, slotBorn, slotHold, slotFade, slotFirst, slotLevel, slotClass, slotRamp = {}, {}, {}, {}, {}, {}, {}, {}
local slotFine = {} -- 0.3 to 1: strokes close to the eye are drawn finer, or they turn into planks
local free, freeCount = {}, 0
local active, activeCount = {}, 0
local parkParts, parkFrames, parkCount = {}, {}, 0
local scan = 0

local rings, jags = {}, {}
local lights = {}
local waves, idleWaves = {}, {}
local pending = {} -- rings waiting for their delay

-- Stroke class by ramp level: pressed hard at the wavefront, then thin, then half wiped.
local THICK = { 0.085, 0.07, 0.05, 0.04, 0.03 }
local REACH = { 1, 1, 1, 0.95, 0.76 }
local CLASS = table.create(LAST)
for level = 1, LAST do
	CLASS[level] = if level <= 2 then 1 elseif level <= 5 then 2 elseif level <= 9 then 3 elseif level <= 14 then 4 else 5
end

function Echo:Init(services)
	S = services
end

---------------------------------------------------------------- edges

local function newEdge(): Part
	local part = Instance.new("Part")
	part.Name = "Edge"
	part.Size = Vector3.new(0.1, 0.1, 1)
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

local function flushParked()
	if parkCount > 0 then
		workspace:BulkMoveTo(parkParts, parkFrames, Enum.BulkMoveMode.FireCFrameChanged)
		table.clear(parkParts)
		table.clear(parkFrames)
		parkCount = 0
	end
end

local function release(at: number)
	local slot = active[at]
	active[at] = active[activeCount]
	active[activeCount] = nil
	activeCount -= 1
	slotOf[slotSegment[slot]] = 0
	slotSegment[slot] = 0
	freeCount += 1
	free[freeCount] = slot
	parkCount += 1
	parkParts[parkCount] = parts[slot]
	parkFrames[parkCount] = PARK
	if twins[slot] then
		parkCount += 1
		parkParts[parkCount] = twins[slot]
		parkFrames[parkCount] = PARK
	end
end

-- Colour and thickness of a slot at one moment of its life.
local function shade(slot: number, level: number)
	local color = slotRamp[slot][level]
	local part, twin = parts[slot], twins[slot]
	part.Color = color
	if twin then
		twin.Color = color:Lerp(Color3.new(), 0.5)
	end
	local class = CLASS[level]
	if class ~= slotClass[slot] then
		slotClass[slot] = class
		local length = segLength[slotSegment[slot]] * REACH[class]
		local thick = THICK[class] * slotFine[slot]
		part.Size = Vector3.new(thick, thick, length)
		if twin then
			twin.Size = Vector3.new(thick * 0.55, thick * 0.55, length * 0.86)
		end
	end
end

-- Looks at a few lit edges and takes over the dimmest, if it is dimmer than the newcomer.
local function steal(level: number): number?
	local best, bestLevel = nil, level
	for _ = 1, math.min(24, activeCount) do
		scan = scan % activeCount + 1
		local slot = active[scan]
		if slotLevel[slot] > bestLevel then
			best, bestLevel = slot, slotLevel[slot]
		end
	end
	if best then
		slotOf[slotSegment[best]] = 0
	end
	return best
end

local function light(segment: number, ramp, first: number, fade: number, hold: number)
	local slot = slotOf[segment]
	if slot ~= 0 then
		if first > slotLevel[slot] then
			return -- already brighter than this ping would make it
		end
	else
		if freeCount > 0 then
			slot = free[freeCount]
			free[freeCount] = nil
			freeCount -= 1
			activeCount += 1
			active[activeCount] = slot
		else
			slot = steal(first)
			if not slot then
				return
			end
		end
		slotOf[segment] = slot
		slotSegment[slot] = segment
		parts[slot].CFrame = segFrame[segment]
		if twins[slot] then
			twins[slot].CFrame = segTwin[segment]
		end
		slotFine[slot] = math.clamp((segMid[segment] - workspace.CurrentCamera.CFrame.Position).Magnitude / 26, 0.3, 1)
		slotClass[slot] = 0
	end
	slotRamp[slot] = ramp
	slotBorn[slot] = clock
	slotHold[slot] = hold
	slotFade[slot] = fade
	slotFirst[slot] = first
	slotLevel[slot] = first
	shade(slot, first)
end

local function stepEdges()
	for at = activeCount, 1, -1 do
		local slot = active[at]
		local first = slotFirst[slot]
		local age = clock - slotBorn[slot]
		local hold = slotHold[slot]
		local level
		if hold > 0 and age < hold then
			level = if age < 0.12 then first else math.max(first, HELD) -- a held edge drops out of the flash, then burns steadily
		else
			local from = if hold > 0 then math.max(first, HELD) else first
			level = from + math.floor((age - hold) / slotFade[slot] * (LAST - from))
		end
		if level >= LAST then
			release(at)
		elseif level ~= slotLevel[slot] then
			slotLevel[slot] = level
			shade(slot, level)
		end
	end
	flushParked()
end

-- Repeatable noise from -0.5 to 0.5.
local function rough(n: number): number
	local v = math.sin(n * 127.1 + 311.7) * 43758.5453
	return v - math.floor(v) - 0.5
end

function Echo:SetSegments(segments)
	self:Clear()
	segmentCount = #segments
	table.clear(segMid)
	table.clear(segFrame)
	table.clear(segTwin)
	table.clear(segLength)
	table.clear(segHazard)
	table.clear(grid)
	slotOf = table.create(segmentCount, 0)
	for index, segment in segments do
		local along = segment.b - segment.a
		local length = math.max(along.Magnitude, 0.05)
		local direction = along / length
		local up = if math.abs(direction.Y) > 0.95 then Vector3.xAxis else Vector3.yAxis
		local mid = segment.mid or (segment.a + segment.b) * 0.5
		segMid[index] = mid
		-- Drawn by hand: a degree or so off true, a little past the corner, and never the same way twice along a wall.
		-- The error is fixed per edge, so a wall looks the same every time it is heard.
		local a, b, c = rough(index), rough(index + 0.37), rough(index + 0.71)
		local slack = math.min(0.011, 0.05 / length) -- a long edge may not wander off its wall
		local frame = if along.Magnitude > 0.01 then CFrame.lookAt(mid, mid + direction, up) else CFrame.new(mid)
		frame *= CFrame.Angles(a * slack * 2, b * slack * 2, 0)
		segFrame[index] = frame
		segTwin[index] = frame * CFrame.new(a * 0.12 + 0.05, b * 0.12 + 0.04, c * 0.3) * CFrame.Angles(b * slack * 3, c * slack * 3, 0)
		segLength[index] = length + math.min(0.34, length * 0.08) * (0.5 + c)
		segHazard[index] = segment.hazard == true
		local key = math.floor(mid.X / CELL) * STRIDE + math.floor(mid.Z / CELL)
		local cell = grid[key]
		if not cell then
			cell = {}
			grid[key] = cell
		end
		table.insert(cell, index)
	end
end

---------------------------------------------------------------- waves

local candidates, candidateDistance, candidateBin = {}, {}, {}
local bins = table.create(SCORE_BINS, 0)
local buckets = table.create(BUCKETS + 1, 0)

--[[
	Picks the edges a wave will light and sorts them by distance (counting sort, one bucket per stud). When a noise reaches
	more edges than its share of the pool, the ones the player is likeliest to be looking at win.
]]
local function launch(origin: Vector3, radius: number, speed: number, budget: number, colour: number, reveal: number, fade: number, hold: number)
	if segmentCount == 0 or budget < 1 then
		return
	end
	local camera = workspace.CurrentCamera
	local eye, look = camera.CFrame.Position, camera.CFrame.LookVector
	local count = 0
	for bin = 1, SCORE_BINS do
		bins[bin] = 0
	end
	local fromX, toX = math.floor((origin.X - radius) / CELL), math.floor((origin.X + radius) / CELL)
	local fromZ, toZ = math.floor((origin.Z - radius) / CELL), math.floor((origin.Z + radius) / CELL)
	for x = fromX, toX do
		for z = fromZ, toZ do
			local cell = grid[x * STRIDE + z]
			if cell then
				for _, segment in cell do
					local mid = segMid[segment]
					local distance = (mid - origin).Magnitude
					if distance <= radius then
						local toEye = mid - eye
						local away = toEye.Magnitude
						-- Edges behind the camera only matter when they are close enough to turn round to.
						local score = (if away > 8 and toEye:Dot(look) < 0 then away * 2.4 else away) + distance * 0.35
						local bin = math.min(SCORE_BINS, 1 + math.floor(score / 4))
						count += 1
						candidates[count] = segment
						candidateDistance[count] = distance
						candidateBin[count] = bin
						bins[bin] += 1
					end
				end
			end
		end
	end
	if count == 0 then
		return
	end
	local cutoff, room = SCORE_BINS, budget
	for bin = 1, SCORE_BINS do
		if bins[bin] > room then
			cutoff = bin
			break
		end
		room -= bins[bin]
	end
	local cutoffFull = count <= budget
	for bucket = 1, BUCKETS + 1 do
		buckets[bucket] = 0
	end
	local kept = 0
	for index = 1, count do
		local bin = candidateBin[index]
		local keep = cutoffFull or bin < cutoff
		if not keep and bin == cutoff and room > 0 then
			room -= 1
			keep = true
		end
		if keep then
			kept += 1
			candidates[kept] = candidates[index]
			candidateDistance[kept] = candidateDistance[index]
			local bucket = math.min(BUCKETS, 1 + math.floor(candidateDistance[index]))
			buckets[bucket + 1] += 1
		end
	end
	for bucket = 2, BUCKETS + 1 do
		buckets[bucket] += buckets[bucket - 1]
	end
	local wave = table.remove(idleWaves) or { order = {}, at = {} }
	for index = 1, kept do
		local bucket = math.min(BUCKETS, 1 + math.floor(candidateDistance[index]))
		buckets[bucket] += 1
		local place = buckets[bucket]
		wave.order[place] = candidates[index]
		wave.at[place] = candidateDistance[index]
	end
	wave.count = kept
	wave.next = 1
	wave.born = clock
	wave.speed = speed
	wave.radius = radius
	wave.colour = colour
	wave.reveal = reveal
	wave.fade = fade
	wave.hold = hold
	table.insert(waves, wave)
end

local function stepWaves()
	for index = #waves, 1, -1 do
		local wave = waves[index]
		local front = (clock - wave.born) * wave.speed + 1.5
		local at, order = wave.at, wave.order
		while wave.next <= wave.count and at[wave.next] <= front do
			local segment = order[wave.next]
			local far = at[wave.next] / wave.radius
			local strength = wave.reveal * (1 - 0.55 * far) * 0.86
			local first = 1 + math.floor((1 - strength) * 11)
			local band = 1 + math.min(Ramp.Bands - 1, math.floor(far * Ramp.Bands))
			local ramp = if segHazard[segment] then Ramp.Get(AMBER, 1) else Ramp.Get(wave.colour, band)
			light(segment, ramp, first, wave.fade * (1 - 0.3 * far), wave.hold)
			wave.next += 1
		end
		if wave.next > wave.count then
			waves[index] = waves[#waves]
			waves[#waves] = nil
			table.insert(idleWaves, wave)
		end
	end
end

---------------------------------------------------------------- rings

local function startRing(pool, spec, origin, radius, yaw, colour, gain)
	local slot
	for _, candidate in pool do
		if not candidate.live then
			slot = candidate
			break
		elseif not slot or candidate.gain * (1 - candidate.x) < slot.gain * (1 - slot.x) then
			slot = candidate
		end
	end
	if not slot then
		return
	end
	local faint = gain * spec[4] * FAINT
	if slot.live and slot.gain * (1 - slot.x) > faint then
		return -- every ring on screen matters more than this one
	end
	slot.live = true
	slot.spec = spec
	slot.mode = spec[6]
	slot.radius = radius
	slot.born = clock
	slot.speed = SPEED * spec[2]
	slot.gain = faint
	slot.x = 0
	slot.seed = (origin.X + origin.Z + clock * 7) % 6.28
	slot.ring:Place(origin + Vector3.new(0, 0.12 + spec[3] * 0.3, 0), yaw, Ramp.Sequence(colour), if slot.mode == "crescent" then 2 else nil)
	slot.ring:Set(0.1, 0, 0)
	slot.ring:SetLook(faint, spec[3] * THIN)
end

local TAIL = 0.22 -- seconds a ring lingers once it has gone as far as it can

local function stepRings(pool)
	for _, slot in pool do
		if slot.live then
			local spec = slot.spec
			local age = clock - slot.born
			local mode = slot.mode
			local travel = slot.radius / slot.speed
			local x = age / travel
			slot.x = math.min(x, 1)
			if age > travel + TAIL then
				slot.live = false
				slot.ring:Hide()
			else
				local reach, fade
				if mode == "breathe" then
					local swell = math.sin(math.min(1, age / (travel + TAIL)) * math.pi)
					reach, fade = slot.radius * (0.25 + 0.75 * swell), swell
				elseif mode == "collapse" then
					reach, fade = slot.radius * 0.45 * math.max(0.01, 1 - x) ^ 2, math.min(1, x * 3) * math.max(0, 1 - x)
				else
					-- It stays visible to the very edge: whoever hears a noise must also see it arrive.
					reach = slot.radius * (math.min(x, 1) + math.max(0, x - 1) * 0.12)
					fade = (0.3 + 0.7 * (1 - slot.x) ^ 1.6) * math.clamp((travel + TAIL - age) / TAIL, 0, 1)
				end
				slot.ring:Set(math.max(reach, 0.05), spec[5], slot.seed + age * 16)
				slot.ring:SetLook(slot.gain * fade, spec[3] * THIN * (0.45 + 0.55 * fade))
			end
		end
	end
end

---------------------------------------------------------------- light

local function pulse(origin: Vector3, colour: number, radius: number, strength: number)
	local best
	for _, slot in lights do
		if not slot.live then
			best = slot
			break
		elseif not best or slot.now < best.now then
			best = slot
		end
	end
	if not best then
		return
	end
	best.live = true
	best.born = clock
	best.reach = math.min(radius * 0.9, 58)
	best.peak = strength * 1.5 * (if reducedFlash then 0.35 else 1)
	best.now = best.peak
	best.attachment.Position = origin + Vector3.new(0, 1.7, 0)
	best.light.Color = Ramp.Get(colour, 2)[4]
	best.light.Range = 8
	best.light.Brightness = best.peak
	best.light.Enabled = true
end

local function stepLights()
	for _, slot in lights do
		if slot.live then
			local age = clock - slot.born
			slot.now = slot.peak * math.exp(-age * 9) -- it leaves with the front; the middle is the first place to go dark
			if slot.now < 0.03 then
				slot.live = false
				slot.light.Enabled = false
			else
				slot.light.Range = math.min(slot.reach, 8 + age * SPEED)
				slot.light.Brightness = slot.now
			end
		end
	end
end

---------------------------------------------------------------- pools

local function build(tier)
	Echo:Clear()
	limit = tier.edges
	while #parts < limit do
		local slot = #parts + 1
		parts[slot] = newEdge()
		slotSegment[slot] = 0
	end
	while #parts > limit do
		table.remove(parts):Destroy()
	end
	local doubled = math.min(tier.twins, limit)
	while #twins < doubled do
		local twin = newEdge()
		twin.Name = "Second"
		table.insert(twins, twin)
	end
	while #twins > doubled do
		table.remove(twins):Destroy()
	end
	table.clear(free)
	for slot = 1, limit do
		free[slot] = limit - slot + 1
	end
	freeCount = limit

	local jagCount = if tier.rings > 16 then 3 else 2
	local ringCount = tier.rings - jagCount
	while #rings < ringCount do
		table.insert(rings, { ring = Ring.new(folder), live = false, gain = 0, x = 0 })
	end
	while #rings > ringCount do
		table.remove(rings).ring:Destroy()
	end
	while #jags < jagCount do
		table.insert(jags, { ring = Ring.new(folder, { count = if tier.rings > 16 then 48 else 28, jagged = true, tilt = math.rad(55) }), live = false, gain = 0, x = 0 })
	end
	while #jags > jagCount do
		table.remove(jags).ring:Destroy()
	end

	while #lights < tier.lights do
		local attachment = Instance.new("Attachment")
		local bulb = Instance.new("PointLight")
		bulb.Enabled = false
		bulb.Parent = attachment
		attachment.Parent = Echo.LightHost
		table.insert(lights, { attachment = attachment, light = bulb, live = false, now = 0 })
	end
	while #lights > tier.lights do
		table.remove(lights).attachment:Destroy()
	end
	for index, slot in lights do
		slot.light.Shadows = index <= tier.shadows
	end
	Marks.Resize(folder, tier)
	Sonar.Resize(folder, Echo.LightHost, tier)
end

function Echo:Start()
	folder = Instance.new("Folder")
	folder.Name = "Echoes"
	local host = Instance.new("Part")
	host.Name = "Lights"
	host.Anchored = true
	host.CanCollide = false
	host.CanQuery = false
	host.CanTouch = false
	host.CastShadow = false
	host.Transparency = 1
	host.Size = Vector3.new(0.05, 0.05, 0.05)
	host.CFrame = CFrame.identity -- so attachment positions are world positions
	host.Parent = folder
	self.LightHost = host
	self.Folder = folder
	folder.Parent = workspace

	local palette = S.State.Settings.palette
	local function applySettings()
		local settings = S.State.Settings
		if settings.reducedFlash ~= reducedFlash or settings.palette ~= palette then
			reducedFlash = settings.reducedFlash == true
			palette = settings.palette
			Ramp.Reset(reducedFlash)
			Sonar.SetSoft(reducedFlash)
		end
		if settings.quality ~= self._quality then
			self._quality = settings.quality
			Quality.Apply(settings.quality)
		end
	end
	reducedFlash = S.State.Settings.reducedFlash == true
	Ramp.Reset(reducedFlash)
	Sonar.SetSoft(reducedFlash)
	applySettings()
	build(Quality.Tier)
	Quality.Changed:Connect(build)
	S.State.SettingsChanged:Connect(applySettings)

	local effect -- the killer's Elim cosmetic arrives without a position; the noise that follows has one
	S.State.Eliminated:Connect(function(elim)
		effect = elim.effect
	end)
	S.State.NoiseHeard:Connect(function(event)
		self:Ping(event)
		if event.k == KIND.Elim then
			Marks.Eliminate(effect, event.p, event.c)
			effect = nil
		end
	end)
	S.State.RoundChanged:Connect(function(round, previous)
		if round.phase ~= previous and (round.phase == "Drop" or round.phase == "Replay" or round.phase == "Lobby") then
			self:Clear()
		end
	end)
end

---------------------------------------------------------------- interface

-- `event.soft`: only the ring and the footprint, dimmed. The replay uses it with the lights on.
function Echo:Ping(event)
	local figure = FIGURES[event.k] or FIGURES[KIND.Step]
	if event.k == KIND.Step and SURFACES[event.f or ""] then
		figure = SURFACES[event.f]
	elseif event.k == KIND.Hazard and HAZARDS[event.f or ""] then
		figure = HAZARDS[event.f]
	elseif event.k == KIND.ListenerStep and TELLS[event.f or ""] then
		figure = TELLS[event.f]
	end
	local colour = figure.colour or event.c or 0
	local radius = math.clamp(event.r or 20, 2, 150)
	local origin = event.p
	local gain = if event.soft then 0.5 else 1
	for _, spec in figure.rings do
		-- Trailing rings are the first luxury to go.
		if not (spec.trail and (Quality.Level == 1 or event.soft)) then
			if spec[1] <= 0 then
				startRing(if spec[6] == "jag" then jags else rings, spec, origin, radius, event.y or 0, colour, gain)
			else
				table.insert(pending, { at = clock + spec[1], spec = spec, origin = origin, radius = radius, yaw = event.y or 0, colour = colour, gain = gain })
			end
		end
	end
	if event.k == KIND.Step then
		local cosmetic = event.st and self:Cosmetic(event.st)
		Marks.Footprint(origin, event.y or 0, cosmetic and cosmetic.print, colour, math.clamp(radius / 40, 0.25, 1))
	end
	if event.soft then
		return
	end
	if figure.shards then
		Marks.Shards(origin, colour, figure.shards, math.min(8, radius * 0.16))
	end
	launch(origin + Vector3.new(0, 1, 0), radius, SPEED, math.floor(limit * figure.share), colour, figure.reveal, Config.Echo.Fade * figure.fade, 0)
	pulse(origin, colour, radius, figure.light)
	self:Sound(origin, radius, colour, figure)
	if event.k == KIND.Flare then
		self:RevealAll(Config.Item.FlareReveal, colour, origin)
	end
end

-- The front itself, on everything it can reach. The lobby uses it too, where there are no edges to light.
function Echo:Sound(origin: Vector3, radius: number, colour: number, figure)
	local tier = Quality.Tier
	local loud = math.clamp(figure.light / 1.5, 0.15, 1)
	Sonar.Cast(origin, {
		radius = radius,
		speed = SPEED,
		count = math.floor(tier.dashes * math.clamp(0.12 + figure.share * 0.75, 0.1, 0.8)),
		runners = math.max(1, math.floor(tier.runners * (if loud > 0.6 then 1 else 0.5))),
		reveal = math.clamp(0.55 + figure.reveal * 0.45, 0, 1),
		life = figure.fade * 1.05,
		light = 1.1 + loud * 2.2,
		ramp = Ramp.Get(colour, 1),
		tint = Palette.Echo(colour),
	})
end

-- What a Steps cosmetic sounds and prints like: { sound, pitch, print }, or nil.
function Echo:Cosmetic(id: string)
	if self._cosmetics == nil then
		local module = Shared:FindFirstChild("Cosmetics")
		self._cosmetics = if module then require(module) else false
	end
	local entry = self._cosmetics and self._cosmetics.Get(id)
	return if entry and type(entry.value) == "table" then entry.value else nil
end

-- The whole map at once. `color` may be a palette index or a Color3; edges hold for `seconds`, then fade.
function Echo:RevealAll(seconds: number, color, origin: Vector3?)
	local index = 0
	if type(color) == "number" then
		index = color
	elseif color then
		for candidate = 1, 14 do
			if Palette.Get(candidate) == color then
				index = candidate
			end
		end
	end
	local from = origin or workspace.CurrentCamera.CFrame.Position
	launch(from + Vector3.new(0, 1, 0), BUCKETS - 1, SPEED * 1.6, limit, index, 0.95, 1.4, seconds)
end

-- Every edge there is, faintly, for a while. Rain on the roof.
function Echo:Wash(seconds: number)
	local eye = workspace.CurrentCamera.CFrame.Position
	launch(eye, 70, SPEED * 1.8, math.floor(limit * 0.8), 0, if reducedFlash then 0.5 else 1, 1.6, seconds)
end

function Echo:Clear()
	for at = activeCount, 1, -1 do
		release(at)
	end
	flushParked()
	for index = #waves, 1, -1 do
		table.insert(idleWaves, waves[index])
		waves[index] = nil
	end
	table.clear(pending)
	for _, pool in { rings, jags } do
		for _, slot in pool do
			if slot.live then
				slot.live = false
				slot.ring:Hide()
			end
		end
	end
	for _, slot in lights do
		slot.live = false
		slot.light.Enabled = false
	end
	if folder then
		Marks.Clear()
		Sonar.Clear()
	end
end

-- For tests and the performance readout.
function Echo:Stats()
	local liveRings = 0
	for _, pool in { rings, jags } do
		for _, slot in pool do
			if slot.live then
				liveRings += 1
			end
		end
	end
	return { edges = activeCount, edgePool = #parts, rings = liveRings, ringPool = #rings + #jags, lights = #lights, waves = #waves, segments = segmentCount, marks = Marks.Live(), dashes = (Sonar.Live()) }
end

function Echo:Step(dt)
	Quality.Step(dt)
	dt *= self.TimeScale
	clock += dt
	for index = #pending, 1, -1 do
		local entry = pending[index]
		if clock >= entry.at then
			table.remove(pending, index)
			startRing(if entry.spec[6] == "jag" then jags else rings, entry.spec, entry.origin, entry.radius, entry.yaw, entry.colour, entry.gain)
		end
	end
	stepEdges()
	stepWaves()
	stepRings(rings)
	stepRings(jags)
	stepLights()
	Marks.Step(dt)
	Sonar.Step(dt)
end

return Echo
