--!nonstrict
-- The Abandoned School. North is -z. West to east: 94 studs either side of the origin. Ground floor at 0, upper floor at 16.
--
-- How it plays: the Locker Hall and the South Corridor cross the school from west to east. Each has one narrow fire door
-- full of broken glass. The ways round are the gym (wide open), the boiler room (the Listener sleeps in it) and the
-- upper floor, which ends in a collapsed classroom you can slide down.
local MapKit = require(script.Parent.Parent.MapKit)

local B = MapKit.Builder()
local P = MapKit.Paint
local rgb = Color3.fromRGB
local block, piece, rod, tube, frame, mount, wall = B.block, B.piece, B.rod, B.tube, B.frame, B.mount, B.wall
local UP = 16
local GHOST = { collide = false } -- drawn, but you walk straight through it
local HAZARD = { outline = "hazard" }

-- Floors ----------------------------------------------------------------------------------------------------------

local function slab(surface, lit, x0, x1, z0, z1, y, extra)
	block("floor", surface, lit, x0, x1, (y or 0) - 1, y or 0, z0, z1, extra)
end

slab("Carpet", rgb(118, 92, 78), -95, -42, -75, -34)
slab("Wood", P.Parquet, -42, -10, -75, -34)
slab("Tile", P.Lino, -10, 24, -75, -34)
slab("Wood", P.Parquet, 24, 72, -75, -34)
slab("Tile", P.Moss, 72, 95, -75, -34)
slab("Tile", P.Lino, -95, 95, -34, -20)
slab("Concrete", P.Concrete, -95, -58, -20, 14)
slab("Tile", rgb(150, 170, 160), -58, -26, -20, 14)
slab("Concrete", P.Concrete, -26, 4, -20, 14)
slab("Tile", P.Plaster, 4, 34, -20, 14)
slab("Tile", P.Lino, 34, 48, -20, 26)
slab("Tile", P.Moss, 48, 95, -20, 30)
slab("Tile", P.Plaster, 48, 95, 30, 54)
slab("Concrete", P.Concrete, 48, 95, 54, 75)
slab("Tile", P.Lino, -95, -50, 14, 75)
slab("Wood", P.Parquet, -50, 34, 14, 26)
slab("Wood", P.Oak, -50, 26, 26, 75)
slab("Concrete", P.Concrete, 26, 48, 26, 75)

slab("Tile", P.Lino, -94, 24.5, -34.5, -19.5, UP)
slab("Wood", P.Parquet, -42.5, -10, -74, -34.5, UP)
-- The art room has a hole in it, eleven studs by twenty-six.
slab("Wood", P.Oak, -10, 2, -74, -34.5, UP)
slab("Wood", P.Oak, 13, 24.5, -74, -34.5, UP)
slab("Wood", P.Oak, 2, 13, -43.5, -34.5, UP)
slab("Wood", P.Oak, 2, 13, -74, -69.5, UP)
slab("Carpet", rgb(128, 104, 76), -58.5, -26, -19.5, 13.5, UP)
slab("Wood", P.Parquet, -26, 4.5, -19.5, 13.5, UP)
slab("Wood", P.Parquet, -94, 4.5, 13.5, 26.5, UP)

local function ceiling(x0, x1, z0, z1, y)
	block("ceiling", "Concrete", P.Plaster, x0, x1, y or 15, (y or 15) + 1, z0, z1)
end
ceiling(-94, -42.5, -74, -34.5)
ceiling(24.5, 94, -74, -34.5)
ceiling(24.5, 94, -34.5, -19.5)
ceiling(4.5, 48.5, -19.5, 26.5)
ceiling(48.5, 94, -19.5, 74)
ceiling(26.5, 48.5, 26.5, 74)
ceiling(-94, -49.5, 26.5, 74)
ceiling(-94, 24.5, -34.5, -19.5, 31)
ceiling(-42.5, 24.5, -74, -34.5, 31)
ceiling(-94, 4.5, -19.5, 26.5, 31)
ceiling(-50.5, 26.5, 26.5, 74, 31)

-- Walls -----------------------------------------------------------------------------------------------------------

local TALL = { height = 16 }
local GYM_HALL = { lower = P.Terracotta }
-- The dado runs along the corridors. Classrooms got one feature wall each, and upstairs the money ran out.
local PLAIN = { lower = P.Cream, upper = P.Cream, dado = 0 }
local PLAIN_OCHRE = { lower = rgb(206, 178, 128), upper = rgb(206, 178, 128), dado = 0 }
local PLAIN_TEAL = { lower = rgb(158, 180, 168), upper = rgb(158, 180, 168), dado = 0 }
local FIRE = { lower = rgb(190, 122, 96), upper = rgb(190, 122, 96), dado = 0 }
local UPPER_TALL = { height = 16, lower = P.Cream, dado = 0 }
local WET = { lower = P.Teal, dado = 7 }
local WARM = { lower = P.Ochre }

wall("x", -74.5, -95, 95, 0, {}, TALL)
wall("x", 74.5, -95, 95, 0, {}, TALL)
wall("z", -94.5, -74, 74, 0, {}, TALL)
wall("z", 94.5, -74, 74, 0, {}, TALL)

wall("x", -34, -94, 94, 0, { { -76, 8 }, { -34, 7 }, { -3, 7 }, { 36, 8 }, { 84, 7 } })
wall("x", -20, -94, 94, 0, { { -90.5, 7 }, { -66, 14, 12 }, { -50, 7 }, { -4, 7 }, { 12, 7 }, { 41, 10, 11 }, { 80, 8 } })
wall("x", 14, -94, 47.5, 0, { { -90.5, 7 }, { -66, 14, 12 }, { -34, 7 }, { -20, 7 }, { 28, 7 }, { 41, 10, 11 } })
wall("x", 26, -49.5, 47.5, 0, { { -36, 8 }, { 10, 8 }, { 43, 7 } }, GYM_HALL)
wall("x", 30, 48.5, 94, 0, { { 63, 16, 8, 3.6 }, { 88, 7 } }, PLAIN_OCHRE)
wall("x", 54, 48.5, 94, 0, { { 78, 7 } }, PLAIN)

wall("z", -42, -74, -34.5, 0, { { -63, 7 } }, PLAIN)
wall("z", -10, -74, -34.5, 0, {}, PLAIN_OCHRE)
wall("z", 24, -74, -34.5, 0, { { -57, 7 } }, PLAIN_TEAL)
wall("z", 72, -74, -34.5, 0, { { -48, 7 } }, PLAIN)
wall("z", -58, -19.5, 13.5, 0, {}, WET)
wall("z", -26, -19.5, 13.5, 0, {}, WET)
wall("z", 4, -19.5, 13.5, 0, {}, PLAIN_TEAL)
wall("z", 34, -19.5, 13.5, 0, {}, PLAIN)
wall("z", 48, -19.5, 74, 0, { { -8, 8 }, { 20, 7 }, { 63, 7 } }, WARM)
wall("z", -50, 14.5, 74, 0, { { 20, 9, 10 }, { 52, 8 } }, GYM_HALL)
wall("z", 26, 26.5, 74, 0, { { 50, 35, 13 } }, GYM_HALL)
wall("z", 37, 32.5, 74, 0, {}, PLAIN_OCHRE)
-- Fire doors. The two at x = -12 are the chokepoints.
wall("z", -56, -33.5, -20.5, 0, { { -29, 8, 10 } }, FIRE)
wall("z", -12, -33.5, -20.5, 0, { { -24.5, 6.5, 9 } }, FIRE)
wall("z", 28, -33.5, -20.5, 0, { { -29, 8, 10 } }, FIRE)
wall("z", 62, -33.5, -20.5, 0, { { -25, 8, 10 } }, FIRE)
wall("z", -12, 14.5, 25.5, 0, { { 18.5, 6.5, 9 } }, FIRE)

wall("z", -94.5, -34.5, 26.5, UP, {}, UPPER_TALL)
wall("x", -74.5, -42.5, 24.5, UP, {}, UPPER_TALL)
wall("x", 74.5, -50.5, 26.5, UP, {}, UPPER_TALL)
wall("x", -34, -94, 23.5, UP, { { -30, 7 }, { 17, 7 } }, PLAIN_TEAL)
wall("z", 24, -74, -19.5, UP, {}, PLAIN)
wall("z", -42, -74, -34.5, UP, {}, PLAIN)
wall("z", -10, -74, -34.5, UP, { { -64, 7 } }, PLAIN_OCHRE)
wall("x", -20, -58.5, 23.5, UP, { { -50, 7 }, { -9, 7 } }, PLAIN_TEAL)
wall("z", -58, -19.5, 13.5, UP, {}, PLAIN)
wall("z", -26, -19.5, 13.5, UP, {}, PLAIN_OCHRE)
wall("z", 4, -19.5, 26.5, UP, {}, PLAIN)
wall("x", 14, -58.5, 3.5, UP, { { -32, 7 }, { -18, 7 } }, PLAIN_OCHRE)
wall("x", 26, -94, -49.5, UP, {}, PLAIN)
wall("x", 26, 4.5, 25.5, UP, {}, PLAIN)
wall("z", -50, 26.5, 74, UP, {}, PLAIN)
wall("z", 26, 25.5, 74, UP, {}, PLAIN)
wall("z", -44, -33.5, -20.5, UP, { { -25, 8, 10 } }, PLAIN_OCHRE)

B.room("Library", -94, -42.5, 0, 15, -74, -34.5)
B.room("Form Room", -41.5, -10.5, 0, 15, -74, -34.5)
B.room("Science Lab", -9.5, 23.5, 0, 15, -74, -34.5)
B.room("Music Room", 24.5, 71.5, 0, 15, -74, -34.5)
B.room("Cloakroom", 72.5, 94, 0, 15, -74, -34.5)
B.room("Locker Hall", -94, 94, 0, 15, -33.5, -20.5)
B.room("Stair Hall", -94, -58.5, 0, 31, -19.5, 13.5)
B.room("Showers", -57.5, -26.5, 0, 15, -19.5, 13.5, "Tile")
B.room("Boiler Room", -25.5, 3.5, 0, 15, -19.5, 13.5)
B.room("Sick Bay", 4.5, 33.5, 0, 15, -19.5, 13.5)
B.room("East Corridor", 34.5, 47.5, 0, 15, -19.5, 25.5)
B.room("Canteen", 48.5, 94, 0, 15, -19.5, 29.5)
B.room("Kitchen", 48.5, 94, 0, 15, 30.5, 53.5, "Tile")
B.room("Scenery Dock", 48.5, 94, 0, 15, 54.5, 74)
B.room("Entrance Hall", -94, -50.5, 0, 15, 14.5, 74)
B.room("South Corridor", -49.5, 34.5, 0, 15, 14.5, 25.5)
B.room("Gymnasium", -49.5, 25.5, 0, 31, 26.5, 74)
B.room("Stage", 26.5, 36.5, 0, 15, 26.5, 74)
B.room("Backstage", 36.5, 47.5, 0, 15, 26.5, 74)
B.room("Upper Corridor", -94, 23.5, 16, 31, -33.5, -20.5)
B.room("Geography", -41.5, -10.5, 16, 31, -74, -34.5)
B.room("Art Room", -9.5, 23.5, 15, 31, -74, -34.5)
B.room("Staff Room", -57.5, -26.5, 16, 31, -19.5, 13.5)
B.room("Head's Office", -25.5, 3.5, 16, 31, -19.5, 13.5)
B.room("Gallery", -94, 3.5, 16, 31, 14.5, 26)

-- Shared furniture ------------------------------------------------------------------------------------------------

local function blackboard(facing, face, along, y, width)
	local f = mount(facing, face, along, y)
	piece(f, "Wood", P.Board, 0, 0, 0.12, width, 4.6, 0.24, GHOST)
	piece(f, "Wood", P.Wood, 0, -2.75, 0.35, width, 0.2, 0.7, GHOST)
end

local function shelf(x, z, degrees, length, height, y)
	local f = frame(x, y or 0, z, degrees)
	piece(f, "Wood", P.Dark, 0, height / 2, 0, length, height, 1.8)
	piece(f, "Wood", P.Wood, 0, height * 0.36, 0, length + 0.16, 0.25, 2.1, GHOST)
	if length > 12 then
		piece(f, "Wood", P.Wood, 0, height * 0.7, 0, length + 0.16, 0.25, 2.1, GHOST)
	end
end

local function bench(x, z, degrees, length, y)
	local f = frame(x, y or 0, z, degrees)
	piece(f, "Wood", P.Wood, 0, 0.9, 0, length, 1.8, 1.3)
end

local function bell(facing, face, along, id)
	local f = mount(facing, face, along, 11.4)
	tube(f, "Metal", P.Terracotta, 0, 0, 0.35, 1.3, 0.7, "z", { collide = false, outline = "hazard" })
	piece(f, "Metal", P.Iron, 0, -1.5, 0.2, 0.7, 0.9, 0.4, { collide = false, outline = "hazard" })
	local p = f * Vector3.new(0, 0, 3)
	B.hazard(id, "Bell", Vector3.new(p.X, 0, p.Z), 0, 120, 20, { 45, 70 })
end

local function globe(x, z, y, radius, stand)
	local f = frame(x, y, z, 35)
	rod(f, P.Dark, 0, 0, 0, 0, stand, 0, 0.25)
	-- A sphere drawn the way an atlas would: an equator and two meridians.
	local c = f * CFrame.new(0, stand + radius, 0) * CFrame.Angles(0, 0, math.rad(23))
	tube(c, "Wood", P.Teal, 0, 0, 0, radius, 0.3, "y")
	tube(c, "Wood", P.Teal, 0, 0, 0, radius * 0.98, 0.3, "x")
	tube(c, "Wood", P.Teal, 0, 0, 0, radius * 0.98, 0.3, "z")
	rod(c, P.Ochre, 0, -radius - 0.3, 0, 0, radius + 0.3, 0, 0.12, GHOST)
end

-- Library ---------------------------------------------------------------------------------------------------------

shelf(-87, -64, 90, 13, 9.5)
shelf(-79, -64, 90, 13, 9.5)
shelf(-71, -64, 90, 13, 9.5)
shelf(-63, -64, 90, 13, 9.5)
shelf(-88, -46, 90, 11, 9.5)
shelf(-61, -43, 90, 9, 9.5)
-- One shelf has gone over and spilled itself across the carpet.
do
	local f = frame(-73.5, 1, -47.5, 24) * CFrame.Angles(math.pi / 2, 0, 0)
	piece(f, "Wood", P.Dark, 0, 0, 0, 11, 8, 1.9)
	for i = -1, 1, 2 do
		piece(f, "Wood", P.Wood, 0, i * 1.4, 0, 11.16, 0.25, 2.2, GHOST)
	end
end
do
	local f = frame(-51, 0, -47)
	tube(f, "Wood", P.Oak, 0, 2.9, 0, 3.4, 0.3, "y")
	tube(f, "Wood", P.Dark, 0, 1.38, 0, 0.6, 2.75, "y")
	B.chair(-51, -42.2, 0, 0, P.Teal)
	B.chair(-56.4, -46, 100, 0, P.Teal, true)
end
globe(-47.2, -70, 0, 2, 3.2)
do -- issue desk
	local f = frame(-54, 0, -58)
	piece(f, "Wood", P.Wood, 0, 1.75, 0, 8, 3.5, 2)
	piece(f, "Wood", P.Oak, 0, 3.6, 0, 8.6, 0.2, 2.6)
end
B.window("+z", -74, -75, 4.6, 7, 7.6)
B.window("+x", -94, -55, 4.6, 8, 7.6)
B.lamp(-54, 15, -53.5, 3)

-- Form Room -------------------------------------------------------------------------------------------------------

blackboard("-x", -10.5, -56, 6.6, 14)
B.clock("-x", -10.5, -43, 10.5)
do
	local f = frame(-15.6, 0, -57, 86)
	piece(f, "Wood", P.Wood, 0, 3, 0, 6.4, 0.4, 3)
	piece(f, "Wood", P.Dark, 0, 1.4, 0.2, 5.6, 2.8, 1.8)
end
for i, spot in {
	{ -30, -69.5, 82 }, { -23, -68.4, 101 }, { -29.5, -61.5, 95 }, { -22.6, -60, 76 },
	{ -29, -50, 63 },
} do
	B.desk(spot[1], spot[2], spot[3])
	if i ~= 4 and i ~= 2 then
		local f = frame(spot[1], 0, spot[2], spot[3])
		local seat = f * Vector3.new(0.2, 0, -2.6)
		B.chair(seat.X, seat.Z, spot[3] + 180 + (i * 37) % 30 - 15, 0, P.Ochre, i == 5)
	end
end
do -- chairs, stacked and leaning
	local f = frame(-13, 0, -71.4, -30)
	for i = 0, 2 do
		local lean = f * CFrame.new(0, i * 0.85, i * 0.14)
		piece(lean, "Wood", P.Ochre, 0, 1.75, 0, 1.7, 0.2, 1.7)
		piece(lean, "Wood", P.Ochre, 0, 3, 0.85, 1.7, 2, 0.2)
	end
	piece(f, "Metal", P.Iron, 0, 0.83, 0, 1.4, 1.64, 1.4)
end
B.window("+z", -74, -26, 4.6, 12, 7.6)
B.lamp(-26, 15, -57, 3.4)

-- Science Lab, and the art room floor that came down into it ----------------------------------------------------------

B.ramp(Vector3.new(7.5, 0, -68), Vector3.new(7.5, 16, -43.5), 9, 0.9, "Wood", P.Oak)
do
	-- Solid rubble under the low end, so nobody gets wedged there.
	B.add("prop", "Concrete", P.Concrete, CFrame.new(7.5, 3.1, -61.2), Vector3.new(8.2, 6.2, 9.6), { shape = "Wedge" })
	for _, s in { { 1.4, -67.4, 0.7, 30, 14, 2.6 }, { 13.4, -58.6, 0.9, -24, -12, 3 }, { 2.2, -57.4, 0.6, -40, 10, 2 } } do
		local f = frame(s[1], s[3], s[2], s[4]) * CFrame.Angles(math.rad(s[5]), 0, math.rad(s[5] / 2))
		piece(f, "Concrete", P.Plaster, 0, 0, 0, s[6], 0.8, s[6] * 0.7)
	end
	-- Reinforcing bars, bent out over the edge of the hole.
	local f = frame(0, 0, 0)
	for i, x in { 3.6, 6.4, 10.8 } do
		rod(f, P.Terracotta, x, 15.4, -69.5, x + (i % 2 - 0.5), 13.6 - i % 3, -66.6 - i % 2, 0.12, GHOST)
	end
	rod(f, P.Terracotta, 2, 15.4, -58.5, 3.6, 13, -59, 0.12, GHOST)
	rod(f, P.Terracotta, 13, 15.4, -54, 11.2, 13.6, -54.6, 0.12, GHOST)
end
local function labBench(x, z, degrees, length)
	local f = frame(x, 0, z, degrees)
	piece(f, "Wood", P.Dark, 0, 1.6, 0, length - 0.8, 3.2, 2.6)
	piece(f, "Wood", P.Wood, 0, 3.35, 0, length, 0.3, 3.4)
end
labBench(-5.2, -57, 90, 12)
labBench(20.2, -69.4, 0, 6)
labBench(18.6, -45, 90, 9)
do -- the skeleton is still taking the class
	local f = frame(-6.6, 0, -70.6, 205)
	rod(f, P.Iron, 0, 0.3, 0.5, 0, 6.6, 0.5, 0.15)
	rod(f, P.Paper, 0, 3.4, 0, 0, 5.9, 0, 0.2, GHOST)
	piece(f, "Wood", P.Paper, 0, 6.4, 0, 0.8, 1, 0.9, GHOST)
	for i = 0, 1 do
		piece(f, "Wood", P.Paper, 0, 4.6 + i * 0.6, 0, 1.5 - i * 0.12, 0.15, 0.8, GHOST)
	end
	piece(f, "Wood", P.Paper, 0, 3.4, 0, 1.1, 0.5, 0.6, GHOST)
	for side = -1, 1, 2 do
		rod(f, P.Paper, side * 0.8, 5.5, 0, side * 1.1, 3, 0.1, 0.15, GHOST)
		rod(f, P.Paper, side * 0.4, 3.3, 0, side * 0.5, 0.4, 0, 0.18, GHOST)
	end
end
blackboard("+x", -9.5, -44, 6.6, 10)
B.window("+z", -74, -2, 4.6, 6, 7.6)

-- Music Room ------------------------------------------------------------------------------------------------------

block("floor", "Wood", P.Oak, 44, 71.5, 0, 0.6, -74, -61)
block("floor", "Wood", P.Oak, 44, 71.5, 0.6, 1.2, -74, -68)

do -- grand piano, lid up
	local f = frame(50, 0, -48.5, 205)
	piece(f, "Wood", P.Dark, 0, 3.1, 0.8, 5.2, 1.3, 4, HAZARD)
	piece(f, "Wood", P.Dark, -0.8, 3.1, -2.9, 3.6, 1.3, 3.4, HAZARD)
	piece(f, "Wood", P.Paper, 0, 2.7, 3.35, 4.8, 0.4, 1.1, HAZARD)
	local lid = f * CFrame.new(-2.6, 3.85, -0.9) * CFrame.Angles(0, 0, math.rad(40))
	piece(lid, "Wood", P.Dark, 2.6, 0.08, 0, 5.2, 0.16, 7.4, { outline = "hazard", collide = false })
	rod(f, P.Ochre, 1.9, 3.75, -0.4, 1.1, 6.85, -0.6, 0.15, { outline = "hazard", collide = false })
	for _, leg in { { -2.2, 2.3 }, { 2.2, 2.3 }, { -1.4, -4 } } do
		piece(f, "Wood", P.Dark, leg[1], 1.22, leg[2], 0.45, 2.44, 0.45, HAZARD)
	end
	piece(f, "Wood", P.Terracotta, 0, 1.05, 6, 3.2, 2.1, 1.4)
	B.hazard("GrandPiano", "Piano", Vector3.new(50, 0, -48.5), 6.4, 62, 6)
end

local function cymbal(x, z, y, height, id)
	local f = frame(x, y, z)
	rod(f, P.Steel, 0, 0, 0, 0, height, 0, 0.18, { outline = "hazard" })
	local top = f * CFrame.new(0, height, 0) * CFrame.Angles(math.rad(14), 0, math.rad(-9))
	tube(top, "Metal", P.Ochre, 0, 0, 0, 1.6, 0.12, "y", { outline = "hazard", collide = false })
	if id then
		B.hazard(id, "Cymbal", Vector3.new(x, y, z), 3.4, 55, 4)
	end
end
do -- drum kit on the top riser
	local f = frame(62, 1.2, -70.6, 0)
	tube(f, "Wood", P.Terracotta, 0, 1.7, 0.6, 1.7, 1.8, "z", HAZARD)
	tube(f, "Wood", P.Terracotta, -1.2, 4, 0.4, 0.8, 1, "y", HAZARD)
	tube(f, "Wood", P.Terracotta, 1.2, 4, 0.4, 0.8, 1, "y", HAZARD)
	tube(f, "Wood", P.Terracotta, 2.8, 1.3, -1.2, 1.1, 2, "y", HAZARD)
	tube(f, "Metal", P.Steel, -2.8, 2.5, -1, 0.95, 0.6, "y", HAZARD)
	cymbal(58.6, -69.6, 1.2, 5.2)
	cymbal(65.6, -69.4, 1.2, 5.6)
	B.hazard("DrumKit", "Drum", Vector3.new(62, 1.2, -69.8), 5.6, 58, 5)
end
cymbal(34.6, -52, 0, 4.6, "CymbalWest")
cymbal(65.6, -44.6, 0, 4.4, "CymbalEast")
do -- concert harp: a crooked triangle full of lines
	local f = frame(30, 0, -69, 40)
	piece(f, "Wood", P.Ochre, 0.2, 0.3, 0, 4.4, 0.6, 1.8)
	rod(f, P.Ochre, 2.2, 0.6, 0, 2.6, 8.6, 0, 0.45)
	rod(f, P.Wood, -1.6, 0.6, 0, -2.4, 6, 0, 0.6)
	rod(f, P.Ochre, -2.4, 6, 0, 0, 6.6, 0, 0.45)
	rod(f, P.Ochre, 0, 6.6, 0, 2.6, 8.6, 0, 0.45)
	for i = 0, 3 do
		local x = -1.2 + i * 0.85
		rod(f, P.Paper, x, 0.6, 0, x - 0.05, 6.1 + math.max(0, i - 1) * 0.65, 0, 0.06, GHOST)
	end
end
for i, spot in { { 42, -57, 20 }, { 54, -58, -6 } } do
	local f = frame(spot[1], 0, spot[2], spot[3])
	rod(f, P.Iron, 0, 0, 0, 0, 3.6, 0, 0.15, GHOST)
	local desk = f * CFrame.new(0, 4.2, 0) * CFrame.Angles(math.rad(-22), 0, 0)
	piece(desk, "Metal", P.Iron, 0, 0, 0, 2.1, 1.5, 0.12, GHOST)
	if i > 1 then
		B.chair(spot[1] - 0.6, spot[2] - 2.4, spot[3] + 180, 0, P.Terracotta)
	end
end
B.window("+z", -74, 40, 4.6, 6, 7.6)
B.lamp(47, 15, -56, 3)

-- Cloakroom: from the doorway they look like people ---------------------------------------------------------------------

for row, x in { 79, 87 } do
	local f = frame(x, 0, -56)
	rod(f, P.Steel, 0, 7.4, -13, 0, 7.4, 13, 0.2, GHOST)
	for i = -1, 1, 2 do
		rod(f, P.Steel, 0, 1.6, i * 12.7, 0, 7.4, i * 12.7, 0.2)
	end
	bench(x, -56, 90, 26)
	for i = 0, 5 do
		if (i + row) % 4 ~= 0 then
			local coat = f * CFrame.new(0, 0, -11 + i * 4.4) * CFrame.Angles(0, math.rad((i * 47) % 50 - 25), 0)
			local lit = ({ P.Moss, P.Terracotta, P.Teal, P.Dark, P.Ochre })[(i + row * 2) % 5 + 1]
			local length = 3.4 + (i * 5) % 3 * 0.5
			-- Shoulders, a skirt, sleeves that hang a little forward, and a hood with nobody in it.
			piece(coat, "Carpet", lit, 0, 5.75, 0, 1.5, 1.3, 0.62, GHOST)
			piece(coat, "Carpet", lit, 0, 5.2 - (length - 1.3) / 2, 0.04, 1.8, length - 1.1, 0.84, GHOST)
			tube(coat, "Carpet", lit, 0, 6.3, 0, 0.3, 1.56, "x", GHOST)
			tube(coat, "Carpet", lit, 0, 6.75, 0.08, 0.36, 0.5, "x", GHOST)
			for side = -1, 1, 2 do
				rod(coat, lit, side * 0.86, 6.25, 0, side * 1.06, 3.9, -0.22, 0.34, { collide = false, outline = false })
				B.stroke(coat, side * 1.03, 6.3, 0, side * 1.24, 3.9, -0.22)
			end
			rod(coat, P.Steel, 0, 7, 0.1, 0, 7.4, 0, 0.08, GHOST)
		end
	end
end

-- Locker Hall -----------------------------------------------------------------------------------------------------

B.lockers("+z", -33.5, -70, 4)
B.lockers("+z", -33.5, -28, 4)
B.lockers("+z", -33.5, 5, 5)
B.lockers("+z", -33.5, 44, 4)
B.lockers("-z", -20.5, -43, 4)
B.lockers("-z", -20.5, 17.5, 3)
B.lockers("-z", -20.5, 49, 3)
bell("+z", -33.5, -46, "BellWest")
bell("-z", -20.5, 5, "BellEast")
B.clock("-z", -20.5, 31.5, 10.5)
do -- locker doors hanging open: brush past one and it slams
	for i, spot in { { -14, -32, 60 }, { 48, -22.1, 125 }, { 21, -32, 72 } } do
		local f = frame(spot[1], 0, spot[2], spot[3])
		piece(f, "Metal", P.Coral, 1, 3.6, 0, 2, 6.6, 0.15, { collide = false, outline = "hazard" })
	end
	B.hazard("LockerCentre", "Locker", Vector3.new(-14, 0, -31), 3, 44, 6)
	B.hazard("LockerEast", "Locker", Vector3.new(48, 0, -23), 2.8, 44, 6)
	B.hazard("LockerMid", "Locker", Vector3.new(21, 0, -31), 2.8, 44, 6)
end
B.shards(-12, 0, -24.5, 6.6, 6, 0)
B.shards(72, 0, -28, 6, 5, 15)
B.window("-x", 94, -27, 4.6, 7, 7.6)
B.lamp(-38, 15, -27, 2.4)
B.lamp(46, 15, -27, 2.4)

-- Stair Hall ------------------------------------------------------------------------------------------------------
-- One flight up to a landing, then left to the upper corridor or right to the gallery.

block("floor", "Metal", P.Steel, -94, -86.5, 7.4, 8, -6.5, 0.5)
B.stair(Vector3.new(-73.5, 0, -3), Vector3.new(-86.5, 8, -3), 7, 5, true, true)
B.stair(Vector3.new(-90.25, 8, -6.5), Vector3.new(-90.25, 16, -19.5), 7.5, 5, false, true)
B.stair(Vector3.new(-90.25, 8, 0.5), Vector3.new(-90.25, 16, 13.5), 7.5, 5, true, false)
B.add("prop", "Concrete", P.Bottle, CFrame.new(-77.9, 2.2, -3) * CFrame.Angles(0, -math.pi / 2, 0), Vector3.new(6, 4.4, 7.6), { shape = "Wedge" })
B.rail(-86.3, -19.8, -58.6, -19.8, UP)
B.rail(-86.3, 13.8, -58.6, 13.8, UP)
B.window("+x", -94, -3, 12, 8, 14)
bench(-61, 6, 90, 8)
B.lamp(-66, 31, -3, 9)

-- Showers and toilets, flooded ----------------------------------------------------------------------------------------

local function puddle(x, z, width, depth, degrees, h)
	B.add("floor", "Water", P.Water, frame(x, h / 2, z, degrees), Vector3.new(width, h, depth), nil)
end
puddle(-42, -5, 18, 13, 6, 0.06)
puddle(-39, 4, 15, 11, -14, 0.075)
puddle(-47, -13.5, 7, 9, 12, 0.09)
puddle(-49, -24, 8, 4.4, -8, 0.06) -- it has reached the hall
for i = 0, 4 do -- cubicles
	piece(frame(-54.8, 0, -7 + i * 5), "Wood", P.Teal, 0, 4.2, 0, 5.4, 6.8, 0.25)
end
for i, angle in { 0, 55, 80 } do
	local f = frame(-52.2, 0, -6.8 + (i - 1) * 5, 90 + angle - 180)
	piece(f, "Wood", P.Teal, 2.1, 4.2, 0, 4, 6.4, 0.2, GHOST)
	tube(frame(-55.6, 0, -4.5 + (i - 1) * 5), "Tile", P.Paper, 0, 0.9, 0, 0.9, 1.8, "y")
end
block("wall", "Tile", P.Teal, -41.6, -40.6, 0, 8, -11, 5) -- basins on one side, showers on the other
for i = 0, 2 do
	local f = mount("-x", -41.6, -8 + i * 5, 0)
	piece(f, "Tile", P.Paper, 0, 2.8, 0.75, 2.4, 0.8, 1.5)
	local s = mount("+x", -40.6, -8 + i * 5, 0)
	rod(s, P.Steel, 0, 3.2, 0.2, 0, 7.4, 0.2, 0.15, GHOST)
	tube(s, "Metal", P.Steel, 0, 7.4, 0.8, 0.5, 0.2, "y", GHOST)
end
for i = 0, 1 do
	piece(frame(-29.4, 0, -11 + i * 7), "Tile", P.Teal, 0, 3.6, 0, 5.4, 7.2, 0.25)
end
B.hazard("DripBasin", "Drip", Vector3.new(-44, 0, -3), 0, 14, 3, { 4, 9 })
B.hazard("DripShower", "Drip", Vector3.new(-33, 0, 1), 0, 14, 3, { 5, 11 })

-- Boiler Room: the Listener's den -------------------------------------------------------------------------------------

do
	local f = frame(-18.4, 0, -11)
	tube(f, "Metal", P.Iron, 0, 4.6, 0, 4, 12, "x")
	piece(f, "Concrete", P.Concrete, -4, 0.8, 0, 1.4, 1.6, 6.4)
	piece(f, "Concrete", P.Concrete, 4, 0.8, 0, 1.4, 1.6, 6.4)
	tube(f, "Metal", P.Terracotta, 6.15, 4.6, 0, 2, 0.3, "x", GHOST)
	tube(f, "Metal", P.Iron, -2.5, 11.6, 0, 1, 6.8, "y")
end
tube(frame(-0.6, 0, 9.4), "Metal", P.Steel, 0, 5, 0, 2.8, 10, "y")
tube(frame(-7.4, 0, 10.4), "Metal", P.Steel, 0, 4, 0, 2.2, 8, "y")
do -- pipes
	local f = frame(0, 0, 0)
	tube(f, "Metal", P.Terracotta, -11, 12.6, 12.4, 0.5, 29, "x", GHOST)
	tube(f, "Metal", P.Terracotta, 2.6, 12.6, -3, 0.5, 30, "z", GHOST)
	tube(f, "Metal", P.Steel, -25, 10.8, 2, 0.4, 22, "z", GHOST)
	tube(f, "Metal", P.Steel, -0.6, 11.3, 9.4, 0.4, 2.6, "y", GHOST)
	tube(f, "Metal", P.Steel, -7.4, 10.3, 10.4, 0.4, 4.6, "y", GHOST)
end
B.add("floor", "Metal", P.Iron, frame(-9, 0.05, -1.5, 0), Vector3.new(13, 0.1, 10), nil)
do -- caretaker's corner
	shelf(-24.4, 3, 90, 8, 8)
	local f = frame(-12.4, 0, 10.6, 25)
	tube(f, "Metal", P.Ochre, 0, 0.8, 0, 0.8, 1.6, "y")
	rod(f, P.Wood, 0.2, 0.9, 0, 1.4, 6, 0.8, 0.18, GHOST)
end

-- Sick Bay --------------------------------------------------------------------------------------------------------

for i, spot in { { 8, 2, 90 }, { 8, 10.4, 90 }, { 30, -8.4, -90 }, { 30, 0.4, -90 } } do
	local f = frame(spot[1], 0, spot[2], spot[3])
	piece(f, "Wood", P.Paper, 0, 1.7, 0.2, 3.4, 0.9, 6.4)
	piece(f, "Metal", P.Steel, 0, 2, -3.2, 3.6, 4, 0.2)
	piece(f, "Metal", P.Steel, 0, 1.4, 3.6, 3.6, 2.8, 0.2)
	-- Curtains hide you from eyes, not ears.
	piece(f, "Carpet", P.Teal, if i % 2 == 0 then -2.6 else 2.6, 4.6, 0.4, 0.3, 6.6, 7, GHOST)
	if i % 2 == 1 then
		piece(f, "Carpet", P.Teal, 1.3, 4.6, 3.9, 2.6, 6.6, 0.3, GHOST)
	end
end
do
	local f = mount("-x", 33.5, 9, 0) -- cabinet and eye chart
	piece(f, "Metal", P.Paper, 0, 3.2, 0.9, 4, 6.4, 1.8)
	rod(f, P.Terracotta, -0.8, 4.4, 1.85, 0.8, 4.4, 1.85, 0.2, GHOST)
	rod(f, P.Terracotta, 0, 3.6, 1.85, 0, 5.2, 1.85, 0.2, GHOST)
end

-- East Corridor and South Corridor ----------------------------------------------------------------------------------

B.lockers("+x", 34.5, -6, 4)
do -- drinks machine, still humming
	local f = mount("-x", 47.5, 4, 0)
	piece(f, "Metal", P.Terracotta, 0, 4, 1.3, 4, 8, 2.6)
	piece(f, "Glass", P.Sun, -0.4, 5, 2.66, 2.4, 4.6, 0.12, GHOST)
end
bench(46.7, 10.6, 90, 5)
B.lamp(41, 15, 20, 3)

B.shards(-12, 0, 18.5, 6, 6, 90)
bench(-26, 24, 0, 9)
bench(22, 24, 0, 9)
do -- a run of lockers has come down and leans on the far wall
	local f = frame(-1, 0, 22.6, 4) * CFrame.new(0, 0.95, 0) * CFrame.Angles(math.pi / 2, 0, 0)
	for i = 0, 2 do
		piece(f, "Metal", if i == 1 then P.Terracotta else P.Coral, i * 2 - 2, 0, 0, 2, 5.2, 1.5 + (i % 2) * 0.12)
	end
end

-- Canteen ---------------------------------------------------------------------------------------------------------

local function canteenTable(x, z, degrees)
	local f = frame(x, 0, z, degrees)
	piece(f, "Wood", P.Oak, 0, 2.95, 0, 10, 0.3, 3)
	piece(f, "Metal", P.Iron, 0, 1.4, 0, 8, 2.8, 0.3)
	piece(f, "Wood", P.Wood, 0, 0.9, 2.9, 9.4, 1.8, 1.2)
	piece(f * CFrame.Angles(0, 0.05, 0), "Wood", P.Wood, 0, 0.9, -2.9, 9.4, 1.8, 1.2)
end
canteenTable(62, -11, 4)
canteenTable(64, 1.5, -8)
canteenTable(63, 14, 3)
canteenTable(85.5, -5, 84)
canteenTable(85, 12, 97)
do -- one table on its side makes a barricade
	local f = frame(73.5, 0, 22, 32)
	piece(f, "Wood", P.Oak, 0, 1.5, 0, 10, 3, 0.3)
	piece(f, "Metal", P.Iron, 0, 1.5, 1.3, 8, 0.3, 2.3)
end
piece(frame(63, 0, 28.2), "Metal", P.Steel, 0, 1.75, 0, 17, 3.5, 2.6) -- tray rail under the hatch
B.clock("+x", 48.5, 6, 10.4)
B.window("-x", 94, -11, 4.6, 8, 7.6)
B.lamp(74, 15, 4, 4)

-- Kitchen ---------------------------------------------------------------------------------------------------------

do
	piece(frame(66, 0, 42.4), "Metal", P.Steel, 0, 1.7, 0, 18, 3.4, 4)
	piece(frame(66, 0, 42.4), "Metal", P.Steel, 0, 3.5, 0, 18.6, 0.2, 4.6)
	local rack = frame(66, 0, 42.4)
	rod(rack, P.Iron, -8, 9, 0, 8, 9, 0, 0.2, GHOST)
	for i = 0, 2 do -- pans
		local x = -5 + i * 5
		tube(rack, "Metal", if i % 2 == 0 then P.Terracotta else P.Steel, x, 8.5, 0, 0.6 + i % 3 * 0.2, 0.8, "y", GHOST)
	end
	local stove = mount("+x", 48.5, 42.5, 0)
	piece(stove, "Metal", P.Iron, 0, 1.8, 1.4, 7, 3.6, 2.8)
	piece(stove, "Metal", P.Steel, 0, 11, 1.5, 7, 1.6, 3)
	for i = 0, 1 do
		tube(stove, "Metal", P.Terracotta, i * 3 - 1.5, 4.3, 1.4, 1, 1.4, "y")
	end
	local cold = mount("-x", 94, 47, 0)
	piece(cold, "Metal", P.Paper, 0, 4.4, 1.6, 4.6, 8.8, 3.2)
	local sink = mount("-z", 53.5, 61, 0)
	piece(sink, "Metal", P.Steel, 0, 1.7, 1.3, 12, 3.4, 2.6)
	B.shards(80, 0, 47.4, 6, 5, 40)
end

-- Scenery Dock ----------------------------------------------------------------------------------------------------

do
	-- A cardboard moon, big enough to hide behind.
	local moon = frame(63.5, 0, 66.4, 24)
	tube(moon, "Wood", P.Ochre, 0, 5.4, 0, 5.2, 0.4, "z")
	tube(moon, "Wood", P.Sun, 0.9, 5.9, 0.25, 3.9, 0.2, "z", GHOST)
	tube(moon, "Wood", P.Dark, 2.6, 7.4, 0.3, 0.7, 0.2, "z", GHOST)
	tube(moon, "Wood", P.Dark, -2.2, 3.4, 0.3, 1, 0.2, "z", GHOST)
	-- Castle flat.
	local castle = frame(85.6, 0, 71.6, 0)
	piece(castle, "Wood", P.Plaster, 0, 4, 0, 13, 8, 0.4)
	for i = 0, 2 do
		piece(castle, "Wood", P.Plaster, -5.55 + i * 5.55, 8.9, 0, 1.9, 1.8, 0.4)
	end
	tube(castle, "Wood", P.Dark, 0, 3.2, -0.3, 1.6, 0.2, "z", GHOST)
	-- Two painted trees.
	for i, spot in { { 55, 58.5, -60 }, { 90, 61, 40 } } do
		local tree = frame(spot[1], 0, spot[2], spot[3])
		piece(tree, "Wood", P.Dark, 0, 2, 0, 1, 4, 0.4)
		for tier = 0, 1 do
			piece(tree * CFrame.new(0, 5.2 + tier * 2.6, 0) * CFrame.Angles(0, 0, math.pi / 4), "Wood", P.Moss, 0, 0, tier * 0.12, 3.4 - tier * 0.7, 3.4 - tier * 0.7, 0.4)
		end
	end
	piece(frame(74.4, 0, 70.6, 12), "Wood", P.Wood, 0, 1.5, 0, 3, 3, 3)
end

-- Entrance Hall ---------------------------------------------------------------------------------------------------

for _, spot in { { -82, 30 }, { -62, 30 }, { -82, 58 }, { -62, 58 } } do
	tube(frame(spot[1], 0, spot[2]), "Concrete", P.Cream, 0, 7.5, 0, 0.9, 15, "y")
end
local function cup(f, scale, lit)
	local s = scale
	tube(f, "Metal", P.Dark, 0, 0.25 * s, 0, 0.75 * s, 0.5 * s, "y", GHOST)
	tube(f, "Metal", lit, 0, 1.2 * s, 0, 0.18 * s, 1.4 * s, "y", GHOST)
	tube(f, "Metal", lit, 0, 2.6 * s, 0, 0.95 * s, 1.4 * s, "y", GHOST)
	for side = -1, 1, 2 do
		rod(f, lit, side * 0.9 * s, 3.1 * s, 0, side * 1.6 * s, 2.9 * s, 0, 0.14 * s, GHOST)
		rod(f, lit, side * 1.6 * s, 2.9 * s, 0, side * 0.6 * s, 1.8 * s, 0, 0.14 * s, GHOST)
	end
end
do -- trophy case, and the one cup too big to fit in it
	local f = frame(-72, 0, 44)
	piece(f, "Wood", P.Wood, 0, 1.2, 0, 13, 2.4, 3.4)
	piece(f, "Glass", P.Glass, 0, 5.4, 0, 12.6, 6, 3, { lit = P.Glass })
	piece(f, "Wood", P.Wood, 0, 8.7, 0, 13, 0.6, 3.4)
	cup(f * CFrame.new(0, 9, 0), 1.5, P.Ochre)
end
do -- the reception desk
	local f = frame(-88, 0, 66, 45)
	piece(f, "Wood", P.Wood, 0, 1.8, 0, 9, 3.6, 1.6)
	piece(f, "Wood", P.Oak, 0, 3.7, 0, 9.6, 0.2, 2.4)
end
do -- front doors, nailed shut
	local f = mount("-z", 74, -72, 0)
	for side = -1, 1, 2 do
		piece(f, "Wood", P.Terracotta, side * 2.6, 5, 0.1, 5, 10, 0.2, GHOST)
		piece(f, "Glass", P.Sun, side * 2.6, 7, 0.18, 3, 3.6, 0.28, GHOST)
	end
	for i, tilt in { 14, -9 } do
		piece(f * CFrame.new(0, 2.4 + i * 1.9, 0.42 + i * 0.05) * CFrame.Angles(0, 0, math.rad(tilt)), "Wood", P.Oak, 0, 0, 0, 12.4, 0.9, 0.16, GHOST)
	end
	B.add("floor", "Carpet", P.Moss, frame(-72, 0.05, 67, 0), Vector3.new(12, 0.1, 9), nil)
end
B.window("+x", -94, 24, 4.6, 7, 7.6)
B.picture("-x", -50.5, 34, 8, 7, 5, P.Teal)
bench(-52.4, 38, 90, 10)
B.lamp(-72, 15, 24, 4)

-- Gymnasium -------------------------------------------------------------------------------------------------------

local function hoop(facing, face, along)
	local f = mount(facing, face, along, 0)
	rod(f, P.Iron, 0, 11.6, 0, 0, 11.6, 3.4, 0.3, GHOST)
	piece(f, "Wood", P.Paper, 0, 11.8, 3.5, 7, 4.6, 0.2, GHOST)
	tube(f, "Metal", P.Terracotta, 0, 10.2, 5, 1.1, 0.16, "y", GHOST)
end
hoop("+z", 26.5, -20)
hoop("-z", 74, -20)
do -- painted court
	local flat = { kind = "decal", collide = false }
	local centre = tube(frame(-20, 0.02, 50), "Wood", P.Terracotta, 0, 0, 0, 6, 0.04, "y", flat)
	centre.kind = "decal"
	block("decal", "Wood", P.Terracotta, -45, 9, 0.01, 0.05, 49.9, 50.1, GHOST)
end
do -- pull-out seating, half pulled
	for tier = 0, 2 do
		block("prop", "Wood", if tier % 2 == 0 then P.Wood else P.Oak, -47, -31, 0, 2 + tier * 2, 66.6 + tier * 2.4, 69 + tier * 2.4)
	end
	block("prop", "Wood", P.Wood, -9, 8, 0, 2, 69, 71.5)
	block("prop", "Wood", P.Oak, -9, 8, 0, 4, 71.5, 74)
end
do -- vaulting horse, a tapering stack
	local f = frame(-4, 0, 42, 28)
	for i = 0, 2 do
		piece(f, "Wood", if i == 2 then P.Coral else P.Oak, 0, 0.75 + i * 1.5, 0, 7 - i * 0.5, 1.5, 3 - i * 0.4)
	end
end
do -- crash mats under the broken rail: the quick way down from the gallery
	for i = 0, 2 do
		local f = frame(-7 + (i % 2) * 0.4, 0, 31 + (i % 3) * 0.3, (i * 5) % 8 - 4)
		piece(f, "Carpet", if i % 2 == 0 then P.Teal else P.Moss, 0, 1.25 + i * 2.5, 0, 9, 2.5, 6.5)
	end
end
do -- a hand bell, left in the middle of the floor. The whole hall answers it
	local f = frame(-13, 0, 57, 20)
	tube(f, "Metal", P.Ochre, 0, 0.45, 0, 0.55, 0.8, "y", { collide = false, outline = "hazard" })
	rod(f, P.Wood, 0, 0.85, 0, 0.5, 1.5, 0, 0.16, { collide = false, outline = "hazard" })
	B.hazard("GymBell", "Bell", Vector3.new(-13, 0, 57), 2.4, 120, 25)
end
for i, x in { -42, -37 } do -- ropes
	local f = frame(x, 0, 58)
	rod(f, P.Oak, 0, 2.4 + i * 1.2, 0, i % 2 * 0.6, 31, 0, 0.2, GHOST)
end
do -- wall bars
	local f = mount("+x", -49.5, 38, 0)
	for side = -1, 1, 2 do
		piece(f, "Wood", P.Wood, side * 4, 5.5, 0.4, 0.3, 11, 0.8)
	end
	for i = 1, 4 do
		rod(f, P.Oak, -4, i * 2.4, 0.6, 4, i * 2.4, 0.6, 0.2, GHOST)
	end
end
for _, x in { -30, 6 } do
	B.window("-z", 74, x, 17, 9, 10)
end
piece(mount("-x", 25.5, 50, 0), "Metal", P.Iron, 0, 21, 0.3, 14, 5, 0.6, GHOST) -- scoreboard

-- Stage and backstage ----------------------------------------------------------------------------------------------

block("floor", "Wood", P.Wood, 21, 36.5, 0, 3, 32.5, 67.5)
block("floor", "Wood", P.Wood, 26.5, 36.5, 0, 3, 67.5, 74)
block("floor", "Wood", P.Wood, 26.5, 30.5, 0, 3, 26.5, 32.5)
B.ramp(Vector3.new(15.5, 0, 36), Vector3.new(21, 3, 36), 7, 0.5, "Wood", P.Wood)
B.ramp(Vector3.new(36, 0, 29.5), Vector3.new(30.5, 3, 29.5), 6, 0.5, "Wood", P.Wood)
for i = 0, 1 do -- curtains, gathered at each side; walk through them
	for side = -1, 1, 2 do
		local f = frame(27.6 + (i % 2) * 0.5, 0, 50 + side * (16 - i * 2.2), side * (if i % 2 == 0 then 28 else -28))
		piece(f, "Carpet", P.Terracotta, 0, 8, 0, 0.3, 10, 1.8, GHOST)
	end
end
piece(frame(27.4, 0, 50), "Carpet", P.Terracotta, 0, 13.6, 0, 0.5, 2.4, 34.6, GHOST)
do
	local f = frame(24, 3, 50, 90)
	rod(f, P.Steel, 0, 0, 0, 0, 5, 0, 0.18, GHOST) -- the microphone
	rod(f, P.Steel, 0, 5, 0, 0.1, 5.3, 0.7, 0.3, GHOST)
	tube(f, "Metal", P.Iron, 0, 0.1, 0, 0.8, 0.2, "y", GHOST)
	-- Backcloth: hills and a sun.
	local cloth = mount("-x", 37 - 0.5, 50, 3)
	piece(cloth, "Carpet", rgb(150, 182, 176), 0, 6, 0.06, 30, 11, 0.12, GHOST)
	tube(cloth, "Carpet", P.Sun, 7, 8, 0.2, 2.2, 0.2, "z", GHOST)
	local throne = frame(32.6, 3, 62, 70)
	piece(throne, "Wood", P.Ochre, 0, 1, 0, 3, 2, 2.6)
	piece(throne, "Wood", P.Ochre, 0, 3.6, 1.5, 3, 7.2, 0.4)
end
do -- lighting desk, ropes and a costume rail
	local f = mount("-x", 47.5, 40, 0)
	piece(f, "Metal", P.Iron, 0, 1.6, 1, 6, 3.2, 2)
	piece(f * CFrame.new(0, 3.5, 1) * CFrame.Angles(math.rad(20), 0, 0), "Metal", P.Steel, 0, 0, 0, 6, 0.3, 1.8, GHOST)
	for i = 0, 1 do
		rod(mount("+x", 37.5, 44 + i * 1.6, 0), P.Oak, 0, 2, 0.4, 0, 15, 0.4, 0.15, GHOST)
	end
	local rail = frame(39.6, 0, 60, 90)
	rod(rail, P.Steel, -3.6, 7, 0, 3.6, 7, 0, 0.2, GHOST)
	rod(rail, P.Steel, -3.6, 0, 0, -3.6, 7, 0, 0.2)
	rod(rail, P.Steel, 3.6, 0, 0, 3.6, 7, 0, 0.2)
	for i = 0, 2 do
		piece(rail * CFrame.new(-2.2 + i * 2.1, 4.6, 0) * CFrame.Angles(0, 0.4 * (i % 2 * 2 - 1), 0), "Carpet", if i % 2 == 0 then P.Coral else P.Teal, 0, 0, 0, 1.5, 4, 0.5, GHOST)
	end
end

-- Upper Corridor --------------------------------------------------------------------------------------------------

B.lockers("-z", -20.5, -42, 4, UP)
B.lockers("+z", -33.5, -22, 4, UP)
B.window("+z", -33.5, -52, UP + 4.6, 8, 7.6)
B.window("-z", -20.5, 14, UP + 4.6, 10, 7.6)
bench(4, -22.2, 0, 7, UP)
do -- display cabinet with a stuffed something in it
	local f = frame(-62, UP, -31.8)
	piece(f, "Wood", P.Dark, 0, 1.5, 0, 6, 3, 2.4)
	piece(f, "Glass", P.Glass, 0, 5, 0, 5.8, 4, 2.2)
	piece(f, "Wood", P.Dark, 0, 7.2, 0, 6, 0.4, 2.4)
end
B.shards(-33, UP, -27, 6, 5, 20)
B.lamp(-28, 31, -27, 3)

-- Geography -------------------------------------------------------------------------------------------------------

globe(-25, -56, UP, 3, 2.6)
do -- world map
	local f = mount("+z", -73.5 - 0.5, -26, UP + 7.5)
	piece(f, "Wood", rgb(150, 180, 172), 0, 0, 0.06, 18, 9, 0.12, GHOST)
	for i, land in { { -5.8, 1.8, 4, 3 }, { -4.4, -2, 2, 3.4 }, { 1, 1.6, 2.6, 2.2 }, { 1.4, -1.4, 2.8, 3.2 }, { 5, 1.4, 5.2, 3.4 } } do
		piece(f * CFrame.new(land[1], land[2], 0.12) * CFrame.Angles(0, 0, math.rad(i * 31 % 24 - 12)), "Wood", if i % 2 == 0 then P.Ochre else P.Moss, 0, 0, 0, land[3], land[4], 0.2, GHOST)
	end
end
blackboard("+x", -41.5, -50, UP + 6.6, 12)
for i, spot in { { -35, -66, 78 }, { -34, -57, 100 }, { -16, -47, 60 } } do
	B.desk(spot[1], spot[2], spot[3], UP, P.Wood)
	local seat = frame(spot[1], UP, spot[2], spot[3]) * Vector3.new(0, 0, 2.8)
	B.chair(seat.X, seat.Z, spot[3] + (i * 29) % 34 - 17, UP, P.Teal, i == 3)
end

-- Art Room --------------------------------------------------------------------------------------------------------

for i, spot in { { -5.6, -50, 60 }, { 19.6, -52, -70 }, { 19.4, -61, -110 } } do
	local f = frame(spot[1], UP, spot[2], spot[3])
	rod(f, P.Oak, -1.5, 0, 0.7, -0.2, 6.8, -0.3, 0.2, GHOST)
	rod(f, P.Oak, 1.5, 0, 0.7, 0.2, 6.8, -0.3, 0.2, GHOST)
	piece(f * CFrame.new(0, 4.4, 0.5) * CFrame.Angles(math.rad(-9), 0, 0), "Wood", ({ P.Paper, P.Ochre, P.Coral, P.Teal, P.Paper })[i], 0, 0, 0, 3.2, 3.8, 0.2, GHOST)
end
for _, bar in { { 1.5, -56.5, 90, 25 }, { 13.5, -56.5, 90, 25 }, { 7.5, -70, 0, 11 } } do -- hoarding round the hole
	local f = frame(bar[1], UP, bar[2], bar[3])
	piece(f, "Wood", P.Ochre, 0, 1.7, 0, bar[4], 3.4, 0.2, HAZARD)
end
do -- plaster bust on a plinth
	local f = frame(20, UP, -70, -150)
	piece(f, "Wood", P.Wood, 0, 1.8, 0, 2, 3.6, 2)
	piece(f, "Concrete", P.Plaster, 0, 4.1, 0, 2.4, 1, 1.2)
	tube(f, "Concrete", P.Plaster, 0, 4.95, 0, 0.4, 0.7, "y")
	piece(f, "Concrete", P.Plaster, 0, 6.1, 0, 1.2, 1.6, 1.4)
end
for _, x in { -2, 16 } do
	B.window("+z", -74, x, UP + 3.6, 9, 9.6)
end

-- Staff Room ------------------------------------------------------------------------------------------------------

local function armchair(x, z, degrees, lit)
	local f = frame(x, UP, z, degrees)
	piece(f, "Carpet", lit, 0, 0.9, 0, 3, 1.8, 3)
	piece(f, "Carpet", lit, 0, 2.2, 1.9, 4.6, 4.4, 0.8)
	piece(f, "Carpet", lit, -1.9, 1.4, 0, 0.8, 2.8, 3)
	piece(f, "Carpet", lit, 1.9, 1.4, 0, 0.8, 2.8, 3)
end
armchair(-45, 3.4, 10, P.Moss)
armchair(-39.4, -3.4, 95, P.Terracotta)
do
	local f = frame(-45.4, UP, -3)
	tube(f, "Wood", P.Wood, 0, 1.5, 0, 2.2, 0.3, "y")
	tube(f, "Wood", P.Dark, 0, 0.68, 0, 0.4, 1.35, "y")
	local holes = mount("+x", -57.5, -2, UP) -- pigeonholes
	piece(holes, "Wood", P.Wood, 0, 4.4, 0.6, 9, 5, 1.2)
	for i = 1, 2 do
		rod(holes, P.Paper, -4.4, 1.9 + i * 1.67, 1.25, 4.4, 1.9 + i * 1.67, 1.25, 0.15, GHOST)
	end
	local urn = mount("-x", -26.5, -8, UP)
	piece(urn, "Wood", P.Oak, 0, 1.6, 1.1, 9, 3.2, 2.2)
	tube(urn, "Metal", P.Steel, 2, 4.2, 1.1, 0.8, 2, "y")
end

-- Head's Office ---------------------------------------------------------------------------------------------------

B.add("floor", "Carpet", P.Terracotta, frame(-11, UP + 0.05, -3, 0), Vector3.new(16, 0.1, 13), nil)
do
	local f = frame(-7, UP + 0.1, -3, 80)
	piece(f, "Wood", P.Dark, 0, 3.2, 0, 9, 0.5, 4.4)
	piece(f, "Wood", P.Dark, 0, 1.48, -0.6, 8, 2.95, 2.4)
	piece(f, "Wood", P.Terracotta, 0, 3.4, 5, 3, 6.6, 0.5)
	piece(f, "Wood", P.Terracotta, 0, 1, 3.6, 3, 2, 2.3)
	B.chair(-16.2, -1, -80, UP + 0.1, P.Terracotta)
	-- Grandfather clock.
	local c = mount("+x", -25.5, 6, UP)
	piece(c, "Wood", P.Dark, 0, 1.2, 0.9, 2.6, 2.4, 1.8)
	piece(c, "Wood", P.Wood, 0, 4.9, 0.8, 1.8, 5, 1.5)
	piece(c, "Wood", P.Dark, 0, 8.8, 0.9, 2.6, 2.8, 1.8)
	tube(c, "Metal", P.Paper, 0, 8.8, 1.9, 0.9, 0.2, "z", GHOST)
	rod(c, P.Ochre, 0, 6.4, 1.65, 0.3, 3.6, 1.65, 0.12, GHOST)
	tube(c, "Metal", P.Ochre, 0.3, 3.4, 1.65, 0.45, 0.12, "z", GHOST)
	for i = 0, 1 do -- filing cabinets
		piece(mount("-x", 3.5, 5 + i * 2.6, UP), "Metal", P.Moss, 0, 3, 1.2 + (i % 2) * 0.1, 2.5, 6, 2.4 + (i % 2) * 0.2)
	end
end
B.picture("-x", 3.5, -3, UP + 8.4, 5, 6.4, P.Ochre)

-- Gallery ---------------------------------------------------------------------------------------------------------

B.rail(-49.4, 26.2, -11, 26.2, UP)
B.rail(-3.4, 26.2, 3.4, 26.2, UP)
rod(frame(0, UP, 0), P.Teal, -11, 3.4, 26.2, -8.8, 0.6, 27.6, 0.25, GHOST) -- where the rail gave way
rod(frame(0, UP, 0), P.Teal, -3.4, 1.4, 26.2, -4.8, -0.8, 27.4, 0.25, GHOST)
bench(-76, 24.6, 0, 10, UP)
B.picture("-z", 25.5, -62, UP + 7.6, 8, 5, P.Teal)
do -- projector pointed at the stage
	local f = frame(-22, UP, 22.6, -30)
	piece(f, "Metal", P.Iron, 0, 1.7, 0, 1.6, 3.4, 1.6)
	piece(f, "Metal", P.Steel, 0, 4.1, 0, 1.4, 1.4, 2.6)
	tube(f, "Metal", P.Steel, 0, 5.8, -0.9, 1, 0.2, "x", GHOST)
	tube(f, "Metal", P.Steel, 0, 5.8, 1.2, 1, 0.2, "x", GHOST)
end

-- Waypoints -------------------------------------------------------------------------------------------------------

local node, link = B.node, B.link

-- Locker Hall, west to east.
node("hall1", -90.5, -27)
node("hall2", -76, -27)
node("hall3", -66, -27)
node("hallFire1", -56, -29)
node("hall4", -50, -27)
node("hall5", -34, -27)
node("hall6", -20, -26)
node("hallChoke", -12, -24.5)
node("hall7", -4, -26)
node("hall8", 12, -27)
node("hallFire2", 28, -29)
node("hall9", 36, -27)
node("hall10", 41, -27)
node("hall11", 54, -27)
node("hallFire3", 62, -25)
node("hall12", 80, -27)
node("hall13", 84, -27)
link("hall1 hall2 hall3 hallFire1 hall4 hall5 hall6 hallChoke hall7 hall8 hallFire2 hall9 hall10 hall11 hallFire3 hall12 hall13")

-- Library.
node("libDoor", -76, -34)
node("lib1", -76, -38.4)
node("lib2", -83, -39)
node("lib3", -83.6, -54.5)
node("lib4", -75, -55.5)
node("lib5", -67, -55.5)
node("lib6", -60.2, -54)
node("lib7", -83, -72)
node("lib8", -75, -72.2)
node("lib9", -67, -72.2)
node("lib10", -60.2, -72)
node("lib11", -64.6, -36.8)
node("lib14", -64.6, -54.5)
node("lib12", -56, -36.8)
node("lib15", -45, -39.4)
node("lib16", -45, -48)
node("lib13", -46.4, -55)
node("libForm", -42, -63)
link("hall2 libDoor lib1 lib2 lib3 lib4 lib5 lib6")
link("lib3 lib7 lib8 lib9 lib10 libForm")
link("lib4 lib8")
link("lib5 lib9")
link("lib1 lib11 lib14 lib6")
link("lib11 lib12 lib15 lib16 lib13")
link("lib10 lib6 lib13 libForm")

-- Form Room.
node("formDoor", -34, -34)
node("form1", -34.6, -40)
node("form2", -36.6, -52)
node("form3", -36.6, -63)
node("form4", -18.6, -40)
node("form5", -17, -48)
link("hall5 formDoor form1 form2 form3 libForm")
link("form1 form4 form5")

-- Lab and Music Room.
node("labDoor", -3, -34)
node("lab1", -2, -39)
node("lab2", 7, -39)
node("lab3", 14.8, -40)
node("lab4", 15, -53)
node("labMusic", 24, -57)
node("lab5", 18, -62)
node("lab9", 14.6, -66.4)
node("lab10", -1.7, -71)
node("lab6", 7.5, -71.6)
node("lab7", -0.9, -47)
node("lab8", -1.7, -64)
node("slideLow", 7.5, -68)
node("slideHigh", 7.5, -43.5, UP)
link("hall7 labDoor lab1 lab2 lab3 lab4 labMusic lab5 lab9 lab6 slideLow slideHigh")
link("lab1 lab7 lab8 lab10 lab6")
link("lab4 lab5")

node("musicDoor", 36, -34)
node("music1", 36, -40)
node("music2", 30, -56)
node("music3", 38, -62)
node("music4", 48, -63.6, 0.6)
node("music9", 58, -63.8, 0.6)
node("music5", 67, -64, 0.6)
node("music6", 68.4, -52)
node("musicCloak", 72, -48)
node("music7", 58, -39)
node("music8", 58.4, -53)
link("hall9 musicDoor music1 music2 music3 music4 music9 music5 music6 musicCloak")
link("labMusic music2")
link("music1 music7 music8 music6")
link("music8 music9")

node("cloakDoor", 84, -34)
node("cloak1", 83, -39.6)
node("cloak2", 75.4, -40)
node("cloak3", 75.4, -48)
node("cloak4", 75.4, -71.6)
node("cloak5", 83, -71.6)
node("cloak6", 91.4, -71.6)
node("cloak7", 91.4, -39.6)
link("musicCloak cloak3 cloak2 cloak1 cloakDoor hall13")
link("cloak3 cloak4 cloak5 cloak1")
link("cloak5 cloak6 cloak7 cloak1")

-- Stair Hall.
node("stairNorth", -66, -20)
node("stair1", -66, -10)
node("stair2", -66, -3)
node("stair3", -66, 8)
node("stairSouth", -66, 14)
node("stairFoot", -73.5, -3)
node("landing", -90.25, -3, 8)
node("landingEast", -86.5, -3, 8)
node("landingNorth", -90.25, -6.5, 8)
node("landingSouth", -90.25, 0.5, 8)
node("upNorth", -90.25, -19.5, UP)
node("upSouth", -90.25, 13.5, UP)
node("under1", -90.4, -20)
node("under2", -90.4, -3)
node("under3", -90.4, 14)
node("stair4", -82, -14)
node("stair5", -82, 8)
link("hall3 stairNorth stair1 stair2 stair3 stairSouth")
link("stair2 stairFoot landingEast landing landingNorth upNorth")
link("landing landingSouth upSouth")
link("hall1 under1 under2 under3")
link("stair1 stair4 under2 stair5 stair3")

-- Showers.
node("wetNorth", -50, -20)
node("wet1", -48.4, -14)
node("wet2", -46.8, -3)
node("wet3", -44, 9)
node("wetSouth", -34, 14)
node("wet4", -36, -14.6)
node("wet5", -36, 8)
link("hall4 wetNorth wet1 wet2 wet3 wet5 wetSouth")
link("wet1 wet4 wet5")

-- Boiler Room.
node("boilNorth", -4, -20)
node("boil1", -4, -12)
node("boil2", -4, -2)
node("boil3", -14, 0)
node("boil4", -20, 5)
node("boilSouth", -20, 14)
node("boil5", -8, 4)
link("hall7 boilNorth boil1 boil2 boil3 boil4 boilSouth")
link("boil2 boil5 boil4")

-- Sick Bay.
node("sickNorth", 12, -20)
node("sick1", 13, -10)
node("sick2", 15, 4)
node("sick3", 24, 9)
node("sickSouth", 28, 14)
node("sick4", 22.6, -9)
link("hall8 sickNorth sick1 sick2 sick3 sickSouth")
link("sick1 sick4 sick3")

-- East Corridor.
node("eastNorth", 41, -20)
node("east1", 42, -8)
node("east2", 41, 5)
node("eastMid", 41, 14)
node("east3", 42, 20)
node("eastSouth", 43, 26)
link("hall10 eastNorth east1 east2 eastMid east3 eastSouth")

-- South Corridor.
node("south1", -44, 20)
node("south2", -34, 19)
node("south3", -20, 19)
node("southChoke", -12, 18.5)
node("south4", -4, 17.6)
node("south5", 10, 20)
node("south6", 28, 20)
link("south1 south2 south3 southChoke south4 south5 south6 east3")
link("wetSouth south2")
link("boilSouth south3")
link("sickSouth south6")

-- Canteen, Kitchen, Dock.
node("canNorth", 80, -20)
node("canWest", 48, -8)
node("canWest2", 48, 20)
node("can1", 76, -14)
node("can2", 74.6, -5)
node("can3", 74.6, 8)
node("can4", 75.6, 14)
node("can5", 54, -5)
node("can6", 52, 20)
node("can7", 63, 21.4)
node("can8", 87, 23)
node("can9", 68.6, 20)
node("canSouth", 88, 30)
link("hall12 canNorth can1 can2 can3 can4 can8 canSouth")
link("east1 canWest can5 can2")
link("east3 canWest2 can6 can7 can9 can4")
link("can5 can6")
node("kit1", 87, 36)
node("kit2", 80, 40)
node("kit3", 78, 48)
node("kit4", 66, 48.2)
node("kit5", 54, 48)
node("kit6", 54, 34.4)
node("kit7", 78, 35.6)
node("kitDock", 78, 54)
link("canSouth kit1 kit2 kit3 kitDock")
link("kit3 kit4 kit5 kit6 kit7 kit2")
node("dock1", 78, 60)
node("dock2", 68, 59)
node("dock3", 58, 63)
node("dockWest", 48, 63)
node("dock4", 72, 65.6)
link("kitDock dock1 dock2 dock3 dockWest")
link("dock1 dock4 dock2")

-- Entrance Hall.
node("ent1", -66, 20)
node("ent2", -72, 34)
node("ent3", -56, 21)
node("entEast", -50, 20)
node("ent4", -58, 44)
node("ent5", -57, 52)
node("entGym", -50, 52)
node("ent6", -72, 54)
node("ent7", -72, 64)
node("ent10", -57, 63)
node("ent8", -87, 46)
node("ent9", -88, 24)
link("stairSouth ent1 ent3 entEast south1")
link("under3 ent9 ent1 ent2 ent4 ent5 entGym")
link("ent9 ent8 ent6 ent5")
link("ent2 ent8")
link("ent6 ent7 ent10 ent5")

-- Gym, stage, backstage.
node("gymWest", -44, 52)
node("gymNorth1", -36, 26)
node("gymNorth2", 10, 26)
node("gym1", -34, 33)
node("gym2", -20, 40)
node("gym3", -22, 54)
node("gym4", -8, 52)
node("gym5", 10, 34)
node("gym6", 12, 48)
node("gym7", 10, 62)
node("gym8", -20, 66)
node("ramp1", 15.5, 36)
node("ramp2", 21, 36, 3)
node("stage1", 24, 40, 3)
node("stage2", 24.4, 58, 3)
node("stage3", 33, 54, 3)
node("stage4", 33, 38, 3)
node("wing1", 28.4, 34, 3)
node("wing2", 28.4, 29.5, 3)
node("wing3", 30.5, 29.5, 3)
node("wing4", 36, 29.5)
node("back1", 43, 30)
node("back2", 42.6, 46)
node("back3", 44, 63)
link("entGym gymWest gym3 gym2 gym1 gymNorth1 south2")
link("south5 gymNorth2 gym5 ramp1 ramp2 stage1 stage2 stage3 stage4 wing1 wing2 wing3 wing4 back1")
link("stage1 stage4")
link("eastSouth back1 back2 back3 dockWest")
link("gym2 gym4 gym6 gym5")
link("gym3 gym4 gym7 gym6")
link("gym3 gym8 gym7")
link("gym6 ramp1")

-- Upper floor.
node("up1", -90, -27, UP)
node("up2", -76, -26, UP)
node("up3", -54, -26, UP)
node("upFire", -44, -25, UP)
node("up4", -30, -27, UP)
node("up5", -9, -26, UP)
node("up6", 17, -27, UP)
link("upNorth up1 up2 up3 upFire up4 up5 up6")
node("geoDoor", -30, -34, UP)
node("geo1", -29, -40, UP)
node("geo2", -29, -50, UP)
node("geo3", -28.6, -64, UP)
node("geo4", -15, -64, UP)
node("geoArt", -10, -64, UP)
node("geo5", -21, -48, UP)
link("up4 geoDoor geo1 geo2 geo3 geo4 geoArt")
link("geo1 geo5 geo4")
node("artDoor", 17, -34, UP)
node("art1", 16, -39, UP)
node("art2", 7.5, -39, UP)
node("art3", -1.6, -42, UP)
node("art4", -1.6, -64, UP)
node("art8", -1.6, -72, UP)
node("art5", 7.5, -72.1, UP)
node("art6", 16.2, -72, UP)
node("art7", 16, -50, UP)
link("up6 artDoor art1 art2 art3 art4 geoArt")
link("art2 slideHigh")
link("art4 art8 art5 art6 art7 art1")
node("staffNorth", -50, -20, UP)
node("staff1", -48, -12, UP)
node("staff2", -35, -10, UP)
node("staff3", -34, 5, UP)
node("staffSouth", -32, 14, UP)
node("staff4", -53, 4, UP)
node("staff5", -44, 9.4, UP)
link("up3 staffNorth staff1 staff2 staff3 staffSouth")
link("staff1 staff4 staff5 staff3")
node("headNorth", -9, -20, UP)
node("head1", -10, -12.6, UP)
node("head2", -20, -8, UP)
node("head3", -20, 6, UP)
node("headSouth", -18, 14, UP)
node("head4", -5, 8, UP)
link("up5 headNorth head1 head2 head3 headSouth")
link("head4 head3")
node("gal1", -90, 20, UP)
node("gal2", -72, 20, UP)
node("gal3", -52, 20, UP)
node("gal4", -32, 20, UP)
node("gal5", -17, 19, UP)
node("gal6", -6, 21, UP)
link("upSouth gal1 gal2 gal3 gal4 gal5 gal6")
link("staffSouth gal4")
link("headSouth gal5")

-- Where things start ------------------------------------------------------------------------------------------------

local function at(x, z, y)
	return Vector3.new(x, y or 0, z)
end

-- Door leaves. Nothing stops you walking through the frame; the leaf only swings. `along` is where it points when shut, `into`
-- the room it opens to. Each fills half its doorway, and creaks if you go through that half on your feet: crouch, or keep to the other side.
local DOORS = {
	{ hinge = at(-37.5, -34.2), along = at(1, 0), into = at(0, -1) },
	{ hinge = at(0.5, -34.2), along = at(-1, 0), into = at(0, -1) },
	{ hinge = at(32, -34.2), along = at(1, 0), into = at(0, -1) },
	{ hinge = at(8.5, -19.8), along = at(1, 0), into = at(0, 1) },
	{ hinge = at(-7.5, -19.8), along = at(1, 0), into = at(0, 1) },
	{ hinge = at(-46.5, -19.8), along = at(-1, 0), into = at(0, 1) },
	{ hinge = at(6, 26.2), along = at(1, 0), into = at(0, 1) },
	{ hinge = at(48.2, -12), along = at(0, 1), into = at(1, 0) },
	{ hinge = at(-53.5, -19.8, UP), along = at(1, 0), into = at(0, 1) },
	{ hinge = at(-12.5, -19.8, UP), along = at(1, 0), into = at(0, 1) },
}
for index, door in DOORS do
	B.hazard("Door" .. index, "Door", door.hinge + door.along * 1.9, 2.1, 30, 3)
end

-- Cupboards ---------------------------------------------------------------------------------------------------------

B.hide("+z", -33.5, -52, 0)
B.hide("-z", -20.5, 4, 0)
B.hide("-z", 25.5, -17, 0)
B.hide("+x", -49.5, 61, 0)
B.hide("-z", -34.5, 50, 0)
B.hide("-z", 29.5, 81, 0)
B.hide("+x", -94, 50, 0)
B.hide("-x", -58.5, -12, 0)
B.hide("+z", -33.5, 0, UP)
B.hide("+x", -57.5, -14, UP)

local function spawn(x, z, lookX, lookZ, y)
	return CFrame.lookAt(at(x, z, y), at(lookX, lookZ, y))
end

return {
	id = "School",
	name = "The Abandoned School",
	bounds = { min = Vector3.new(-94, 0, -74), max = Vector3.new(94, 31, 74) },
	boxes = B.boxes,
	rooms = B.rooms,
	strokes = B.strokes,
	lamps = B.lamps,
	doors = DOORS,
	hides = B.hides,
	hazards = B.hazards,
	nodes = B.nodes,
	links = B.links,
	spawns = {
		spawn(-91, -72, -91, -50),
		spawn(-46.4, -38, -60, -50),
		spawn(-38, -70, -36, -50),
		spawn(-5.6, -46, 2, -39),
		spawn(28, -40, 45, -40),
		spawn(68.6, -38, 50, -45),
		spawn(91.4, -46, 91, -60),
		spawn(90, -17, 76, -10),
		spawn(52, 25.6, 60, 22),
		spawn(90.8, 41, 80, 42),
		spawn(72, 57, 72, 66),
		spawn(44, 71, 43, 50),
		spawn(24, 60, 24, 45, 3),
		spawn(12, 70, 0, 55),
		spawn(-46, 30, -30, 45),
		spawn(-88, 72, -72, 60),
		spawn(-91, 34, -80, 40),
		spawn(-61, -16, -66, -3),
		spawn(-38, -70, -30, -50, UP),
		spawn(20, -40, 8, -39, UP),
		spawn(-54, 10, -45, 0, UP),
		spawn(-90, 23, -70, 20, UP),
	},
	pickups = {
		at(-91, -60), at(-67, -64), at(-47, -60), at(-20, -40), at(-2.5, -70), at(20, -56),
		at(46, -40), at(69, -70, 1.2), at(83, -56), at(-90, -31), at(-82, 11), at(-36, 1),
		at(-10, 4), at(19, 9), at(38, 10), at(76, 1), at(91, 27), at(70, 34),
		at(91, 65), at(33, 44, 3), at(40, 71), at(-20, 50), at(14, 70), at(-56, 70),
		at(-18, -70, UP), at(9, -72, UP), at(-50, 11, UP), at(-1, -16, UP), at(1, 23, UP), at(-60, -24, UP),
	},
	bottles = {
		at(-50, -67), at(-86, -36), at(-40, -44), at(-8, -36.6), at(40, -71), at(75, -36.6),
		at(22, -24), at(74, -31), at(-30, 10), at(1, -8), at(18, -16), at(50.6, 8),
		at(51, 51.4), at(89, 57), at(44, 53), at(20, 54), at(-28, 30), at(-54, 60),
		at(-92, 60), at(30, 16.6), at(-24, -38, UP), at(20.6, -30, UP), at(-23, -16, UP), at(-60, 17, UP),
	},
	den = at(-9, -1.6),
	circles = {
		at(-20, 50), at(12, 40), at(-66, 21), at(74.6, 3), at(-4, -26), at(-50, -27),
		at(41, 10), at(47, -40), at(78, 59), at(-72, 36),
	},
}
