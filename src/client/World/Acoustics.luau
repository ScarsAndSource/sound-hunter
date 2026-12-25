--!nonstrict
--[[
	How the building carries a sound. Two questions: what does a room do to a noise made inside it, and which way does the
	noise come when there is a wall in between. Both are answered from the map data, so a new map needs no new numbers.
]]
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MapKit = require(Shared.MapKit)
local Nav = require(Shared.Nav)

local Acoustics = {}

local METRE = 0.28 -- one stud in metres
local PLASTER = 0.085 -- old plaster, doors that do not fit, windows
local GLAZED = 0.045 -- tiled to the ceiling
-- Share of the sound a surface keeps for itself.
local ABSORB = { Tile = 0.03, Concrete = 0.04, Wood = 0.08, Carpet = 0.45, Metal = 0.05, Glass = 0.04, Water = 0.015 }
local PAPER = 0.3 -- furniture is mostly soft edges, gaps and books

-- What a doorway or a wall does to a voice, in decibels.
local CORNER = { mid = -2.5, high = -9, gain = 0.88 }
local THROUGH = { mid = -11, high = -34, gain = 0.62 }
local AIR = 0.09 -- decibels of treble lost per stud
local DETOUR, SLACK = 2.4, 26 -- a way round longer than this is no way round: what you hear is the wall
local EAR = Vector3.new(0, 1.6, 0) -- above a point on the floor: over desks, under door frames
local CELL = 3
local KEEP = 1.5 -- seconds a route stays good

Acoustics.Outside = { name = "", decay = 1.4, wet = -13, density = 0.9, diffusion = 0.85 }

local function measure(data, room)
	local size = (room.max - room.min) * METRE
	local volume = size.X * size.Y * size.Z
	local ground = size.X * size.Z
	local walls = 2 * (size.X + size.Z) * size.Y
	local floor = MapKit.SurfaceAt(data, Vector3.new((room.min.X + room.max.X) / 2, room.min.Y + 0.5, (room.min.Z + room.max.Z) / 2))
	return {
		name = room.name,
		volume = volume,
		surface = 2 * ground + walls,
		absorbed = ground * (ABSORB[floor] or 0.03) + (ground + walls) * (if room.walls == "Tile" then GLAZED else PLASTER),
		clutter = 0,
		long = math.max(size.X, size.Z) / math.min(size.X, size.Z),
	}
end

--[[
	{ [room name] = { decay, wet, density, diffusion } }, in the units of ReverbSoundEffect.
	Sabine: the ring lasts as long as the room is large and hard. The gym takes seconds, the library swallows it whole.
]]
function Acoustics.Rooms(data)
	local measured = {}
	for _, room in data.rooms do
		table.insert(measured, { room = room, at = measure(data, room) })
	end
	for _, box in data.boxes do
		if box.kind == "prop" then
			local p, size = box.cf.Position, box.size * METRE
			for _, entry in measured do
				local low, high = entry.room.min, entry.room.max
				if p.X >= low.X and p.X <= high.X and p.Y >= low.Y and p.Y <= high.Y and p.Z >= low.Z and p.Z <= high.Z then
					local area = 2 * (size.X * size.Y + size.Y * size.Z + size.X * size.Z)
					local soft = if box.surface == "Metal" or box.surface == "Glass" or box.surface == "Tile" then ABSORB[box.surface] else PAPER
					entry.at.absorbed += area * soft * 0.7
					entry.at.clutter += 1
					break
				end
			end
		end
	end
	local rooms = {}
	for _, entry in measured do
		local at = entry.at
		local decay = math.clamp(0.161 * at.volume / at.absorbed, 0.25, 6)
		rooms[at.name] = {
			name = at.name,
			decay = decay,
			-- The longer it rings the more of it there is next to the sound itself.
			wet = math.clamp(-14 + 4.6 * math.log(decay, 2), -22, -5),
			density = math.clamp(0.35 + at.clutter / 50, 0.35, 1),
			-- Between two long bare walls a sound flutters instead of blurring. It is how you know a corridor.
			diffusion = if at.long > 3 then 0.3 else math.clamp(0.55 + at.clutter / 80, 0.55, 1),
		}
	end
	return rooms
end

-- Where a noise seems to come from, and what is left of it.
local Paths = {}
Paths.__index = Paths

-- blocked(a, b): is there something solid between two points?
function Acoustics.Paths(data, blocked)
	return setmetatable({ nav = if data.nodes and #data.nodes > 0 then Nav.new(data) else nil, blocked = blocked, known = {}, clearedAt = 0 }, Paths)
end

local function through(source: Vector3)
	return { pos = source, mid = THROUGH.mid, high = THROUGH.high, gain = THROUGH.gain, open = false }
end

function Paths:_find(ear: Vector3, source: Vector3)
	local direct = (source - ear).Magnitude
	if not self.blocked(ear, source) then
		return { pos = source, mid = 0, high = -math.min(10, direct * AIR), gain = 1, open = true }
	end
	if not self.nav then
		return through(source)
	end
	local points = self.nav:Path(ear, source)
	local last = points[#points]
	if not last or Vector3.new(last.X - source.X, 0, last.Z - source.Z).Magnitude > 6 or math.abs(last.Y - source.Y) > 6 then
		return through(source)
	end
	local length, bend, at, heading = 0, 0, ear, nil
	local corner = points[1] + EAR
	local seen = true
	for _, point in points do
		local leg = Vector3.new(point.X - at.X, 0, point.Z - at.Z)
		if leg.Magnitude > 0.5 then
			if heading then
				bend += math.acos(math.clamp(heading:Dot(leg.Unit), -1, 1))
			end
			heading = leg.Unit
		end
		length += (point + EAR - at).Magnitude
		at = point + EAR
		seen = seen and not self.blocked(ear, at)
		if seen then
			corner = at -- the furthest place on the way that is still in plain sight: usually a doorway
		end
	end
	if length > direct * DETOUR + SLACK then
		return through(source)
	end
	local bends = math.max(1, bend / (math.pi / 2))
	local toCorner = corner - ear
	return {
		pos = if toCorner.Magnitude > 1 then ear + toCorner.Unit * length else source,
		mid = math.max(THROUGH.mid + 2, CORNER.mid * bends),
		high = math.max(THROUGH.high + 6, CORNER.high * bends - length * AIR),
		gain = math.max(THROUGH.gain, CORNER.gain ^ bends),
		open = false,
	}
end

--[[
	{ pos, mid, high, gain, open }: play the sound at `pos`, with this much taken out of it. Around a corner that is the
	doorway it comes through, as far away as it had to travel. Straight through a wall it is a thump from the true place.
]]
function Paths:Hear(ear: Vector3, source: Vector3, clock: number)
	if clock - self.clearedAt > KEEP then
		self.clearedAt = clock
		table.clear(self.known)
	end
	local key = `{math.floor(ear.X / CELL)},{math.floor(ear.Y / 8)},{math.floor(ear.Z / CELL)}:{math.floor(source.X / CELL)},{math.floor(source.Y / 8)},{math.floor(source.Z / CELL)}`
	local found = self.known[key]
	if not found then
		found = self:_find(ear, source)
		self.known[key] = found
	end
	if found.open and found.pos ~= source then
		found = table.clone(found)
		found.pos = source
	end
	return found
end

return Acoustics
