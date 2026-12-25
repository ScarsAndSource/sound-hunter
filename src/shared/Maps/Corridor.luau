--!nonstrict
-- The tutorial: one corridor with four lessons in it. Walk, stop, throw, leave. It runs along +x from the start.
local Shared = script.Parent.Parent
local MapKit = require(Shared.MapKit)
local Config = require(Shared.Config)

local B = MapKit.Builder()
local P = MapKit.Paint
local GHOST = { collide = false }
local O = Config.TutorialOrigin
local X, Y, Z = O.X - 45, O.Y, O.Z

local function block(kind, surface, lit, x0, x1, y0, y1, z0, z1, extra)
	return B.block(kind, surface, lit, X + x0, X + x1, Y + y0, Y + y1, Z + z0, Z + z1, extra)
end

block("floor", "Wood", P.Parquet, -1, 30, -1, 0, -8, 8)
block("floor", "Tile", P.Lino, 30, 72, -1, 0, -8, 8)
block("floor", "Metal", P.Steel, 72, 91, -1, 0, -8, 8)
block("ceiling", "Concrete", P.Plaster, 0, 90, 14, 15, -7, 7)
local SHELL = { height = 15 }
B.wall("x", Z - 7.5, X - 1, X + 91, Y, {}, SHELL)
B.wall("x", Z + 7.5, X - 1, X + 91, Y, {}, SHELL)
B.wall("z", X - 0.5, Z - 7, Z + 7, Y, {}, SHELL)
B.wall("z", X + 90.5, Z - 7, Z + 7, Y, {}, SHELL)
B.wall("z", X + 30, Z - 7, Z + 7, Y, { { Z, 9, 10 } }, { height = 14 })
B.wall("z", X + 74, Z - 7, Z + 7, Y, { { Z, 8, 9.5 } }, { height = 14, lower = P.Terracotta })

-- Glass, wall to wall: there is no quiet way across.
B.shards(X + 34, Y, Z - 3.4, 6, 6.6, 0)
B.shards(X + 34, Y, Z + 3.4, 6, 6.6, 0)

-- The locker bay. Two banks with a gap between them deep enough to stand in.
B.lockers("+z", Z - 7, X + 40, 3, Y)
B.lockers("+z", Z - 7, X + 57.6, 4, Y)
B.lockers("-z", Z + 7, X + 40, 3, Y)
B.lockers("-z", Z + 7, X + 60, 3, Y)
block("prop", "Metal", P.Coral, 49.7, 50, 0, 8, -7, -2.2)
block("prop", "Metal", P.Coral, 57, 57.3, 0, 8, -7, -2.2)

B.window("-z", Z + 7, X + 11, Y + 4.4, 8, 7.4)
B.window("-z", Z + 7, X + 22, Y + 4.4, 8, 7.4)
B.picture("+z", Z - 7, X + 9, Y + 7, 6, 4.6, P.Teal)
B.picture("+z", Z - 7, X + 20, Y + 7, 4, 5, P.Ochre)
B.clock("-x", X + 73.5, Z, Y + 11.7)
B.radiator("-z", Z + 7, X + 16.5, Y, 4)
B.desk(X + 25, Z + 4.4, 24, Y)
B.chair(X + 4, Z + 5, 160, Y, P.Ochre)
B.chair(X + 26.4, Z - 5, 60, Y, P.Ochre, true)
for _, x in { 12, 45, 64 } do
	B.lamp(X + x, Y + 14, Z, 2.4)
end

do -- past the gate: the way out, and something to throw at
	local f = B.mount("-x", X + 90, Z, Y)
	for side = -1, 1, 2 do
		B.piece(f, "Wood", P.Terracotta, side * 2.1, 4.6, 0.1, 4, 9.2, 0.2, GHOST)
		B.piece(f, "Glass", P.Sun, side * 2.1, 6.4, 0.18, 2.4, 3.2, 0.28, GHOST)
	end
	B.piece(f, "Metal", P.Sun, 0, 11, 0.2, 5, 1.6, 0.4, GHOST)
	local bin = B.frame(X + 84, Y, Z - 5.4)
	B.tube(bin, "Metal", P.Steel, 0, 1.6, 0, 1.2, 3.2, "y")
	B.tube(B.frame(X + 85.5, Y, Z + 5.2), "Metal", P.Terracotta, 0, 1.8, 0, 1.3, 3.6, "y")
end

B.room("Corridor", X, X + 90, Y, Y + 14, Z - 7, Z + 7)

for i, spot in { { 6, 0 }, { 20, 0 }, { 30, 0 }, { 46, 0 }, { 53.5, -1 }, { 64, 0 }, { 74, 0 }, { 84, 0 } } do
	B.node("n" .. i, X + spot[1], Z + spot[2], Y)
end
B.node("bay", X + 53.5, Z - 4.4, Y)
B.link("n1 n2 n3 n4 n5 n6 n7 n8")
B.link("n5 bay")

local function at(x, z)
	return Vector3.new(X + x, Y, Z + z)
end

return {
	id = "Corridor",
	name = "The Quiet Corridor",
	bounds = { min = Vector3.new(X, Y, Z - 7), max = Vector3.new(X + 90, Y + 14, Z + 7) },
	boxes = B.boxes,
	rooms = B.rooms,
	hazards = {},
	strokes = B.strokes,
	lamps = B.lamps,
	nodes = B.nodes,
	links = B.links,
	spawns = { CFrame.lookAt(at(6, 0), at(20, 0)) },
	pickups = { at(66, 4) },
	bottles = { at(62, -2) },
	den = at(86, 0),
	circles = { at(45, 0) },
	-- start: where you appear. stop: the bay to stand still in. throw: where to stand to throw through the gate. exit: the far doors.
	marks = { start = at(6, 0), stop = at(53.5, -4.4), throw = at(68, 0), exit = at(87, 0) },
}
