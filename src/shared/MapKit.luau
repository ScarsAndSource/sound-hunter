--!nonstrict
-- Turns map data into Parts, floor queries and the outline edges that sound lights up. All queries are plain maths, so
-- the server and tests can use them without raycasts.
local MapKit = {}

local CELL = 8
local THIN = 0.35 -- a box thinner than this is drawn as a sheet or a single line, not as a slab
local EPS = 0.03

local abs, floor, ceil, max, min, sqrt = math.abs, math.floor, math.ceil, math.max, math.min, math.sqrt

local loaded = {}
local indexes = setmetatable({}, { __mode = "k" })

function MapKit.Get(id: string)
	local data = loaded[id]
	if not data then
		data = require(script.Parent:WaitForChild("Maps"):WaitForChild(id))
		loaded[id] = data
	end
	return data
end

-- Spatial index ---------------------------------------------------------------------------------------------------

local function key(cx: number, cz: number): number
	return (cx + 4096) * 8192 + (cz + 4096)
end

local function insert(grid, e, id)
	for cx = floor(e.x0 / CELL), floor(e.x1 / CELL) do
		for cz = floor(e.z0 / CELL), floor(e.z1 / CELL) do
			local k = key(cx, cz)
			local cell = grid[k]
			if cell then
				cell[#cell + 1] = id
			else
				grid[k] = { id }
			end
		end
	end
end

local function indexOf(data)
	local index = indexes[data]
	if index then
		return index
	end
	index = { entries = {}, grid = {}, floors = {}, stamp = {}, tick = 0, segments = {} }
	for i, box in data.boxes do
		local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = box.cf:GetComponents()
		local hx, hy, hz = box.size.X / 2, box.size.Y / 2, box.size.Z / 2
		local ax = abs(r00) * hx + abs(r01) * hy + abs(r02) * hz
		local ay = abs(r10) * hx + abs(r11) * hy + abs(r12) * hz
		local az = abs(r20) * hx + abs(r21) * hy + abs(r22) * hz
		local walkable = box.kind == "floor" or box.kind == "ramp"
		local thinnest = min(hx, hy, hz) * 2
		local e = {
			x = x, y = y, z = z,
			r00 = r00, r01 = r01, r02 = r02, r10 = r10, r11 = r11, r12 = r12, r20 = r20, r21 = r21, r22 = r22,
			hx = hx, hy = hy, hz = hz,
			x0 = x - ax, x1 = x + ax, y0 = y - ay, y1 = y + ay, z0 = z - az, z1 = z + az,
			wedge = box.shape == "Wedge",
			cylinder = box.shape == "Cylinder",
			walkable = walkable,
			solid = box.collide ~= false and box.kind ~= "decal",
			surface = box.surface,
			kind = box.kind,
			-- Thin floor plates and cylinders never hide the edges of anything else.
			occludes = box.collide ~= false and box.kind ~= "decal" and box.shape ~= "Cylinder" and thinnest >= THIN,
			sheet = box.collide ~= false and box.kind ~= "decal" and box.kind ~= "floor" and box.shape ~= "Cylinder",
		}
		index.entries[i] = e
		index.stamp[i] = 0
		insert(index.grid, e, i)
		if walkable then
			insert(index.floors, e, i)
		end
	end
	indexes[data] = index
	return index
end

local function inside(e, px: number, py: number, pz: number): boolean
	if px < e.x0 or px > e.x1 or py < e.y0 or py > e.y1 or pz < e.z0 or pz > e.z1 then
		return false
	end
	local dx, dy, dz = px - e.x, py - e.y, pz - e.z
	local lx = e.r00 * dx + e.r10 * dy + e.r20 * dz
	local ly = e.r01 * dx + e.r11 * dy + e.r21 * dz
	local lz = e.r02 * dx + e.r12 * dy + e.r22 * dz
	-- A point exactly on a face is outside, whatever the rounding says.
	if abs(lx) > e.hx - 1e-3 or abs(ly) > e.hy - 1e-3 or abs(lz) > e.hz - 1e-3 then
		return false
	end
	if e.wedge then
		return ly * e.hz <= lz * e.hy
	elseif e.cylinder then
		return ly * ly + lz * lz <= e.hy * e.hy
	end
	return true
end

-- Height of the upper surface of one box above (px, pz), or nil when the vertical line misses it.
local function topAt(e, px: number, pz: number): number?
	if px < e.x0 or px > e.x1 or pz < e.z0 or pz > e.z1 then
		return nil
	end
	local dx, dz = px - e.x, pz - e.z
	local ox, oy, oz = e.r00 * dx + e.r20 * dz, e.r01 * dx + e.r21 * dz, e.r02 * dx + e.r22 * dz
	local vx, vy, vz = e.r10, e.r11, e.r12
	local t0, t1 = -1e6, 1e6
	local function clip(o, v, low, high)
		if abs(v) < 1e-6 then
			if o < low - 1e-6 or o > high + 1e-6 then
				t1 = -2e6
			end
			return
		end
		local a, b = (low - o) / v, (high - o) / v
		if a > b then
			a, b = b, a
		end
		t0, t1 = max(t0, a), min(t1, b)
	end
	clip(ox, vx, -e.hx, e.hx)
	if e.cylinder then
		local a = vy * vy + vz * vz
		local c = oy * oy + oz * oz - e.hy * e.hy
		if a < 1e-9 then
			if c > 0 then
				return nil
			end
		else
			local b = oy * vy + oz * vz
			local d = b * b - a * c
			if d < 0 then
				return nil
			end
			d = sqrt(d)
			t0, t1 = max(t0, (-b - d) / a), min(t1, (-b + d) / a)
		end
	else
		clip(oy, vy, -e.hy, e.hy)
		clip(oz, vz, -e.hz, e.hz)
		if e.wedge then
			clip(oy * e.hz - oz * e.hy, vy * e.hz - vz * e.hy, -1e6, 0)
		end
	end
	if t0 > t1 then
		return nil
	end
	return e.y + t1
end

local function groundAt(data, pos: Vector3): (number?, any)
	local index = indexOf(data)
	local px, pz = pos.X, pos.Z
	local cell = index.floors[key(floor(px / CELL), floor(pz / CELL))]
	if not cell then
		return nil, nil
	end
	local limit = pos.Y + 1
	local best, entry
	for _, i in cell do
		local e = index.entries[i]
		if e.y0 <= limit then
			local y = topAt(e, px, pz)
			if y and y <= limit and (not best or y > best) then
				best, entry = y, e
			end
		end
	end
	return best, entry
end

function MapKit.FloorAt(data, pos: Vector3): number?
	local y = groundAt(data, pos)
	return y
end

function MapKit.SurfaceAt(data, pos: Vector3): string
	local _, entry = groundAt(data, pos)
	return if entry then entry.surface else "Concrete"
end

function MapKit.RoomAt(data, pos: Vector3): string?
	for _, room in data.rooms do
		local a, b = room.min, room.max
		if pos.X >= a.X and pos.X <= b.X and pos.Z >= a.Z and pos.Z <= b.Z and pos.Y >= a.Y - 1 and pos.Y <= b.Y then
			return room.name
		end
	end
	return nil
end

-- Is a sphere touching any solid box? Used as three stacked spheres for a body.
local function sphereHits(index, x: number, y: number, z: number, r: number): boolean
	local cx0, cx1 = floor((x - r) / CELL), floor((x + r) / CELL)
	local cz0, cz1 = floor((z - r) / CELL), floor((z + r) / CELL)
	for cx = cx0, cx1 do
		for cz = cz0, cz1 do
			local cell = index.grid[key(cx, cz)]
			if cell then
				for _, i in cell do
					local e = index.entries[i]
					if
						e.solid
						and x + r > e.x0 and x - r < e.x1
						and y + r > e.y0 and y - r < e.y1
						and z + r > e.z0 and z - r < e.z1
					then
						local dx, dy, dz = x - e.x, y - e.y, z - e.z
						local lx = abs(e.r00 * dx + e.r10 * dy + e.r20 * dz) - e.hx
						local ly = e.r01 * dx + e.r11 * dy + e.r21 * dz
						local lz = e.r02 * dx + e.r12 * dy + e.r22 * dz
						lx = max(lx, 0)
						local d
						if e.cylinder then
							local radial = max(sqrt(ly * ly + lz * lz) - e.hy, 0)
							d = lx * lx + radial * radial
						else
							local slant = if e.wedge then (ly * e.hz - lz * e.hy) / sqrt(e.hy * e.hy + e.hz * e.hz) else 0
							ly, lz = max(abs(ly) - e.hy, 0), max(abs(lz) - e.hz, 0)
							d = max(lx * lx + ly * ly + lz * lz, if slant > 0 then slant * slant else 0)
						end
						if d < r * r - 1e-6 then
							return true
						end
					end
				end
			end
		end
	end
	return false
end

-- Can a body stand here? `pos` is at floor level.
function MapKit.Fits(data, pos: Vector3, radius: number?): boolean
	local r = radius or 1.2
	local index = indexOf(data)
	for _, h in { 0.6 + r, 3, 5 - r } do
		if sphereHits(index, pos.X, pos.Y + h, pos.Z, r) then
			return false
		end
	end
	return true
end

-- Can a body walk from a to b (floor level) in a straight line without climbing more than a step?
function MapKit.Walkable(data, a: Vector3, b: Vector3, radius: number?): boolean
	local dx, dz = b.X - a.X, b.Z - a.Z
	local steps = max(1, ceil(sqrt(dx * dx + dz * dz) / 0.8))
	local y = a.Y
	for i = 0, steps do
		local t = i / steps
		local p = Vector3.new(a.X + dx * t, y, a.Z + dz * t)
		local ground = MapKit.FloorAt(data, p)
		if not ground or abs(ground - y) > 1.05 then
			return false
		end
		y = ground
		if not MapKit.Fits(data, Vector3.new(p.X, y, p.Z), radius) then
			return false
		end
	end
	return abs(y - b.Y) < 1.5
end

-- Parts -----------------------------------------------------------------------------------------------------------

local MATERIAL = {
	Glass = Enum.Material.Glass,
	Water = Enum.Material.Glass,
	Metal = Enum.Material.Metal,
}

function MapKit.Build(data, parent)
	local folder = Instance.new("Folder")
	folder.Name = "Map"
	folder:SetAttribute("MapId", data.id)
	local black = Color3.new(0, 0, 0)
	for i, box in data.boxes do
		local part
		if box.shape == "Wedge" then
			part = Instance.new("WedgePart")
		else
			part = Instance.new("Part")
			if box.shape == "Cylinder" then
				part.Shape = Enum.PartType.Cylinder
			end
		end
		local solid = box.collide ~= false
		part.Name = tostring(i)
		part.Size = box.size
		part.CFrame = box.cf
		part.Anchored = true
		part.CanCollide = solid
		part.CanQuery = solid
		part.CanTouch = false
		-- Small clutter would cost a shadow map draw per ping and nobody can see its shadow.
		part.CastShadow = solid and box.size.Magnitude > 4
		part.Color = black
		-- Metal reflects the ping light, so only floors use it. Everything else has to stay perfectly black.
		part.Material = if box.kind == "floor" or box.kind == "ramp"
			then MATERIAL[box.surface] or Enum.Material.SmoothPlastic
			else Enum.Material.SmoothPlastic
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part:SetAttribute("Surface", box.surface)
		part.Parent = folder
	end
	folder.Parent = parent
	return folder
end

-- Outlines --------------------------------------------------------------------------------------------------------

-- An edge is worth drawing where the solid changes direction. Around any point of an edge there are four quadrants:
-- own box, two sides, and the one opposite. Two filled neighbours are a flat face, four are the inside of a wall,
-- one is a corner and three are a crease.
local function buildSegments(data, maxLength: number)
	local index = indexOf(data)
	local entries, grid, stamp = index.entries, index.grid, index.stamp
	local rooms = {}
	for i, room in data.rooms do
		rooms[i] = {
			room.min.X - 0.95, room.max.X + 0.95, room.min.Y - 0.05, room.max.Y + 0.05, room.min.Z - 0.95, room.max.Z + 0.95,
		}
	end
	local lastRoom = rooms[1]
	local function indoors(x, y, z)
		local r = lastRoom
		if x > r[1] and x < r[2] and y > r[3] and y < r[4] and z > r[5] and z < r[6] then
			return true
		end
		for _, room in rooms do
			if x > room[1] and x < room[2] and y > room[3] and y < room[4] and z > room[5] and z < room[6] then
				lastRoom = room
				return true
			end
		end
		return false
	end

	local out = {}
	local lines = {} -- axis-aligned edges, grouped by the infinite line they lie on
	local order = {}

	local function push(ax, ay, az, bx, by, bz, hazard, box)
		local dx, dy, dz = bx - ax, by - ay, bz - az
		local length = sqrt(dx * dx + dy * dy + dz * dz)
		if length < 0.2 then
			return
		end
		local n = ceil(length / maxLength - 1e-4)
		for i = 0, n - 1 do
			local s, t = i / n, (i + 1) / n
			local a = Vector3.new(ax + dx * s, ay + dy * s, az + dz * s)
			local b = Vector3.new(ax + dx * t, ay + dy * t, az + dz * t)
			out[#out + 1] = { a = a, b = b, mid = (a + b) / 2, hazard = hazard, box = box }
		end
	end

	local function emit(ax, ay, az, bx, by, bz, hazard, box)
		local dx, dy, dz = abs(bx - ax), abs(by - ay), abs(bz - az)
		local axis, c1, c2, s, t
		if dy < 1e-3 and dz < 1e-3 then
			axis, c1, c2, s, t = 0, ay, az, ax, bx
		elseif dx < 1e-3 and dz < 1e-3 then
			axis, c1, c2, s, t = 1, ax, az, ay, by
		elseif dx < 1e-3 and dy < 1e-3 then
			axis, c1, c2, s, t = 2, ax, ay, az, bz
		else
			push(ax, ay, az, bx, by, bz, hazard, box)
			return
		end
		if s > t then
			s, t = t, s
		end
		local k = ((floor(c1 * 16 + 0.5) + 131072) * 262144 + floor(c2 * 16 + 0.5) + 131072) * 8 + axis * 2 + (if hazard then 1 else 0)
		local line = lines[k]
		if not line then
			line = { axis = axis, c1 = c1, c2 = c2, hazard = hazard, spans = {} }
			lines[k] = line
			order[#order + 1] = line
		end
		line.spans[#line.spans + 1] = { s, t, box }
	end

	local near = {}
	local function gather(ax, ay, az, bx, by, bz, own)
		index.tick += 1
		local tick = index.tick
		table.clear(near)
		local x0, x1 = min(ax, bx) - 0.12, max(ax, bx) + 0.12
		local y0, y1 = min(ay, by) - 0.12, max(ay, by) + 0.12
		local z0, z1 = min(az, bz) - 0.12, max(az, bz) + 0.12
		for cx = floor(x0 / CELL), floor(x1 / CELL) do
			for cz = floor(z0 / CELL), floor(z1 / CELL) do
				local cell = grid[key(cx, cz)]
				if cell then
					for _, i in cell do
						if stamp[i] ~= tick then
							stamp[i] = tick
							local e = entries[i]
							if
								i ~= own
								and (e.occludes or e.sheet)
								and x0 <= e.x1 and x1 >= e.x0
								and y0 <= e.y1 and y1 >= e.y0
								and z0 <= e.z1 and z1 >= e.z0
							then
								near[#near + 1] = e
							end
						end
					end
				end
			end
		end
	end

	local function hidden(x, y, z, sheets)
		for _, e in near do
			if (e.occludes or sheets) and inside(e, x, y, z) then
				return true
			end
		end
		return false
	end

	local cuts = {}
	-- Splits the edge wherever it enters or leaves a neighbour, then keeps the pieces that pass `test`.
	local function carve(ax, ay, az, bx, by, bz, hazard, box, test)
		gather(ax, ay, az, bx, by, bz, box)
		local dx, dy, dz = bx - ax, by - ay, bz - az
		table.clear(cuts)
		cuts[1], cuts[2] = 0, 1
		for _, e in near do
			local ox, oy, oz = ax - e.x, ay - e.y, az - e.z
			local t0, t1 = 0, 1
			local lx, vx = e.r00 * ox + e.r10 * oy + e.r20 * oz, e.r00 * dx + e.r10 * dy + e.r20 * dz
			local ly, vy = e.r01 * ox + e.r11 * oy + e.r21 * oz, e.r01 * dx + e.r11 * dy + e.r21 * dz
			local lz, vz = e.r02 * ox + e.r12 * oy + e.r22 * oz, e.r02 * dx + e.r12 * dy + e.r22 * dz
			for axis = 1, 3 do
				local o, v, h
				if axis == 1 then
					o, v, h = lx, vx, e.hx
				elseif axis == 2 then
					o, v, h = ly, vy, e.hy
				else
					o, v, h = lz, vz, e.hz
				end
				if abs(v) < 1e-5 then
					if abs(o) > h + 0.1 then
						t1 = -1
					end
				else
					local p, q = (-h - o) / v, (h - o) / v
					if p > q then
						p, q = q, p
					end
					t0, t1 = max(t0, p), min(t1, q)
				end
			end
			if t1 >= t0 then
				cuts[#cuts + 1] = t0
				cuts[#cuts + 1] = t1
				if e.wedge then
					local v = vy * e.hz - vz * e.hy
					if abs(v) > 1e-5 then
						local t = -(ly * e.hz - lz * e.hy) / v
						if t > 0 and t < 1 then
							cuts[#cuts + 1] = t
						end
					end
				end
			end
		end
		table.sort(cuts)
		local start = nil
		local previous = 0
		for i = 2, #cuts do
			local t = cuts[i]
			if t - previous > 1e-4 then
				local m = (previous + t) / 2
				if test(ax + dx * m, ay + dy * m, az + dz * m) then
					start = start or previous
				elseif start then
					emit(ax + dx * start, ay + dy * start, az + dz * start, ax + dx * previous, ay + dy * previous, az + dz * previous, hazard, box)
					start = nil
				end
				previous = t
			end
		end
		if start then
			emit(ax + dx * start, ay + dy * start, az + dz * start, bx, by, bz, hazard, box)
		end
	end

	for i, box in data.boxes do
		if box.outline == false then
			continue
		end
		local e = entries[i]
		local hazard = box.outline == "hazard"
		local structural = box.kind ~= "prop" and box.kind ~= "decal"
		local hx, hy, hz = e.hx, e.hy, e.hz

		local function world(lx, ly, lz)
			return e.x + e.r00 * lx + e.r01 * ly + e.r02 * lz,
				e.y + e.r10 * lx + e.r11 * ly + e.r12 * lz,
				e.z + e.r20 * lx + e.r21 * ly + e.r22 * lz
		end
		local function turn(lx, ly, lz)
			return e.r00 * lx + e.r01 * ly + e.r02 * lz, e.r10 * lx + e.r11 * ly + e.r12 * lz, e.r20 * lx + e.r21 * ly + e.r22 * lz
		end

		-- Edge of a solid: (l1, l2) end points, (n, m) outward normals of the two faces that meet there.
		local function corner(x1, y1, z1, x2, y2, z2, nx, ny, nz, mx, my, mz)
			local ax, ay, az = world(x1, y1, z1)
			local bx, by, bz = world(x2, y2, z2)
			nx, ny, nz = turn(nx, ny, nz)
			mx, my, mz = turn(mx, my, mz)
			local sx, sy, sz = (nx + mx) * EPS, (ny + my) * EPS, (nz + mz) * EPS
			local dx, dy, dz = (nx - mx) * EPS, (ny - my) * EPS, (nz - mz) * EPS
			local grounded = ny < -0.7 or my < -0.7
			carve(ax, ay, az, bx, by, bz, hazard, i, function(x, y, z)
				local a = hidden(x + sx, y + sy, z + sz)
				local c = hidden(x + dx, y + dy, z + dz)
				local d = hidden(x - dx, y - dy, z - dz)
				if a and c and d then
					return false
				elseif not a and (c ~= d) then
					return false
				elseif not structural and not grounded and (a or c or d) then
					return false
				end
				return (not a and indoors(x + sx, y + sy, z + sz))
					or (not c and indoors(x + dx, y + dy, z + dz))
					or (not d and indoors(x - dx, y - dy, z - dz))
			end)
		end
		-- Edge of a sheet: dropped where it butts against something.
		local function rim(x1, y1, z1, x2, y2, z2, nx, ny, nz)
			local ax, ay, az = world(x1, y1, z1)
			local bx, by, bz = world(x2, y2, z2)
			nx, ny, nz = turn(nx, ny, nz)
			carve(ax, ay, az, bx, by, bz, hazard, i, function(x, y, z)
				return not hidden(x + nx * 0.08, y + ny * 0.08, z + nz * 0.08, true) and not hidden(x, y, z) and indoors(x, y, z)
			end)
		end
		local function wire(x1, y1, z1, x2, y2, z2)
			local ax, ay, az = world(x1, y1, z1)
			local bx, by, bz = world(x2, y2, z2)
			carve(ax, ay, az, bx, by, bz, hazard, i, function(x, y, z)
				return not hidden(x, y, z) and indoors(x, y, z)
			end)
		end

		if e.cylinder then
			local r = hy
			if r * 2 < THIN then
				wire(-hx, 0, 0, hx, 0, 0)
			else
				local n = if r < 0.5 then 6 elseif r < 1.3 then 8 else 10
				local flat = hx * 2 < THIN
				for side = -1, 1, 2 do
					if flat and side == 1 then
						break
					end
					local lx = if flat then 0 else hx * side
					for step = 0, n - 1 do
						local p, q = step / n * math.pi * 2, (step + 1) / n * math.pi * 2
						wire(lx, math.cos(p) * r, math.sin(p) * r, lx, math.cos(q) * r, math.sin(q) * r)
					end
				end
				if not flat then
					local count = if r < 0.5 then 2 else 4
					for step = 0, count - 1 do
						local p = (step + 0.5) / count * math.pi * 2
						local ly, lz = math.cos(p) * r, math.sin(p) * r
						wire(-hx, ly, lz, hx, ly, lz)
					end
				end
			end
		elseif e.wedge then
			local s = sqrt(hy * hy + hz * hz)
			local sy, sz = hz / s, -hy / s
			corner(-hx, -hy, -hz, hx, -hy, -hz, 0, -1, 0, 0, sy, sz)
			corner(-hx, -hy, hz, hx, -hy, hz, 0, -1, 0, 0, 0, 1)
			corner(-hx, hy, hz, hx, hy, hz, 0, sy, sz, 0, 0, 1)
			for side = -1, 1, 2 do
				local x = hx * side
				corner(x, -hy, -hz, x, -hy, hz, 0, -1, 0, side, 0, 0)
				corner(x, -hy, hz, x, hy, hz, 0, 0, 1, side, 0, 0)
				corner(x, -hy, -hz, x, hy, hz, 0, sy, sz, side, 0, 0)
			end
		else
			local tx, ty, tz = hx * 2 < THIN, hy * 2 < THIN, hz * 2 < THIN
			local count = (if tx then 1 else 0) + (if ty then 1 else 0) + (if tz then 1 else 0)
			if count == 0 then
				for u = -1, 1, 2 do
					for v = -1, 1, 2 do
						corner(-hx, hy * u, hz * v, hx, hy * u, hz * v, 0, u, 0, 0, 0, v)
						corner(hx * u, -hy, hz * v, hx * u, hy, hz * v, u, 0, 0, 0, 0, v)
						corner(hx * u, hy * v, -hz, hx * u, hy * v, hz, u, 0, 0, 0, v, 0)
					end
				end
			elseif count == 1 then
				for u = -1, 1, 2 do
					if tx then
						rim(0, hy * u, -hz, 0, hy * u, hz, 0, u, 0)
						rim(0, -hy, hz * u, 0, hy, hz * u, 0, 0, u)
					elseif ty then
						rim(hx * u, 0, -hz, hx * u, 0, hz, u, 0, 0)
						rim(-hx, 0, hz * u, hx, 0, hz * u, 0, 0, u)
					else
						rim(hx * u, -hy, 0, hx * u, hy, 0, u, 0, 0)
						rim(-hx, hy * u, 0, hx, hy * u, 0, 0, u, 0)
					end
				end
			elseif count == 2 then
				if not tx then
					wire(-hx, 0, 0, hx, 0, 0)
				elseif not ty then
					wire(0, -hy, 0, 0, hy, 0)
				else
					wire(0, 0, -hz, 0, 0, hz)
				end
			end
		end
	end

	-- Neighbouring boxes often share a line. Join overlapping spans so each stretch is drawn once.
	for _, line in order do
		local spans = line.spans
		table.sort(spans, function(p, q)
			return p[1] < q[1]
		end)
		local s, t, box = spans[1][1], spans[1][2], spans[1][3]
		local function flush()
			if line.axis == 0 then
				push(s, line.c1, line.c2, t, line.c1, line.c2, line.hazard, box)
			elseif line.axis == 1 then
				push(line.c1, s, line.c2, line.c1, t, line.c2, line.hazard, box)
			else
				push(line.c1, line.c2, s, line.c1, line.c2, t, line.hazard, box)
			end
		end
		for n = 2, #spans do
			local span = spans[n]
			if span[1] <= t + 0.05 then
				t = max(t, span[2])
			else
				flush()
				s, t, box = span[1], span[2], span[3]
			end
		end
		flush()
	end
	return out
end

function MapKit.Segments(data, maxLength: number?)
	local length = maxLength or 7
	local index = indexOf(data)
	local cached = index.segments[length]
	if not cached then
		cached = buildSegments(data, length)
		index.segments[length] = cached
	end
	return cached
end

-- Builder: the vocabulary both maps are written in ------------------------------------------------------------------

local rgb = Color3.fromRGB
-- A 1970s school after forty summers of sun through dirty windows.
MapKit.Paint = {
	Cream = rgb(224, 212, 184),
	Bottle = rgb(72, 98, 84),
	Teal = rgb(92, 134, 130),
	Ochre = rgb(194, 152, 86),
	Terracotta = rgb(172, 98, 74),
	Coral = rgb(200, 116, 100),
	Wood = rgb(162, 120, 82),
	Oak = rgb(188, 150, 106),
	Dark = rgb(98, 72, 56),
	Lino = rgb(186, 172, 144),
	Parquet = rgb(178, 138, 94),
	Concrete = rgb(154, 149, 138),
	Steel = rgb(138, 144, 140),
	Iron = rgb(84, 88, 86),
	Paper = rgb(236, 228, 206),
	Sun = rgb(252, 238, 196),
	Board = rgb(52, 74, 66),
	Moss = rgb(96, 116, 88),
	Glass = rgb(182, 204, 196),
	Water = rgb(118, 152, 150),
	Plaster = rgb(212, 204, 186),
}

function MapKit.Builder()
	local P = MapKit.Paint
	local B = { boxes = {}, nodes = {}, links = {}, rooms = {}, hazards = {}, lamps = {}, strokes = {}, hides = {} }
	local names = {}
	local rad = math.rad

	function B.add(kind, surface, lit, cf, size, extra)
		local box = { cf = cf, size = size, kind = kind, surface = surface, lit = lit }
		if extra then
			for k, v in extra do
				box[k] = v
			end
		end
		table.insert(B.boxes, box)
		return box
	end

	-- A line with nothing behind it: a slot, a seam, a scratch.
	function B.stroke(frame, ax, ay, az, bx, by, bz)
		local a, b = frame * Vector3.new(ax, ay, az), frame * Vector3.new(bx, by, bz)
		table.insert(B.strokes, { a = a, b = b, mid = (a + b) / 2, hazard = false, box = 0 })
	end

	-- Axis-aligned box from its extents.
	function B.block(kind, surface, lit, x0, x1, y0, y1, z0, z1, extra)
		return B.add(kind, surface, lit, CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), Vector3.new(x1 - x0, y1 - y0, z1 - z0), extra)
	end

	function B.frame(x, y, z, degrees)
		return CFrame.new(x, y or 0, z) * CFrame.Angles(0, rad(degrees or 0), 0)
	end

	-- Prop box in a local frame, centred at (x, y, z).
	function B.piece(frame, surface, lit, x, y, z, sx, sy, sz, extra)
		return B.add("prop", surface, lit, frame * CFrame.new(x, y, z), Vector3.new(sx, sy, sz), extra)
	end

	function B.rod(frame, lit, ax, ay, az, bx, by, bz, thickness, extra)
		local a, b = frame * Vector3.new(ax, ay, az), frame * Vector3.new(bx, by, bz)
		local d = b - a
		local cf
		if abs(d.X) + abs(d.Z) < 1e-3 then
			cf = CFrame.new((a + b) / 2) * CFrame.Angles(math.pi / 2, 0, 0)
		else
			cf = CFrame.lookAt((a + b) / 2, b)
		end
		return B.add("prop", "Metal", lit, cf, Vector3.new(thickness, thickness, d.Magnitude), extra)
	end

	-- axis "y" stands up, "x" and "z" lie along the frame.
	function B.tube(frame, surface, lit, x, y, z, radius, length, axis, extra)
		local cf = frame * CFrame.new(x, y, z)
		if axis == "z" then
			cf *= CFrame.Angles(0, math.pi / 2, 0)
		elseif axis ~= "x" then
			cf *= CFrame.Angles(0, 0, math.pi / 2)
		end
		local box = B.add("prop", surface, lit, cf, Vector3.new(length, radius * 2, radius * 2), extra)
		box.shape = "Cylinder"
		return box
	end

	-- Frame on a wall: local x runs along it, z points into the room. `facing` is the way the wall looks.
	local TURN = { ["+z"] = 0, ["-z"] = 180, ["+x"] = 90, ["-x"] = -90 }
	function B.mount(facing, face, along, y)
		if facing == "+z" or facing == "-z" then
			return B.frame(along, y, face, TURN[facing])
		end
		return B.frame(face, y, along, TURN[facing])
	end

	-- A wall along x (axis "x", at z = at) or along z, from a to b, painted with a dado. gaps = { { centre, width, height, sill? } }.
	function B.wall(axis, at, a, b, y, gaps, options)
		options = options or {}
		local top = y + (options.height or 15)
		local dado = if options.dado == 0 then top else y + (options.dado or 4.5)
		local lower, upper = options.lower or P.Bottle, options.upper or P.Cream
		local half = (options.thickness or 1) / 2
		local function slab(s, t, y0, y1, lit)
			if t - s < 0.01 or y1 - y0 < 0.01 then
				return
			end
			if axis == "x" then
				B.block("wall", "Concrete", lit, s, t, y0, y1, at - half, at + half)
			else
				B.block("wall", "Concrete", lit, at - half, at + half, y0, y1, s, t)
			end
		end
		local cursor = a
		table.sort(gaps, function(p, q)
			return p[1] < q[1]
		end)
		for _, gap in gaps do
			local s, t = gap[1] - gap[2] / 2, gap[1] + gap[2] / 2
			slab(cursor, s, y, dado, lower)
			slab(cursor, s, dado, top, upper)
			if gap[4] then
				slab(s, t, y, y + gap[4], lower)
			end
			slab(s, t, y + (gap[3] or 9.5), top, upper)
			cursor = t
		end
		slab(cursor, b, y, dado, lower)
		slab(cursor, b, dado, top, upper)
	end

	function B.window(facing, face, along, y, width, height)
		local f = B.mount(facing, face, along, y + height / 2)
		local flat = { kind = "decal", collide = false }
		B.piece(f, "Glass", P.Sun, 0, 0, 0.06, width, height, 0.12, flat)
		B.piece(f, "Wood", P.Paper, 0, 0, 0.14, 0.25, height - 0.3, 0.24, flat)
	end

	function B.picture(facing, face, along, y, width, height, lit)
		local f = B.mount(facing, face, along, y)
		local flat = { kind = "decal", collide = false }
		B.piece(f, "Wood", lit, 0, 0, 0.06, width, height, 0.12, flat)
	end

	function B.clock(facing, face, along, y)
		local f = B.mount(facing, face, along, y)
		B.tube(f, "Metal", P.Paper, 0, 0, 0.12, 1.4, 0.24, "z", { collide = false })
		B.rod(f, P.Iron, 0, 0, 0.3, 0.5, 0.65, 0.3, 0.12, { collide = false })
	end

	function B.radiator(facing, face, along, y, width)
		local f = B.mount(facing, face, along, y)
		B.piece(f, "Metal", P.Plaster, 0, 1.75, 0.45, width, 2.5, 0.5)
	end

	local CORAL = { rgb(200, 116, 100), rgb(188, 104, 90), rgb(208, 132, 114), rgb(180, 96, 84), rgb(204, 124, 104) }
	-- Alternating depths, so every locker door gets its own line.
	function B.lockers(facing, face, start, count, y)
		for i = 0, count - 1 do
			local depth = if i % 2 == 0 then 1.5 else 1.62
			local f = B.mount(facing, face, start + i * 3 + 1.5, y)
			B.piece(f, "Metal", CORAL[(i * 3 + count) % 5 + 1], 0, 3.5, depth / 2, 3, 7, depth)
			-- Three slots to breathe through and a handle.
			for slot = 0, 2 do
				B.stroke(f, -0.7, 5.9 - slot * 0.32, depth + 0.03, 0.7, 5.9 - slot * 0.32, depth + 0.03)
			end
			B.stroke(f, 1.05, 3.1, depth + 0.03, 1.05, 3.9, depth + 0.03)
		end
	end

	-- A thin leg is one line, not the twelve edges of a very thin box.
	function B.leg(frame, ax, ay, az, bx, by, bz, thickness)
		B.rod(frame, P.Iron, ax, ay, az, bx, by, bz, thickness, { outline = false })
		B.stroke(frame, ax, ay, az, bx, by, bz)
	end

	function B.desk(x, z, degrees, y, lit)
		local f = B.frame(x, y or 0, z, degrees)
		B.piece(f, "Wood", lit or P.Oak, 0, 2.9, 0, 4, 0.3, 2.4)
		B.piece(f, "Metal", P.Iron, 0, 2.1, 0.8, 3.5, 1.3, 0.16)
		for _, leg in { { -1.8, -1 }, { 1.8, -1 }, { -1.8, 1 }, { 1.8, 1 } } do
			B.leg(f, leg[1], 0, leg[2], leg[1] * 0.95, 2.75, leg[2] * 0.9, 0.16)
		end
	end

	-- Cantilever classroom chair. `tip` lays it on its back.
	function B.chair(x, z, degrees, y, lit, tip)
		local f = B.frame(x, y or 0, z, degrees)
		if tip then
			f = f * CFrame.new(0, 0.95, 0) * CFrame.Angles(math.pi / 2, 0, 0) * CFrame.new(0, -1.9, 0)
		end
		lit = lit or P.Ochre
		B.piece(f, "Wood", lit, 0, 1.75, 0, 1.7, 0.2, 1.7)
		B.piece(f, "Wood", lit, 0, 2.6, 0.85, 1.66, 2.5, 0.16) -- down past shin height, where Movement looks for walls
		for side = -1, 1, 2 do
			B.leg(f, side * 0.72, 0, 0.95, side * 0.72, 3.9, 0.85, 0.14)
			B.leg(f, side * 0.76, 0, -0.78, side * 0.7, 1.65, -0.66, 0.14)
		end
	end

	-- A tall cupboard with no door left to speak of. Stand inside, stand still, and there is nobody there.
	-- pos: the middle of it. front: where somebody would stand to look in. yaw: the way out.
	function B.hide(facing, face, along, y)
		local f = B.mount(facing, face, along, y)
		for side = -1, 1, 2 do
			B.piece(f, "Wood", P.Dark, side * 1.88, 3.95, 1.6, 0.26, 7.9, 3.2)
			for slat = 0, 3 do
				B.stroke(f, side * 2.03, 2.2 + slat * 1.4, 0.4, side * 2.03, 2.2 + slat * 1.4, 2.9)
			end
		end
		B.piece(f, "Wood", P.Wood, 0, 8.04, 1.66, 4.3, 0.28, 3.5)
		B.rod(f, P.Steel, -1.74, 7.1, 0.7, 1.74, 7.1, 0.7, 0.12, { collide = false, outline = false })
		B.stroke(f, -1.74, 7.1, 0.7, 1.74, 7.1, 0.7)
		local out = (f * Vector3.new(0, 0, 1)) - f.Position
		table.insert(B.hides, { pos = f * Vector3.new(0, 0, 1.6), front = f * Vector3.new(0, 0, 5.6), yaw = math.atan2(-out.X, -out.Z) })
	end

	function B.lamp(x, y, z, drop)
		local f = B.frame(x, y, z)
		-- No fixed outline: it hangs, and Controllers/House lets it swing.
		B.rod(f, P.Iron, 0, 0, 0, 0, -drop, 0, 0.12, { collide = false, outline = false })
		local flex = #B.boxes
		B.tube(f, "Metal", P.Teal, 0, -drop - 0.35, 0, 1.3, 0.7, "y", { collide = false, outline = false })
		table.insert(B.lamps, { pivot = Vector3.new(x, y, z), drop = drop, boxes = { flex, #B.boxes } })
	end

	-- Broken glass: overlapping plates, each a hair taller than the last so their faces never coincide.
	function B.shards(x, y, z, width, depth, degrees)
		local tilt = { 0, 24, -31 }
		for i, turnBy in tilt do
			local scale = 1 - (i - 1) * 0.16
			local h = 0.05 + i * 0.012
			local f = B.frame(x + (i % 2 - 0.5) * (i - 1) * 0.35, y, z + (i % 3 - 1) * (i - 1) * 0.3, (degrees or 0) + turnBy)
			B.add("floor", "Glass", P.Glass, f * CFrame.new(0, h / 2, 0), Vector3.new(width * scale, h, depth * scale), { outline = "hazard" })
		end
	end

	-- A walkable slope whose upper face runs from the low point to the high one.
	function B.ramp(low, high, width, thickness, surface, lit, extra)
		local frame = CFrame.lookAt((low + high) / 2, high)
		B.add("ramp", surface, lit, frame * CFrame.new(0, -thickness / 2, 0), Vector3.new(width, thickness, (high - low).Magnitude), extra)
		return frame
	end

	-- Ramp to walk on, treads to look at, sheet-metal balustrades to not fall off.
	function B.stair(low, high, width, steps, left, right)
		local frame = B.ramp(low, high, width, 0.6, "Metal", P.Iron)
		local run = Vector3.new(high.X - low.X, 0, high.Z - low.Z)
		local flat = CFrame.lookAt(Vector3.zero, run)
		local inset = width - (if left then 0.3 else 0) - (if right then 0.3 else 0)
		local shift = (if left then 0.15 else 0) - (if right then 0.15 else 0)
		for i = 1, steps do
			local p = low:Lerp(high, (i - 0.5) / steps)
			B.add("prop", "Metal", P.Steel, CFrame.new(p) * flat * CFrame.new(shift, 0.12, 0), Vector3.new(inset, 0.2, run.Magnitude / steps - 0.15), { collide = false })
		end
		for side, on in { [-1] = left, [1] = right } do
			if on then
				B.add("prop", "Metal", P.Teal, frame * CFrame.new(side * (width / 2 - 0.1), 1.6, 0), Vector3.new(0.2, 3.2, (high - low).Magnitude))
			end
		end
	end

	-- Balcony balustrade between two points on one axis.
	function B.rail(x0, z0, x1, z1, y)
		local a, b = Vector3.new(x0, y, z0), Vector3.new(x1, y, z1)
		local length = (b - a).Magnitude
		local f = CFrame.lookAt((a + b) / 2, b)
		B.piece(f, "Metal", P.Teal, 0, 1.6, 0, 0.2, 3.2, length)
	end

	-- `walls`: "Tile" where they are tiled, which only the echo cares about.
	function B.room(name, x0, x1, y0, y1, z0, z1, walls)
		table.insert(B.rooms, { name = name, min = Vector3.new(x0, y0, z0), max = Vector3.new(x1, y1, z1), walls = walls })
	end

	function B.hazard(id, kind, pos, trigger, noise, cooldown, every)
		table.insert(B.hazards, { id = id, kind = kind, pos = pos, trigger = trigger, noise = noise, cooldown = cooldown, every = every })
	end

	function B.node(name, x, z, y)
		assert(not names[name], "duplicate node " .. name)
		table.insert(B.nodes, Vector3.new(x, y or 0, z))
		names[name] = #B.nodes
	end

	-- link("a b c") joins a-b and b-c.
	function B.link(chain)
		local previous
		for name in string.gmatch(chain, "%S+") do
			local id = names[name]
			assert(id, "unknown node " .. name)
			if previous then
				table.insert(B.links, { previous, id })
			end
			previous = id
		end
	end

	return B
end

return MapKit
