--!nonstrict
-- The lobby set: an anechoic chamber, all black foam, with one steel plate on a driver in the middle.
-- Everything is built around the origin and moved to `centre` as it is placed.
local Chamber = {}

Chamber.PlateHalf = 4.6
Chamber.PlateTop = 3.35 -- height of the plate's surface above the chamber floor
Chamber.WallRadius = 37

local FOAM = Color3.fromRGB(23, 25, 27)
local FOAM_FLOOR = Color3.fromRGB(15, 16, 18)
local STEEL = Color3.fromRGB(70, 74, 78)
local BLACK_STEEL = Color3.fromRGB(26, 27, 29)

local function part(class: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material, parent: Instance)
	local instance = Instance.new(class)
	instance.Anchored = true
	instance.CanCollide = false
	instance.CanQuery = false
	instance.CanTouch = false
	instance.CastShadow = false
	instance.Size = size
	instance.CFrame = cframe
	instance.Color = color
	instance.Material = material
	instance.Parent = parent
	return instance
end

local function rod(from: Vector3, to: Vector3, thickness: number, color: Color3, centre: Vector3, parent: Instance)
	local a, b = centre + from, centre + to
	local length = (b - a).Magnitude
	return part("Part", Vector3.new(thickness, thickness, length), CFrame.lookAt((a + b) / 2, b), color, Enum.Material.Metal, parent)
end

-- Foam is laid in tiles of one wedge each. Neighbours are turned a quarter, as in a real chamber, so that light
-- arriving from any side catches half of them.
local function wall(centre: Vector3, parent: Instance, rng: Random)
	local columns, rows = 26, 5
	local span = math.rad(236) -- the camera never looks at the gap behind it
	local width = Chamber.WallRadius * span / columns
	local height = 5.4
	for column = 1, columns do
		local angle = math.pi + (column - 0.5) / columns * span - span / 2
		local out = Vector3.new(math.sin(angle), 0, math.cos(angle))
		for row = 1, rows do
			local depth = 4.2 + rng:NextNumber(-0.5, 0.9)
			local at = centre + out * (Chamber.WallRadius + depth / 2 - 4) + Vector3.new(0, (row - 0.5) * height - 1.5, 0)
			local face = CFrame.lookAt(at, at - out)
			local turned = (column + row) % 2 == 0
			-- The slope faces up and into the room; laid on its side it faces along the wall instead.
			local frame = if turned then face * CFrame.Angles(0, 0, math.pi / 2) else face
			local size = if turned then Vector3.new(height * 0.97, width * 0.97, depth) else Vector3.new(width * 0.97, height * 0.97, depth)
			part("WedgePart", size, frame, FOAM, Enum.Material.Fabric, parent)
		end
	end
end

local function floor(centre: Vector3, parent: Instance, rng: Random)
	local tile = 7.4
	for gridX = -4, 4 do
		for gridZ = -5, 3 do
			local x, z = gridX * tile, gridZ * tile
			if math.sqrt(x * x + z * z) < Chamber.WallRadius - 1 then
				local height = 2 + rng:NextNumber(0, 0.7)
				local turn = (gridX + gridZ) % 2 * math.pi / 2 + (if rng:NextNumber() < 0.5 then math.pi else 0)
				part(
					"WedgePart",
					Vector3.new(tile * 0.97, height, tile * 0.97),
					CFrame.new(centre + Vector3.new(x, height / 2 - 3.2, z)) * CFrame.Angles(0, turn, 0),
					FOAM_FLOOR,
					Enum.Material.Fabric,
					parent
				)
			end
		end
	end
end

-- A tensioned wire net is what people stand on in these rooms; the foam continues underneath it.
local function net(centre: Vector3, parent: Instance)
	local reach, step = 13, 2.6
	for index = -5, 5 do
		local offset = index * step
		local half = math.sqrt(math.max(reach * reach * 1.25 - offset * offset, 1))
		rod(Vector3.new(offset, -0.04, -half), Vector3.new(offset, -0.04, half), 0.05, BLACK_STEEL, centre, parent)
		rod(Vector3.new(-half, -0.04, offset), Vector3.new(half, -0.04, offset), 0.05, BLACK_STEEL, centre, parent)
	end
end

local function microphone(foot: Vector3, height: number, centre: Vector3, parent: Instance)
	local head = Vector3.new(foot.X * 0.62, height, foot.Z * 0.62)
	local top = Vector3.new(foot.X, height + 0.8, foot.Z)
	rod(foot, top, 0.12, BLACK_STEEL, centre, parent)
	rod(top + (top - head).Unit * 1.4, head, 0.09, BLACK_STEEL, centre, parent)
	for index = 0, 2 do
		local angle = index / 3 * 2 * math.pi
		rod(foot + Vector3.new(0, 0.7, 0), foot + Vector3.new(math.cos(angle) * 1.2, 0, math.sin(angle) * 1.2), 0.08, BLACK_STEEL, centre, parent)
	end
	local capsule = part("Part", Vector3.new(0.34, 0.34, 0.6), CFrame.lookAt(centre + head, centre + Vector3.new(0, Chamber.PlateTop, 0)), STEEL, Enum.Material.Metal, parent)
	capsule.Name = "Capsule"
end

-- Returns { Folder, Plate (BasePart), PlateRest (CFrame), Glow, Rim (PointLight) }.
function Chamber.Build(centre: Vector3)
	local rng = Random.new(7)
	local folder = Instance.new("Folder")
	folder.Name = "Chamber"
	wall(centre, folder, rng)
	floor(centre, folder, rng)
	net(centre, folder)

	local half, top = Chamber.PlateHalf, Chamber.PlateTop
	local rest = CFrame.new(centre + Vector3.new(0, top - 0.08, 0))
	local plate = part("Part", Vector3.new(half * 2 + 0.3, 0.16, half * 2 + 0.3), rest, BLACK_STEEL, Enum.Material.Metal, folder)
	plate.Name = "Plate"
	plate.Reflectance = 0.04

	-- The driver: a stem, a cone and a heavy magnet, bolted to three splayed legs.
	local upright = CFrame.Angles(0, 0, math.pi / 2) -- cylinders lie along X
	local function drum(y: number, height: number, diameter: number, color: Color3)
		local drumPart = part("Part", Vector3.new(height, diameter, diameter), CFrame.new(centre + Vector3.new(0, y, 0)) * upright, color, Enum.Material.Metal, folder)
		drumPart.Shape = Enum.PartType.Cylinder
	end
	drum(top - 0.75, 1.2, 0.35, STEEL)
	drum(top - 1.45, 0.3, 2.3, BLACK_STEEL)
	drum(top - 1.9, 0.6, 1.5, STEEL)
	for index = 0, 2 do
		local angle = index / 3 * 2 * math.pi + 0.4
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		rod(out * 0.5 + Vector3.new(0, top - 1.9, 0), out * 2.7, 0.16, BLACK_STEEL, centre, folder)
	end
	-- Cables run off into the dark.
	for _, run in { { 0.9, 3.6, 12, 1.4 }, { 2.7, 3, 11, -1.2 }, { 4.4, 4, 13, 0.8 } } do
		local last = Vector3.new(math.cos(run[1]) * 0.6, 0.06, math.sin(run[1]) * 0.6)
		for step = 1, 6 do
			local along = run[2] + (run[3] - run[2]) * (step - 1) / 5
			local bend = run[1] + math.sin(step * 1.1) * 0.12 * run[4]
			local nextPoint = Vector3.new(math.cos(bend) * along, 0.06, math.sin(bend) * along)
			rod(last, nextPoint, 0.1, BLACK_STEEL, centre, folder)
			last = nextPoint
		end
	end
	microphone(Vector3.new(-8.5, 0, -12), 8.6, centre, folder)
	microphone(Vector3.new(13.5, 0, -7), 7.2, centre, folder)

	local function light(y: number, z: number, range: number, brightness: number, color: Color3): PointLight
		local anchor = part("Part", Vector3.new(0.2, 0.2, 0.2), CFrame.new(centre + Vector3.new(0, y, z)), Color3.new(), Enum.Material.SmoothPlastic, folder)
		anchor.Transparency = 1
		local lamp = Instance.new("PointLight")
		lamp.Range = range
		lamp.Brightness = brightness
		lamp.Color = color
		lamp.Shadows = false
		lamp.Parent = anchor
		return lamp
	end
	local glow = light(top + 2.2, 0, 16, 0.9, Color3.fromRGB(237, 230, 214))
	-- High and behind: it only touches the upper edge of each foam wedge.
	local rim = light(19, -20, 44, 0.32, Color3.fromRGB(150, 176, 190))
	return { Folder = folder, Plate = plate, PlateRest = rest, Glow = glow, Rim = rim }
end

return Chamber
