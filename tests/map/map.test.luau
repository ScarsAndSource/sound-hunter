--!nonstrict
-- The school has to be walkable, closed and cheap to draw. The walking checks here do not use MapKit's own maths.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MapKit = require(Shared.MapKit)
local Nav = require(Shared.Nav)
local Config = require(Shared.Config)

local school = MapKit.Get("School")
local corridor = MapKit.Get("Corridor")

local function text(v: Vector3): string
	return string.format("(%.1f, %.1f, %.1f)", v.X, v.Y, v.Z)
end

-- Reports every problem at once, because map mistakes come in groups.
local function none(problems)
	if #problems > 0 then
		local shown = table.move(problems, 1, math.min(#problems, 40), 1, {})
		error(#problems .. " problems:\n  " .. table.concat(shown, "\n  "), 0)
	end
end

local reach = {}
local function radiusOf(box): number
	local r = reach[box]
	if not r then
		r = box.size.Magnitude / 2
		reach[box] = r
	end
	return r
end

local function solids(data, a: Vector3, b: Vector3, margin: number)
	local list = {}
	local mid, half = (a + b) / 2, (a - b).Magnitude / 2 + margin
	for i, box in data.boxes do
		if box.collide ~= false and box.kind ~= "decal" and (box.cf.Position - mid).Magnitude < half + radiusOf(box) then
			table.insert(list, { i = i, box = box })
		end
	end
	return list
end

-- Distance from a point to the box surface, 0 inside.
local function distanceTo(box, p: Vector3): number
	local l = box.cf:PointToObjectSpace(p)
	local h = box.size / 2
	if box.shape == "Cylinder" then
		local radial = math.max(math.sqrt(l.Y * l.Y + l.Z * l.Z) - h.Y, 0)
		return Vector3.new(math.max(math.abs(l.X) - h.X, 0), radial, 0).Magnitude
	end
	local outside = Vector3.new(math.max(math.abs(l.X) - h.X, 0), math.max(math.abs(l.Y) - h.Y, 0), math.max(math.abs(l.Z) - h.Z, 0)).Magnitude
	if box.shape == "Wedge" then
		local slope = Vector3.new(0, box.size.Z, -box.size.Y).Unit
		return math.max(outside, l:Dot(slope))
	end
	return outside
end

-- First solid a standing body of this radius and height 5 would touch, ignoring anything it can step over.
local function touching(list, feet: Vector3, radius: number)
	for _, entry in list do
		for _, height in { radius + 0.65, 2.6, 5 - radius } do
			if distanceTo(entry.box, feet + Vector3.new(0, height, 0)) < radius - 0.01 then
				return entry.i
			end
		end
	end
	return nil
end

local function describe(data, i: number): string
	local box = data.boxes[i]
	return string.format("%s #%d at %s size %s", box.kind, i, text(box.cf.Position), text(box.size))
end

local function neighbours(data)
	local list = {}
	for i = 1, #data.nodes do
		list[i] = {}
	end
	for _, pair in data.links do
		table.insert(list[pair[1]], pair[2])
		table.insert(list[pair[2]], pair[1])
	end
	return list
end

local function flood(data, start: number, blocked)
	local list = neighbours(data)
	local seen, queue = { [start] = true }, { start }
	local count = 1
	while #queue > 0 do
		local id = table.remove(queue)
		for _, other in list[id] do
			if not seen[other] and not (blocked and blocked(id, other)) then
				seen[other] = true
				count += 1
				table.insert(queue, other)
			end
		end
	end
	return seen, count
end

local function walkLinks(data)
	local problems = {}
	for _, pair in data.links do
		local a, b = data.nodes[pair[1]], data.nodes[pair[2]]
		local list = solids(data, a, b, 8)
		local steps = math.max(1, math.ceil((a - b).Magnitude / 0.5))
		local y = a.Y
		for s = 0, steps do
			local p = a:Lerp(b, s / steps)
			local ground = MapKit.FloorAt(data, Vector3.new(p.X, y, p.Z))
			if not ground or math.abs(ground - y) > 1 then
				table.insert(problems, string.format("%s to %s: floor goes from %.2f to %s at %s", text(a), text(b), y, tostring(ground), text(p)))
				break
			end
			y = ground
			local hit = touching(list, Vector3.new(p.X, y, p.Z), 1.2)
			if hit then
				table.insert(problems, string.format("%s to %s: blocked at %s by %s", text(a), text(b), text(p), describe(data, hit)))
				break
			end
		end
	end
	none(problems)
end

local function standable(data, points, label: string, radius: number, problems)
	for i, p in points do
		local ground = MapKit.FloorAt(data, p)
		if not ground or math.abs(ground - p.Y) > 0.15 then
			table.insert(problems, string.format("%s %d %s is not on the floor (%s)", label, i, text(p), tostring(ground)))
		end
		local hit = touching(solids(data, p, p, 6), p, radius)
		if hit then
			table.insert(problems, string.format("%s %d %s touches %s", label, i, text(p), describe(data, hit)))
		end
		if not MapKit.RoomAt(data, p) then
			table.insert(problems, string.format("%s %d %s is in no room", label, i, text(p)))
		end
	end
end

local KINDS = { floor = true, wall = true, ceiling = true, prop = true, ramp = true, decal = true }

local function contract(data)
	local problems = {}
	for i, box in data.boxes do
		local parts = { box.cf:GetComponents() }
		table.insert(parts, box.size.X)
		table.insert(parts, box.size.Y)
		table.insert(parts, box.size.Z)
		for _, n in parts do
			if n ~= n or math.abs(n) > 1e5 then
				table.insert(problems, "box " .. i .. " has a broken number")
				break
			end
		end
		if math.min(box.size.X, box.size.Y, box.size.Z) < 0.035 then
			table.insert(problems, "too thin: " .. describe(data, i))
		end
		if not KINDS[box.kind] or not Config.Surface[box.surface] or typeof(box.lit) ~= "Color3" then
			table.insert(problems, "bad kind, surface or colour: " .. describe(data, i))
		end
		if box.shape ~= nil and box.shape ~= "Wedge" and box.shape ~= "Cylinder" then
			table.insert(problems, "bad shape: " .. describe(data, i))
		end
		if box.shape == "Cylinder" and math.abs(box.size.Y - box.size.Z) > 1e-3 then
			table.insert(problems, "oval cylinder: " .. describe(data, i))
		end
	end
	none(problems)
end

return {
	["every box follows the contract"] = function()
		contract(school)
		contract(corridor)
		expectEq(school.id, "School")
		expect(#school.boxes >= 550 and #school.boxes <= 1000, "box count " .. #school.boxes)
		expect(#school.spawns >= 12 and #school.pickups >= 14 and #school.bottles >= 12, "not enough places to put things")
		expect(#school.circles >= 5, "not enough circle centres")
		for _, hazard in school.hazards do
			expect(hazard.id and hazard.kind and hazard.pos and hazard.trigger and hazard.noise and hazard.cooldown, "incomplete hazard " .. tostring(hazard.id))
			expect(hazard.trigger > 0 or hazard.every, "hazard never sounds: " .. hazard.id)
		end
	end,

	["people and things start on clear floor"] = function()
		local problems = {}
		local spawns = {}
		for i, cf in school.spawns do
			spawns[i] = cf.Position
			for j = 1, i - 1 do
				if (spawns[j] - spawns[i]).Magnitude < 14 then
					table.insert(problems, string.format("spawns %s and %s are too close", text(spawns[j]), text(spawns[i])))
				end
			end
		end
		standable(school, spawns, "spawn", 1.4, problems)
		standable(school, school.pickups, "pickup", 0.8, problems)
		standable(school, school.bottles, "bottle", 0.6, problems)
		standable(school, school.circles, "circle", 1.2, problems)
		standable(school, { school.den }, "den", 1.6, problems)
		for _, list in { spawns, school.pickups, school.bottles, school.circles, { school.den } } do
			for _, p in list do
				-- Everything has to be reachable from a waypoint, not just near one.
				local node = school.nodes[Nav.new(school):Nearest(p)]
				if not MapKit.Walkable(school, p, node, 0.9) then
					table.insert(problems, text(p) .. " cannot be walked to from " .. text(node))
				end
			end
		end
		none(problems)
	end,

	["cupboards can be stood in, looked into, and left"] = function()
		local problems = {}
		expect(#school.hides >= 8, "too few to be worth looking for")
		local inside, outside = {}, {}
		for index, hide in school.hides do
			inside[index], outside[index] = hide.pos, hide.front
		end
		standable(school, inside, "cupboard", 1.2, problems)
		standable(school, outside, "front of cupboard", 1.2, problems)
		for _, hide in school.hides do
			local node = school.nodes[Nav.new(school):Nearest(hide.front)]
			if not MapKit.Walkable(school, hide.front, node, 0.9) then
				table.insert(problems, text(hide.front) .. " cannot be walked to from " .. text(node))
			end
			if not MapKit.Walkable(school, hide.front, hide.pos, 1.2) then
				table.insert(problems, text(hide.pos) .. " cannot be walked into")
			end
			local away = (hide.front - hide.pos).Magnitude
			-- Outside it can reach somebody who moves, and cannot reach somebody who does not.
			if away <= Config.Listener.StillReach or away >= Config.Listener.Radius then
				table.insert(problems, text(hide.pos) .. " is looked into from the wrong distance")
			end
			for _, spawn in school.spawns do
				if (spawn.Position - hide.pos).Magnitude < 4 then
					table.insert(problems, "a spawn in the way of " .. text(hide.pos))
				end
			end
		end
		none(problems)
	end,

	["every link can be walked"] = function()
		walkLinks(school)
		walkLinks(corridor)
	end,

	["the graph is one piece and covers every room"] = function()
		local seen, count = flood(school, 1)
		local problems = {}
		for i, node in school.nodes do
			if not seen[i] then
				table.insert(problems, "unreachable node " .. text(node))
			end
		end
		expectEq(count, #school.nodes)
		for _, room in school.rooms do
			local found = false
			for _, node in school.nodes do
				found = found or MapKit.RoomAt(school, node) == room.name
			end
			if not found then
				table.insert(problems, "no waypoint in " .. room.name)
			end
		end
		none(problems)
	end,

	["loops interlock and dead ends are short"] = function()
		local list = neighbours(school)
		expect(#school.links - #school.nodes + 1 >= 3, "too few loops")
		-- Peel leaves. What is left is the part of the map with two ways out of everywhere.
		local degree, leaf = {}, {}
		for i, near in list do
			degree[i] = #near
			if #near == 1 then
				table.insert(leaf, i)
			end
		end
		for _, start in leaf do
			local previous, at, length = nil, start, 0
			while #list[at] <= 2 do
				local nextId
				for _, other in list[at] do
					if other ~= previous then
						nextId = other
					end
				end
				length += (school.nodes[at] - school.nodes[nextId]).Magnitude
				previous, at = at, nextId
			end
			expect(length <= 25, string.format("dead end of %.0f studs at %s", length, text(school.nodes[start])))
		end
		-- No single door may cut the school in two. A corner of a room with one or two waypoints is allowed.
		for _, pair in school.links do
			if degree[pair[1]] > 1 and degree[pair[2]] > 1 then
				local seen, count = flood(school, pair[1], function(a, b)
					return (a == pair[1] and b == pair[2]) or (a == pair[2] and b == pair[1])
				end)
				expect(seen[pair[2]] or math.min(count, #school.nodes - count) <= 2, "only one way through " .. text(school.nodes[pair[1]]))
			end
		end
	end,

	["the two fire doors are real chokepoints"] = function()
		for _, choke in { Vector3.new(-12, 0, -24.5), Vector3.new(-12, 0, 18.5) } do
			local list = solids(school, choke, choke, 12)
			local width = 0
			for side = -1, 1, 2 do
				for step = 1, 120 do
					if touching(list, choke + Vector3.new(0, 0, side * step * 0.1), 0.05) then
						width += step * 0.1
						break
					end
				end
			end
			expect(width >= 6 and width <= 7.5, "choke is " .. width .. " wide")
			expectEq(MapKit.SurfaceAt(school, choke), "Glass")
			-- Quiet feet have nowhere to go: glass covers the full opening.
			for z = -2.4, 2.4, 0.6 do
				expectEq(MapKit.SurfaceAt(school, choke + Vector3.new(0, 0, z)), "Glass")
			end
			local nav = Nav.new(school)
			local west, east = choke - Vector3.new(8, 0, 0), choke + Vector3.new(8, 0, 0)
			expect(nav:Distance(west, east) < 24, "the door should be the short way")
			local cut = table.clone(school)
			cut.links = {}
			for _, pair in school.links do
				if (school.nodes[pair[1]] - choke).Magnitude > 1 and (school.nodes[pair[2]] - choke).Magnitude > 1 then
					table.insert(cut.links, pair)
				end
			end
			local around = 0
			local detour = Nav.new(cut)
			local ids = detour:_search(detour:Nearest(west), detour:Nearest(east))
			for i = 2, #ids do
				around += (school.nodes[ids[i]] - school.nodes[ids[i - 1]]).Magnitude
			end
			expect(around > 60, "going round only costs " .. around)
		end
	end,

	["nobody gets out and nobody falls through"] = function()
		local problems = {}
		local walls = {}
		for _, box in school.boxes do
			if box.kind == "wall" then
				table.insert(walls, box)
			end
		end
		local function walled(p)
			for _, box in walls do
				if distanceTo(box, p) == 0 then
					return true
				end
			end
			return false
		end
		for _, y in { 1.5, 7, 14 } do
			for t = -94, 94, 4 do
				for side = -1, 1, 2 do
					for _, p in { Vector3.new(t, y, side * 74.5), Vector3.new(side * 94.5, y, t * 0.78) } do
						if not walled(p) then
							table.insert(problems, "gap in the outer wall at " .. text(p))
						end
					end
				end
			end
		end
		for x = -93, 93, 3 do
			for z = -73, 73, 3 do
				local y = MapKit.FloorAt(school, Vector3.new(x, 0.2, z))
				if not y then
					table.insert(problems, string.format("no floor at %d, %d", x, z))
				end
			end
		end
		none(problems)
	end,

	["faces never share a plane"] = function()
		-- Two visible faces in the same place flicker. Same colour and same kind of wall is harmless.
		local faces = {}
		for i, box in school.boxes do
			local r = box.cf.RightVector
			local u = box.cf.UpVector
			if box.shape == nil and math.max(math.abs(r.X), math.abs(r.Y), math.abs(r.Z)) > 0.99999 and math.max(math.abs(u.X), math.abs(u.Y), math.abs(u.Z)) > 0.99999 then
				local half = box.size / 2
				local w = box.cf:VectorToWorldSpace(half)
				local h = { math.abs(w.X), math.abs(w.Y), math.abs(w.Z) }
				local c = { box.cf.X, box.cf.Y, box.cf.Z }
				for axis = 1, 3 do
					for side = -1, 1, 2 do
						if not (axis == 2 and side == -1) then
							local k = axis * 1e6 * side + math.floor((c[axis] + side * h[axis]) * 100 + 0.5)
							local a, b = axis % 3 + 1, (axis + 1) % 3 + 1
							faces[k] = faces[k] or {}
							table.insert(faces[k], { i = i, lit = box.lit, a0 = c[a] - h[a], a1 = c[a] + h[a], b0 = c[b] - h[b], b1 = c[b] + h[b] })
						end
					end
				end
			end
		end
		local problems = {}
		for _, list in faces do
			for m = 1, #list do
				for n = m + 1, #list do
					local p, q = list[m], list[n]
					local wide = math.min(p.a1, q.a1) - math.max(p.a0, q.a0)
					local tall = math.min(p.b1, q.b1) - math.max(p.b0, q.b0)
					if wide > 0.05 and tall > 0.05 and p.lit ~= q.lit then
						table.insert(problems, describe(school, p.i) .. " and " .. describe(school, q.i))
					end
				end
			end
		end
		none(problems)
	end,

	["surfaces sound the way they look"] = function()
		local function surface(x, z, y)
			return MapKit.SurfaceAt(school, Vector3.new(x, y or 0, z))
		end
		expectEq(surface(-83, -54), "Carpet")
		expectEq(surface(-46, -3), "Water")
		expectEq(surface(-20, 50), "Wood")
		expectEq(surface(-50, -27), "Tile")
		expectEq(surface(-80, -3, 4), "Metal")
		expectEq(surface(-9, -1.6), "Metal")
		expectEq(surface(-45, -10, 16), "Carpet")
		expectEq(surface(-33, -27, 16), "Glass")
		expectNear(MapKit.FloorAt(school, Vector3.new(-80, 4, -3)), 4, 0.01)
		expectNear(MapKit.FloorAt(school, Vector3.new(-80, 1, -10)), 0, 0.01)
		expectNear(MapKit.FloorAt(school, Vector3.new(7.5, 16, -60)), (68 - 60) / 24.5 * 16, 0.01) -- down the hole, onto the slide
		expectEq(MapKit.RoomAt(school, Vector3.new(-20, 3, 50)), "Gymnasium")
		expectEq(MapKit.RoomAt(school, Vector3.new(-26, 19, -50)), "Geography")
		expectEq(MapKit.RoomAt(school, Vector3.new(-26, 3, -50)), "Form Room")
	end,

	["outlines are clean and few"] = function()
		local started = os.clock()
		local segments = MapKit.Segments(school, Config.Echo.SegmentLength)
		local took = os.clock() - started
		print(string.format("school: %d boxes, %d segments in %.2f s, %d nodes, %d links", #school.boxes, #segments, took, #school.nodes, #school.links))
		expect(#segments > 2500 and #segments < 7200, "segment count " .. #segments)
		expect(MapKit.Segments(school, Config.Echo.SegmentLength) == segments, "not cached")
		local seen, hazards = {}, 0
		for _, s in segments do
			local length = (s.a - s.b).Magnitude
			expect(length > 0.05 and length <= Config.Echo.SegmentLength + 0.01, "segment length " .. length)
			expect(s.a.Y > -0.1 and s.b.Y > -0.1, "line under the floor at " .. text(s.a))
			expect(school.boxes[s.box] ~= nil, "segment without a box")
			expectNear((s.mid - (s.a + s.b) / 2).Magnitude, 0, 0.001)
			hazards += if s.hazard then 1 else 0
			local k = string.format("%.2f %.2f %.2f %.2f %.2f %.2f", s.a.X, s.a.Y, s.a.Z, s.b.X, s.b.Y, s.b.Z)
			expect(not seen[k], "drawn twice: " .. k .. " by box " .. s.box .. " and " .. tostring(seen[k]))
			seen[k] = s.box
		end
		expect(hazards > 80, "hazards have to stand out")
		-- Floor seams between rooms run under doorways and must not show.
		for _, s in segments do
			if s.a.Y == 0 and s.b.Y == 0 and math.abs(s.mid.Z + 34) < 0.2 and math.abs(s.mid.X + 34) < 3 then
				error("floor seam in the form room door")
			end
		end
	end,

	["paths can be walked end to end"] = function()
		local nav = Nav.new(school)
		local rng = Random.new(7)
		for _ = 1, 40 do
			local a, b = nav:RandomPoint(rng), nav:RandomPoint(rng)
			local points = nav:Path(a, b)
			expect(#points >= 1, "empty path")
			expect((points[#points] - b).Magnitude < 3, "path from " .. text(a) .. " misses " .. text(b))
			local at = a
			for _, p in points do
				expect(MapKit.Walkable(school, at, p, 1), "leg " .. text(at) .. " to " .. text(p) .. " is blocked")
				at = p
			end
			expect(nav:Distance(a, b) >= (a - b).Magnitude - 0.1, "shorter than a straight line")
		end
		expect(school.nodes[nav:Nearest(Vector3.new(-26, 19, -50))].Y > 15, "wrong storey")
		expect(school.nodes[nav:Nearest(Vector3.new(-26, 3, -50))].Y < 1, "wrong storey")
	end,

	["build makes one black part per box"] = function()
		local folder = MapKit.Build(corridor, workspace)
		expectEq(#folder:GetChildren(), #corridor.boxes)
		expectEq(folder:GetAttribute("MapId"), "Corridor")
		local part = folder:FindFirstChild("1")
		expectEq(part:GetAttribute("Surface"), corridor.boxes[1].surface)
		expect(part.Anchored and part.CanCollide and part.CanQuery and not part.CanTouch, "wrong part flags")
		expectEq(part.Color, Color3.new(0, 0, 0))
		folder:Destroy()
	end,

	["the tutorial corridor teaches in order"] = function()
		local marks = corridor.marks
		expect(marks.start.X < marks.stop.X and marks.stop.X < marks.throw.X and marks.throw.X < marks.exit.X, "marks out of order")
		local problems = {}
		standable(corridor, { marks.start, marks.stop, marks.throw, marks.exit }, "mark", 1.2, problems)
		none(problems)
		local origin = Config.TutorialOrigin
		for z = -5.4, 5.4, 0.9 do
			expectEq(MapKit.SurfaceAt(corridor, origin + Vector3.new(-11, 0, z)), "Glass")
		end
		expectEq(MapKit.SurfaceAt(corridor, marks.start), "Wood")
		expect(#MapKit.Segments(corridor, 7) < 900, "too many lines")
	end,
}
