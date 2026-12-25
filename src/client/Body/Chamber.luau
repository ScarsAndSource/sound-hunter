--!nonstrict
-- The lobby set: the detention room, with the light all but gone. Desks pushed back, chairs up, lines on the board, one failing
-- lamp over a steel plate that somebody left on its driver. Sound shows the rest of it. Everything is built around the origin and moved to `centre` as it is placed.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)

local Chamber = {}

Chamber.PlateHalf = 4.6
Chamber.PlateTop = 3.35 -- height of the plate's surface above the floor

local BACK, SIDE, FRONT = -19, 27, 17 -- how far the walls are. The camera looks in from the open side, +Z
local HEIGHT = 17
local PIXELS = 40 -- of the board's surface, per stud
local LINE = "I must not make a sound."

local rgb = Color3.fromRGB
local BOARDS = rgb(62, 64, 67)
local PAINT = rgb(54, 57, 60)
local PLASTER = rgb(104, 108, 112)
local OAK = rgb(72, 74, 77)
local STEEL = rgb(92, 96, 98)
local IRON = rgb(40, 42, 44)
local SLATE = rgb(20, 22, 24)
local GLASS = rgb(60, 68, 76)

local function part(class: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material, parent: Instance)
	local instance = Instance.new(class)
	instance.Anchored = true
	instance.CanCollide = false
	instance.CanQuery = size.Magnitude > 2 -- the waves need something to land on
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

local function shell(centre: Vector3, parent: Instance, rng: Random)
	local depth, middle = FRONT - BACK, (FRONT + BACK) / 2
	local plank = 2.7
	for index = 0, SIDE * 2 / plank - 1 do
		local shade = rng:NextNumber(0.72, 1)
		part(
			"Part",
			Vector3.new(plank - 0.06, 0.2, depth + 8),
			CFrame.new(centre + Vector3.new(-SIDE + (index + 0.5) * plank, -0.12, middle + 4)),
			Color3.new(BOARDS.R * shade, BOARDS.G * shade, BOARDS.B * shade),
			Enum.Material.Wood,
			parent
		)
	end
	-- Gloss paint to the height of a hand, plaster above it.
	for _, band in { { 0, 4.4, PAINT, 0 }, { 4.4, 4.7, OAK, 0.14 }, { 4.7, HEIGHT, PLASTER, 0 } } do
		local tall, y, proud = band[2] - band[1], (band[1] + band[2]) / 2, band[4]
		part("Part", Vector3.new(SIDE * 2, tall, 0.4 + proud), CFrame.new(centre + Vector3.new(0, y, BACK - 0.2)), band[3], Enum.Material.Plaster, parent)
		for _, side in { -1, 1 } do
			part("Part", Vector3.new(0.4 + proud, tall, depth), CFrame.new(centre + Vector3.new(side * (SIDE + 0.2), y, middle)), band[3], Enum.Material.Plaster, parent)
		end
	end
	-- Tall windows on the left, with nothing outside them.
	for index = 0, 2 do
		local z = -12 + index * 10
		local at = centre + Vector3.new(-SIDE + 0.05, 10.4, z)
		part("Part", Vector3.new(0.2, 9, 6), CFrame.new(at), GLASS, Enum.Material.SmoothPlastic, parent)
		for _, bar in { { 0, 4.5, 0.3, 6.6 }, { 0, -4.5, 0.4, 6.6 }, { 0, 1.2, 0.2, 6 } } do
			part("Part", Vector3.new(0.4, bar[3], bar[4]), CFrame.new(at + Vector3.new(0.1, bar[2], 0)), PLASTER, Enum.Material.Wood, parent)
		end
		for _, along in { -3.1, 0, 3.1 } do
			part("Part", Vector3.new(0.4, 9, if along == 0 then 0.18 else 0.4), CFrame.new(at + Vector3.new(0.1, 0, along)), PLASTER, Enum.Material.Wood, parent)
		end
	end
end

-- The board, and three columns of the same line. Whoever wrote it did not get to the end.
local function blackboard(centre: Vector3, parent: Instance, rng: Random)
	local size = Vector3.new(31, 9, 0.3)
	local at = centre + Vector3.new(1, 9.2, BACK + 0.35)
	local board = part("Part", size, CFrame.new(at), SLATE, Enum.Material.Slate, parent)
	board.Name = "Blackboard"
	for _, edge in { { 0, 4.7, 32, 0.45 }, { 0, -4.7, 32, 0.45 }, { -15.7, 0, 0.45, 9.6 }, { 15.7, 0, 0.45, 9.6 } } do
		part("Part", Vector3.new(edge[3], edge[4], 0.6), CFrame.new(at + Vector3.new(edge[1], edge[2], 0.1)), OAK, Enum.Material.Wood, parent)
	end
	part("Part", Vector3.new(30, 0.16, 0.9), CFrame.new(at + Vector3.new(0, -4.85, 0.6)), OAK, Enum.Material.Wood, parent)
	for index, colour in { 6, 5, 7, 3 } do
		part("Part", Vector3.new(0.9, 0.2, 0.2), CFrame.new(at + Vector3.new(2 + index * 1.7, -4.68, 0.7)), Palette.Echo(colour, 0.3), Enum.Material.SmoothPlastic, parent)
	end
	part("Part", Vector3.new(1.5, 0.45, 0.6), CFrame.new(at + Vector3.new(-3, -4.55, 0.7)), rgb(48, 50, 52), Enum.Material.Fabric, parent)

	local gui = Instance.new("SurfaceGui")
	gui.Name = "Lines"
	gui.Face = Enum.NormalId.Back
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = PIXELS
	gui.LightInfluence = 1 -- it is chalk on a wall: with the lamp out there is nothing to read
	gui.Adornee = board
	local rows, columns = 7, 3
	for index = 0, rows * columns - 1 do
		local column, row = index // rows, index % rows
		local last = index == rows * columns - 2
		if index == rows * columns - 1 then
			break
		end
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.BorderSizePixel = 0
		label.FontFace = Font.new("rbxasset://fonts/families/PatrickHand.json")
		label.Text = if last then LINE:sub(1, 19) else LINE
		label.TextSize = 50 + math.floor(rng:NextNumber(-3, 3))
		label.TextColor3 = Palette.Bone
		label.TextTransparency = 0.28 + rng:NextNumber(0, 0.25) + column * 0.08
		label.TextXAlignment = Enum.TextXAlignment.Left
		-- Each row starts a little further in than the one above, as they do.
		label.Position = UDim2.fromOffset(46 + column * 410 + row * 3 + rng:NextInteger(-5, 5), 10 + row * 48 + rng:NextInteger(-3, 3))
		label.Size = UDim2.fromOffset(400, 52)
		label.Rotation = rng:NextNumber(-0.8, 0.8)
		label.Parent = gui
	end
	gui.Parent = board
end

local function clock(centre: Vector3, parent: Instance)
	local at = centre + Vector3.new(1, 15.4, BACK + 0.2)
	local turned = CFrame.Angles(0, math.pi / 2, 0) -- cylinders lie along X
	for _, ring in { { 0.3, 2.3, IRON }, { 0.4, 2, rgb(150, 156, 160) } } do
		local face = part("Part", Vector3.new(ring[1], ring[2], ring[2]), CFrame.new(at) * turned, ring[3], Enum.Material.SmoothPlastic, parent)
		face.Shape = Enum.PartType.Cylinder
	end
	-- Ten past four. It has been ten past four for some time.
	for _, hand in { { math.rad(-60), 0.8, 0.09 }, { math.rad(-125), 0.5, 0.13 } } do
		part("Part", Vector3.new(hand[3], hand[2], 0.06), CFrame.new(at + Vector3.new(0, 0, 0.24)) * CFrame.Angles(0, 0, hand[1]) * CFrame.new(0, hand[2] / 2, 0), IRON, Enum.Material.SmoothPlastic, parent)
	end
end

local function chair(frame: CFrame, parent: Instance)
	part("Part", Vector3.new(1.5, 0.14, 1.4), frame * CFrame.new(0, 1.6, 0), OAK, Enum.Material.Wood, parent)
	part("Part", Vector3.new(1.5, 0.8, 0.12), frame * CFrame.new(0, 2.9, 0.66), OAK, Enum.Material.Wood, parent)
	for _, x in { -0.65, 0.65 } do
		part("Part", Vector3.new(0.1, 1.6, 0.1), frame * CFrame.new(x, 0.8, -0.6), STEEL, Enum.Material.Metal, parent)
		part("Part", Vector3.new(0.1, 3.2, 0.1), frame * CFrame.new(x, 1.6, 0.62), STEEL, Enum.Material.Metal, parent)
	end
end

local function desk(frame: CFrame, up: boolean, parent: Instance)
	part("Part", Vector3.new(3.4, 0.18, 2.1), frame * CFrame.new(0, 2.6, 0), OAK, Enum.Material.Wood, parent)
	part("Part", Vector3.new(3, 0.5, 1.8), frame * CFrame.new(0, 2.25, 0), IRON, Enum.Material.Metal, parent)
	for _, x in { -1.5, 1.5 } do
		for _, z in { -0.85, 0.85 } do
			part("Part", Vector3.new(0.12, 2.5, 0.12), frame * CFrame.new(x, 1.25, z), STEEL, Enum.Material.Metal, parent)
		end
	end
	if up then
		-- Upside down on the desk, so the floor can be swept. Nobody has swept it.
		chair(frame * CFrame.new(0, 4.35, 0) * CFrame.Angles(math.pi, 0, 0), parent)
	else
		chair(frame * CFrame.new(0.2, 0, 1.7), parent)
	end
end

local DESKS = {
	{ 18, -13, true }, { 23.5, -12, true }, { 17.5, -7, true }, { 23, -6, false }, { 19.5, 0, true }, { 24, 3, true },
	{ -17.5, -13, true }, { -23, -12, false }, { -18, -6.5, true }, { -23.5, -4, true },
}

-- Returns { Folder, Plate (BasePart), PlateRest (CFrame), Glow (PointLight), Lamp (SpotLight) }.
function Chamber.Build(centre: Vector3)
	local rng = Random.new(7)
	local folder = Instance.new("Folder")
	folder.Name = "Chamber"
	shell(centre, folder, rng)
	blackboard(centre, folder, rng)
	clock(centre, folder)
	for _, spot in DESKS do
		desk(CFrame.new(centre + Vector3.new(spot[1], 0, spot[2])) * CFrame.Angles(0, rng:NextNumber(-0.24, 0.24), 0), spot[3], folder)
	end

	local half, top = Chamber.PlateHalf, Chamber.PlateTop
	local rest = CFrame.new(centre + Vector3.new(0, top - 0.08, 0))
	local plate = part("Part", Vector3.new(half * 2 + 0.3, 0.16, half * 2 + 0.3), rest, rgb(30, 34, 34), Enum.Material.Metal, folder)
	plate.Name = "Plate"
	plate.CastShadow = true

	-- The driver: a stem, a cone and a heavy magnet, bolted to three splayed legs.
	local upright = CFrame.Angles(0, 0, math.pi / 2)
	local function drum(y: number, height: number, diameter: number, color: Color3)
		local drumPart = part("Part", Vector3.new(height, diameter, diameter), CFrame.new(centre + Vector3.new(0, y, 0)) * upright, color, Enum.Material.Metal, folder)
		drumPart.Shape = Enum.PartType.Cylinder
	end
	drum(top - 0.75, 1.2, 0.35, STEEL)
	drum(top - 1.45, 0.3, 2.3, IRON)
	drum(top - 1.9, 0.6, 1.5, STEEL)
	for index = 0, 2 do
		local angle = index / 3 * 2 * math.pi + 0.4
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		rod(out * 0.5 + Vector3.new(0, top - 1.9, 0), out * 2.7, 0.16, IRON, centre, folder)
	end

	-- One lamp, hung where the whole class can see the experiment.
	local hang = 14.6
	rod(Vector3.new(0, hang, 0), Vector3.new(0, HEIGHT + 4, 0), 0.08, IRON, centre, folder)
	drum(hang + 0.35, 0.5, 1.1, IRON)
	drum(hang, 0.3, 3.4, IRON)
	drum(hang - 0.22, 0.16, 1.1, rgb(190, 204, 214))

	local function light(class: string, frame: CFrame, props): Light
		local anchor = part("Part", Vector3.new(0.2, 0.2, 0.2), frame + centre, Color3.new(), Enum.Material.SmoothPlastic, folder)
		anchor.Transparency = 1
		local lamp = Instance.new(class)
		lamp.Shadows = false
		for key, value in props do
			lamp[key] = value
		end
		lamp.Parent = anchor
		return lamp
	end
	local lamp = light("SpotLight", CFrame.lookAt(Vector3.new(0, hang - 0.5, 0), Vector3.zero, Vector3.xAxis), { Range = 22, Angle = 78, Brightness = 1.5, Color = rgb(196, 212, 226) })
	light("SpotLight", CFrame.lookAt(Vector3.new(1, 16, BACK + 9), Vector3.new(1, 8.4, BACK)), { Range = 26, Angle = 130, Brightness = 0.34, Color = rgb(190, 206, 220) })
	light("SpotLight", CFrame.lookAt(Vector3.new(-SIDE + 1, 13, 0), Vector3.new(4, 0, -2)), { Range = 52, Angle = 80, Brightness = 0.5, Color = rgb(150, 176, 204) })
	local glow = light("PointLight", CFrame.new(0, top + 2.2, 0), { Range = 14, Brightness = 0.4, Color = Palette.Bone })
	return { Folder = folder, Plate = plate, PlateRest = rest, Glow = glow, Lamp = lamp }
end

return Chamber
