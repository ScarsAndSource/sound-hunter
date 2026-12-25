--!nonstrict
-- Pathfinding over the map's waypoint graph. Everything is at floor level.
local MapKit = require(script.Parent.MapKit)

local Nav = {}
Nav.__index = Nav

local STOREY = 9 -- a node more than this far above or below is on another floor
local TRIES = 8 -- nearest nodes tested for a clear walk

function Nav.new(data)
	local self = setmetatable({}, Nav)
	self.data = data
	self.nodes = data.nodes
	self.edges = {}
	for i = 1, #data.nodes do
		self.edges[i] = {}
	end
	self.links = {}
	for _, pair in data.links do
		local a, b = pair[1], pair[2]
		local length = (data.nodes[a] - data.nodes[b]).Magnitude
		table.insert(self.edges[a], { to = b, cost = length })
		table.insert(self.edges[b], { to = a, cost = length })
		table.insert(self.links, pair)
	end
	return self
end

-- Vertical distance counts for more, so a point on the stairs prefers the stairs.
local function separation(a: Vector3, b: Vector3): number
	local dx, dy, dz = a.X - b.X, (a.Y - b.Y) * 4, a.Z - b.Z
	return dx * dx + dy * dy + dz * dz
end

-- The closest nodes on this storey, nearest first. `pos` may be at floor level or at root height.
function Nav:_near(pos: Vector3, count: number)
	local floorY = MapKit.FloorAt(self.data, pos)
	local at = Vector3.new(pos.X, floorY or pos.Y, pos.Z)
	local best = {}
	for i, node in self.nodes do
		if math.abs(node.Y - at.Y) < STOREY then
			local d = separation(node, at)
			if #best < count or d < best[#best].d then
				local slot = #best + 1
				while slot > 1 and best[slot - 1].d > d do
					slot -= 1
				end
				table.insert(best, slot, { i = i, d = d })
				best[count + 1] = nil
			end
		end
	end
	return best, at
end

-- The nearest node you can actually walk to. Falls back to the nearest one if every line is blocked.
function Nav:Nearest(pos: Vector3): number
	local best, at = self:_near(pos, TRIES)
	for _, entry in best do
		if MapKit.Walkable(self.data, at, self.nodes[entry.i], 0.9) then
			return entry.i
		end
	end
	if best[1] then
		return best[1].i
	end
	local closest, nearest = math.huge, 1
	for i, node in self.nodes do
		local d = separation(node, pos)
		if d < closest then
			closest, nearest = d, i
		end
	end
	return nearest
end

local function pushHeap(heap, cost, id)
	local i = #heap + 1
	heap[i] = { cost, id }
	while i > 1 do
		local parent = i // 2
		if heap[parent][1] <= heap[i][1] then
			break
		end
		heap[parent], heap[i] = heap[i], heap[parent]
		i = parent
	end
end

local function popHeap(heap)
	local top = heap[1]
	local size = #heap
	heap[1] = heap[size]
	heap[size] = nil
	size -= 1
	local i = 1
	while true do
		local child = i * 2
		if child > size then
			break
		end
		if child < size and heap[child + 1][1] < heap[child][1] then
			child += 1
		end
		if heap[i][1] <= heap[child][1] then
			break
		end
		heap[i], heap[child] = heap[child], heap[i]
		i = child
	end
	return top[1], top[2]
end

function Nav:_search(start: number, goal: number): { number }?
	local nodes, edges = self.nodes, self.edges
	local target = nodes[goal]
	local g, from, closed = { [start] = 0 }, {}, {}
	local heap = {}
	pushHeap(heap, (nodes[start] - target).Magnitude, start)
	while #heap > 0 do
		local _, id = popHeap(heap)
		if id == goal then
			local ids = { id }
			while from[id] do
				id = from[id]
				table.insert(ids, 1, id)
			end
			return ids
		end
		if not closed[id] then
			closed[id] = true
			for _, edge in edges[id] do
				local cost = g[id] + edge.cost
				if not closed[edge.to] and cost < (g[edge.to] or math.huge) then
					g[edge.to] = cost
					from[edge.to] = id
					pushHeap(heap, cost + (nodes[edge.to] - target).Magnitude, edge.to)
				end
			end
		end
	end
	return nil
end

-- Floor-level points from `from` to `to`, not including `from`.
function Nav:Path(from: Vector3, to: Vector3): { Vector3 }
	local data = self.data
	local startY = MapKit.FloorAt(data, from)
	local a = Vector3.new(from.X, startY or from.Y, from.Z)
	local endY = MapKit.FloorAt(data, to)
	local b = Vector3.new(to.X, endY or to.Y, to.Z)

	if (a - b).Magnitude < 40 and MapKit.Walkable(data, a, b) then
		return { b }
	end

	local goal = self:Nearest(b)
	local ids = self:_search(self:Nearest(a), goal)
	if not ids then
		return { self.nodes[self:Nearest(a)] }
	end
	local points = {}
	for _, id in ids do
		table.insert(points, self.nodes[id])
	end
	-- Only the ends are straightened: the first waypoints are often behind you and the last ones past the target.
	for _ = 1, 2 do
		if #points > 1 and MapKit.Walkable(data, a, points[2]) then
			table.remove(points, 1)
		end
	end
	if endY and MapKit.Fits(data, b, 0.9) then
		for _ = 1, 2 do
			if #points > 1 and MapKit.Walkable(data, points[#points - 1], b) then
				table.remove(points)
			end
		end
		if (points[#points] - b).Magnitude > 0.1 and MapKit.Walkable(data, points[#points], b, 0.9) then
			table.insert(points, b)
		end
	end
	return points
end

-- Somewhere along a random link, so it is always a place you can stand.
function Nav:RandomPoint(rng): Vector3
	local pair = self.links[rng:NextInteger(1, #self.links)]
	return self.nodes[pair[1]]:Lerp(self.nodes[pair[2]], rng:NextNumber())
end

function Nav:Distance(a: Vector3, b: Vector3): number
	local total, at = 0, a
	for _, point in self:Path(a, b) do
		total += (point - at).Magnitude
		at = point
	end
	return total
end

return Nav
