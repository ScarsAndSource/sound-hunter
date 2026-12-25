--!nonstrict
-- The one arena: its data, its waypoint graph and every ray that is cast against it.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local MapKit = require(Shared.MapKit)
local Nav = require(Shared.Nav)

local Map = {
	Data = nil,
	Nav = nil,
	Folder = nil,
}

local MAP_ID = "School"
local HEAD = Vector3.new(0, 1.2, 0)

local S
local params

-- Built in Init so that every other service can rely on it from its own Start, before any client is let in.
function Map:Init(services)
	S = services
	Map.Data = MapKit.Get(MAP_ID)
	Map.Nav = Nav.new(Map.Data)
	Map.Folder = MapKit.Build(Map.Data, workspace)
	Map.Folder.Name = "Map"

	params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Map.Folder }
	params.RespectCanCollide = true -- decals and water are not walls
end

function Map:Cast(origin: Vector3, displacement: Vector3): RaycastResult?
	local length = displacement.Magnitude
	if not (length > 1e-4 and length < 1e4) then
		return nil
	end
	return workspace:Raycast(origin, displacement, params)
end

function Map:Sees(a: Vector3, b: Vector3): boolean
	return Map:Cast(a, b - a) == nil
end

-- Between two root centres, but at head height: a root centre is level with a desk top.
function Map:SeesBody(a: Vector3, b: Vector3): boolean
	return Map:Sees(a + HEAD, b + HEAD)
end

function Map:SurfaceAt(pos: Vector3): string
	return S.Rules.Current.floor or MapKit.SurfaceAt(Map.Data, pos)
end

-- `feet` is floor level, not the root centre.
function Map:FloorAt(feet: Vector3): number?
	return MapKit.FloorAt(Map.Data, feet)
end

-- The cupboard somebody with their feet here is standing in, or nil.
function Map:HideAt(feet: Vector3)
	for _, hide in Map.Data.hides or {} do
		local offset = feet - hide.pos
		if math.abs(offset.Y) < 3 and Vector3.new(offset.X, 0, offset.Z).Magnitude < Config.Body.HideReach then
			return hide
		end
	end
	return nil
end

function Map:InBounds(pos: Vector3): boolean
	local low, high = Map.Data.bounds.min, Map.Data.bounds.max
	return pos.X >= low.X
		and pos.X <= high.X
		and pos.Z >= low.Z
		and pos.Z <= high.Z
		and pos.Y >= low.Y - 2
		and pos.Y <= high.Y + 8
end

return Map
