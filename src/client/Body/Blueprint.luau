--!nonstrict
-- The dead see the building as a drawing: thin grey lines that never move, one set per storey.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local MapKit = require(Shared.MapKit)

local Blueprint = {}
Blueprint.__index = Blueprint

local INK = Color3.fromRGB(92, 98, 90)
local AMBER = Color3.fromRGB(150, 108, 40)
local THICK = 0.09
local SHORTEST = 2.6 -- small clutter reads as noise from above
local PER_FRAME = 70

-- Floor heights of the building, lowest first.
function Blueprint.Levels(data): { number }
	local heights = {}
	for _, room in data.rooms do
		table.insert(heights, room.min.Y)
	end
	table.sort(heights)
	local levels = {}
	for _, height in heights do
		if #levels == 0 or height - levels[#levels] > 3 then
			table.insert(levels, height)
		end
	end
	return if #levels > 0 then levels else { 0 }
end

-- Which storey a height belongs to.
function Blueprint.LevelOf(levels: { number }, y: number): number
	local found = 1
	for index, height in levels do
		if y >= height - 2 then
			found = index
		end
	end
	return found
end

function Blueprint.new(data, budget: number, parent: Instance)
	local levels = Blueprint.Levels(data)
	local self = setmetatable({ Levels = levels, Folders = {}, _queue = {}, _parent = parent, _level = 0 }, Blueprint)
	for index in levels do
		local folder = Instance.new("Folder")
		folder.Name = "Blueprint" .. index
		self.Folders[index] = folder
	end
	local chosen = {}
	for _, segment in MapKit.Segments(data, Config.Echo.SegmentLength) do
		local length = (segment.b - segment.a).Magnitude
		if length >= SHORTEST and data.boxes[segment.box].kind ~= "ceiling" then
			table.insert(chosen, { segment = segment, length = length })
		end
	end
	table.sort(chosen, function(a, b)
		return a.length > b.length
	end)
	for index = math.min(budget, #chosen), 1, -1 do -- the longest lines are built first, so take from the end
		table.insert(self._queue, chosen[index].segment)
	end
	return self
end

function Blueprint:Show(level: number?)
	self._level = level or 0
	for index, folder in self.Folders do
		folder.Parent = if index == level then self._parent else nil
	end
end

-- Builds a few lines each frame, so dying never costs a hitch.
function Blueprint:Step()
	for _ = 1, math.min(PER_FRAME, #self._queue) do
		local segment = table.remove(self._queue)
		local line = Instance.new("Part")
		line.Anchored = true
		line.CanCollide = false
		line.CanQuery = false
		line.CanTouch = false
		line.CastShadow = false
		line.Material = Enum.Material.Neon
		line.Color = if segment.hazard then AMBER else INK
		local along = segment.b - segment.a
		line.Size = Vector3.new(THICK, THICK, along.Magnitude)
		local up = if math.abs(along.Unit.Y) > 0.95 then Vector3.xAxis else Vector3.yAxis
		line.CFrame = CFrame.lookAt((segment.a + segment.b) / 2, segment.b, up)
		line.Parent = self.Folders[Blueprint.LevelOf(self.Levels, segment.mid.Y)]
	end
end

function Blueprint:Destroy()
	for _, folder in self.Folders do
		folder:Destroy()
	end
	table.clear(self._queue)
end

return Blueprint
