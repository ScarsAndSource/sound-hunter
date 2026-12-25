--!nonstrict
--[[
	Bodies made of dark facets and lit edges. One description per creature, two ways to drive it:
	  Motor6Ds, for the player's own Humanoid (physics carries the limbs), or
	  direct CFrames through one BulkMoveTo, for everything that is only a picture. The first :Pose() switches to this.
]]
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Chladni = require(Shared.Chladni)
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)
local Ramp = require(script.Parent.Ramp)

local Rig = {}
Rig.__index = Rig

local V, C, A = Vector3.new, CFrame.new, CFrame.Angles
local X, Y, Z = Vector3.xAxis, Vector3.yAxis, Vector3.zAxis
local IDENTITY = CFrame.identity
local PARK = CFrame.new(0, 6000, 0)
local TAU = 2 * math.pi
local SKIN = Color3.fromRGB(6, 7, 8)
local STANCE = Config.Stance

---------------------------------------------------------------- description

-- A neon strip between two points of a joint's space.
local function strip(a: Vector3, b: Vector3, thick: number)
	local along = b - a
	local up = if math.abs(along.Unit.Y) > 0.95 then X else Y
	return { cf = CFrame.lookAt((a + b) / 2, b, up), size = V(thick, thick, along.Magnitude), glow = true }
end

-- Half of a V-shaped torso: broad at the shoulder, nothing at the waist. side is 1 (right) or -1.
local function flank(side: number, width: number, height: number, depth: number)
	return {
		cf = CFrame.fromMatrix(V(side * width / 2, height / 2, 0), V(0, 0, -side), V(0, -1, 0), V(-side, 0, 0)),
		size = V(depth, height, width),
		wedge = true,
	}
end

-- A gramophone horn opening along -Z. Petals are dark, the rim and spokes are lit.
local function horn(pieces, frame: CFrame, throat: number, mouth: number, depth: number, count: number, petals: boolean, thick: number)
	for index = 1, count do
		local angle = (index - 0.5) / count * TAU
		local nextAngle = angle + TAU / count
		local rim = V(math.cos(angle) * mouth, math.sin(angle) * mouth, -depth)
		local rimNext = V(math.cos(nextAngle) * mouth, math.sin(nextAngle) * mouth, -depth)
		local root = V(math.cos(angle) * throat, math.sin(angle) * throat, 0)
		local edge = strip(rim, rimNext, thick)
		edge.cf = frame * edge.cf
		table.insert(pieces, edge)
		if index % 2 == 0 then
			local spoke = strip(root, rim, thick * 0.6)
			spoke.cf = frame * spoke.cf
			table.insert(pieces, spoke)
		end
		if petals then
			local middle = (angle + nextAngle) / 2
			local out = V(math.cos(middle), math.sin(middle), 0)
			local from, to = out * throat, out * (mouth * math.cos(math.pi / count)) - Z * depth
			local length = (to - from).Magnitude
			local look = (to - from).Unit
			local side = look:Cross(out).Unit
			table.insert(pieces, {
				cf = frame * CFrame.fromMatrix((from + to) / 2, side, look:Cross(side) * -1, -look),
				size = V(mouth * math.sin(math.pi / count) * 1.45, 0.07, length),
			})
		end
	end
end

-- Round flesh. `along` is the axis a limb runs in; the engine's cylinders lie along X.
local function limb(at: Vector3, length: number, thick: number, along: string?)
	local turn = if along == "x" then IDENTITY elseif along == "z" then A(0, math.pi / 2, 0) else A(0, 0, math.pi / 2)
	return { cf = CFrame.new(at) * turn, size = V(length, thick, thick), shape = "Cylinder" }
end

local function ball(at: Vector3, size: number)
	return { cf = CFrame.new(at), size = V(size, size, size), shape = "Ball" }
end

-- A lit line through several points: the outline of somebody, drawn once down each side.
local function contour(pieces, thick: number, points)
	for index = 1, #points - 1 do
		table.insert(pieces, strip(points[index], points[index + 1], thick))
	end
end

-- Joints are listed parents first. at: joint position in the parent's space. main: the part that carries the joint.
-- with: the joint it is seen together with, when only part of a body is drawn (Rig:Only).

--[[
	Whose head it is, from behind, in the dark: one shape of hair for every colour. It goes with the colour and not with the
	person, so somebody in disguise wears the hair as well. Boxes and balls { x, y, z, width, height, depth, pitch?, roll? }
	(a ball has only one size), then lines { from, to }, all in the head's space, where the skull is a ball round (0, 0.5, 0).
]]
local HAIR, STRANDS = 5, 3 -- the most of each that any of them needs
local HEADS = {
	{ name = "Bob", { 0, 0.53, 0.03, 0.72 }, { -0.3, 0.29, 0.05, 0.14, 0.52, 0.46 }, { 0.3, 0.29, 0.05, 0.14, 0.52, 0.46 }, { 0, 0.3, 0.25, 0.6, 0.54, 0.16 },
		lines = { { V(-0.39, 0.5, 0.12), V(-0.39, 0.03, 0.12) }, { V(0.39, 0.5, 0.12), V(0.39, 0.03, 0.12) }, { V(-0.3, 0.03, 0.34), V(0.3, 0.03, 0.34) } } },
	{ name = "Ponytail", { 0, 0.53, 0.02, 0.69 }, { 0, 0.68, 0.38, 0.22 }, { 0, 0.33, 0.52, 0.18, 0.72, 0.18, 0.2 },
		lines = { { V(-0.1, 0.66, 0.5), V(-0.1, 0.0, 0.66) }, { V(0.1, 0.66, 0.5), V(0.1, 0.0, 0.66) } } },
	{ name = "Bun", { 0, 0.53, 0.02, 0.69 }, { 0, 0.93, 0.12, 0.36 },
		lines = { { V(-0.18, 0.95, 0.14), V(0, 1.13, 0.14) }, { V(0.18, 0.95, 0.14), V(0, 1.13, 0.14) } } },
	{ name = "Quiff", { 0, 0.53, 0.02, 0.69 }, { 0, 0.88, -0.08, 0.44, 0.24, 0.46, 0.35 },
		lines = { { V(-0.23, 0.9, 0.1), V(-0.23, 1.1, -0.26) }, { V(0.23, 0.9, 0.1), V(0.23, 1.1, -0.26) }, { V(-0.23, 1.1, -0.26), V(0.23, 1.1, -0.26) } } },
	{ name = "Pigtails", { 0, 0.53, 0.02, 0.69 }, { -0.45, 0.32, 0.1, 0.16, 0.64, 0.18, 0, -0.3 }, { 0.45, 0.32, 0.1, 0.16, 0.64, 0.18, 0, 0.3 },
		lines = { { V(-0.44, 0.64, 0.12), V(-0.64, 0.03, 0.12) }, { V(0.44, 0.64, 0.12), V(0.64, 0.03, 0.12) } } },
	{ name = "Hood", { 0, 0.51, 0.07, 0.88 }, { 0, 0.1, 0.14, 0.72, 0.3, 0.56 }, { 0, 0.74, 0.4, 0.3, 0.3, 0.3, 0.78 },
		lines = { { V(-0.44, 0.56, 0.1), V(-0.38, 0.0, 0.14) }, { V(0.44, 0.56, 0.1), V(0.38, 0.0, 0.14) }, { V(-0.34, 0.0, 0.43), V(0.34, 0.0, 0.43) } } },
	{ name = "Curls", { 0, 0.8, 0.04, 0.52 }, { -0.25, 0.66, 0.08, 0.46 }, { 0.25, 0.66, 0.08, 0.46 }, { 0, 0.58, 0.24, 0.46 }, { 0, 0.52, 0.02, 0.68 },
		lines = { { V(-0.47, 0.62, 0.12), V(-0.3, 0.92, 0.12) }, { V(0.47, 0.62, 0.12), V(0.3, 0.92, 0.12) } } },
	{ name = "Cap", { 0, 0.55, 0.01, 0.7 }, { 0, 0.62, -0.44, 0.46, 0.05, 0.36, -0.12 }, { 0, 0.92, 0.01, 0.1 },
		lines = { { V(-0.35, 0.61, 0.08), V(0, 0.61, 0.37) }, { V(0.35, 0.61, 0.08), V(0, 0.61, 0.37) }, { V(-0.23, 0.6, -0.62), V(0.23, 0.6, -0.62) } } },
	{ name = "Long", { 0, 0.53, 0.03, 0.72 }, { 0, 0.02, 0.27, 0.62, 1.24, 0.15 }, { -0.31, 0.28, 0.06, 0.12, 0.6, 0.4 }, { 0.31, 0.28, 0.06, 0.12, 0.6, 0.4 },
		lines = { { V(-0.35, 0.5, 0.24), V(-0.31, -0.6, 0.35) }, { V(0.35, 0.5, 0.24), V(0.31, -0.6, 0.35) }, { V(-0.31, -0.6, 0.35), V(0.31, -0.6, 0.35) } } },
	{ name = "FlatTop", { 0, 0.52, 0.01, 0.68 }, { 0, 0.86, 0.03, 0.58, 0.34, 0.56 },
		lines = { { V(-0.3, 0.7, 0.1), V(-0.3, 1.03, 0.1) }, { V(0.3, 0.7, 0.1), V(0.3, 1.03, 0.1) }, { V(-0.3, 1.03, 0.3), V(0.3, 1.03, 0.3) } } },
	{ name = "Swept", { 0, 0.53, 0.02, 0.69 }, { 0.14, 0.86, -0.04, 0.56, 0.18, 0.52, 0, -0.38 }, { 0.32, 0.56, -0.06, 0.12, 0.46, 0.42 },
		lines = { { V(-0.14, 1.04, 0.1), V(0.4, 0.8, 0.1) }, { V(0.4, 0.8, 0.1), V(0.39, 0.33, 0.1) } } },
	{ name = "Beanie", { 0, 0.6, 0.02, 0.75 }, { 0, 1.03, 0.02, 0.22 }, { 0, 0.5, 0.02, 0.7, 0.16, 0.7 },
		lines = { { V(-0.36, 0.43, 0.1), V(0, 0.43, 0.38) }, { V(0.36, 0.43, 0.1), V(0, 0.43, 0.38) } } },
}
Rig.Heads = HEADS

-- An ordinary pupil, a little underfed, in a blazer that was bought to be grown into.
local function person()
	local joints = {
		{ name = "Pelvis", parent = 0, at = V(0, -0.45, 0), main = { cf = C(0, 0.02, 0), size = V(0.56, 0.4, 0.4), shape = "Cylinder" } },
		{ name = "Chest", parent = 1, at = V(0, 0.15, 0), main = { cf = C(0, 0.34, 0) * A(0, 0, math.pi / 2), size = V(0.6, 0.52, 0.44), shape = "Cylinder" } },
		{ name = "Head", parent = 2, at = V(0, 1.64, 0), main = { cf = C(0, 0.5, 0), size = V(0.62, 0.62, 0.62), shape = "Ball" } },
	}
	local pieces = { {}, {}, {} }
	local torso, head = pieces[2], pieces[3]
	for _, side in { -1, 1 } do
		local half = flank(side, 0.6, 1.5, 0.46)
		half.cf += V(0, -0.04, 0)
		table.insert(torso, half)
		table.insert(torso, { cf = C(side * 0.33, 1.49, 0) * A(0, 0, -side * 0.34), size = V(0.68, 0.24, 0.42) }) -- shoulders slope
		table.insert(torso, { cf = C(side * 0.21, -0.12, 0) * A(0, 0, side * 0.1), size = V(0.42, 0.5, 0.5) }) -- the skirt of the blazer
		-- Down the seam: collar, shoulder, under the arm, waist, hem.
		contour(torso, 0.04, { V(side * 0.15, 1.72, 0.1), V(side * 0.36, 1.62, 0.12), V(side * 0.6, 1.5, 0.08) })
		contour(torso, 0.04, { V(side * 0.5, 1.14, 0.1), V(side * 0.33, 0.5, 0.18), V(side * 0.36, 0.14, 0.2), V(side * 0.44, -0.36, 0.24) })
		table.insert(torso, strip(V(side * 0.17, 1.66, -0.2), V(side * 0.03, 0.86, -0.27), 0.034)) -- lapels
		table.insert(torso, strip(V(side * 0.44, -0.36, 0.26), V(side * 0.04, -0.36, 0.28), 0.034)) -- the hem, and the vent in it
	end
	table.insert(torso, limb(V(0, 1.68, 0), 0.36, 0.25))
	table.insert(torso, strip(V(0, 0.02, 0.27), V(0, -0.36, 0.28), 0.028))
	table.insert(torso, { cf = C(-0.27, 1.16, -0.24) * A(0, 0, math.pi / 4), size = V(0.13, 0.13, 0.05), glow = true, mark = true }) -- the badge on the pocket
	table.insert(head, { cf = C(0, 0.27, -0.08), size = V(0.34, 0.26, 0.4) }) -- jaw
	-- The line of the skull from ear to ear, set back because that is the side its owner looks at.
	local skull = {}
	for index = 0, 8 do
		local angle = -0.6 + index / 8 * (math.pi + 1.2)
		table.insert(skull, V(math.cos(angle) * 0.37, 0.54 + math.sin(angle) * 0.37, 0.05))
	end
	contour(head, 0.036, skull)
	for _, side in { -1, 1 } do
		local shoulder = #joints + 1
		table.insert(joints, { name = "Arm", side = side, parent = 2, at = V(side * 0.65, 1.38, 0), main = { cf = C(0, -0.55, 0) * A(0, 0, math.pi / 2), size = V(1.12, 0.26, 0.26), shape = "Cylinder" } })
		table.insert(joints, { name = "Forearm", side = side, parent = shoulder, at = V(0, -1.12, 0), main = { cf = C(0, -0.46, 0) * A(0, 0, math.pi / 2), size = V(0.94, 0.23, 0.23), shape = "Cylinder" } })
		pieces[shoulder] = { ball(V(0, 0, 0), 0.32), strip(V(side * 0.15, 0, 0), V(side * 0.14, -1.08, 0), 0.034) }
		pieces[shoulder + 1] = {
			ball(V(0, 0, 0), 0.25),
			limb(V(0, -0.98, 0), 0.16, 0.15), -- a wrist, and a hand half closed
			{ cf = C(0, -1.18, -0.02), size = V(0.1, 0.3, 0.2) },
			{ cf = C(-side * 0.02, -1.13, -0.14) * A(0.5, 0, 0), size = V(0.08, 0.2, 0.08) },
			strip(V(side * 0.13, -0.04, 0), V(side * 0.125, -0.92, 0), 0.034),
			strip(V(side * 0.125, -0.92, -0.08), V(side * 0.125, -0.92, 0.1), 0.034), -- the cuff
			strip(V(side * 0.07, -1.02, 0), V(side * 0.05, -1.33, -0.04), 0.03),
		}
	end
	for _, side in { -1, 1 } do
		local hip = #joints + 1
		table.insert(joints, { name = "Thigh", side = side, parent = 1, at = V(side * 0.22, 0, 0), main = { cf = C(0, -0.62, 0) * A(0, 0, math.pi / 2), size = V(1.28, 0.34, 0.34), shape = "Cylinder" } })
		table.insert(joints, { name = "Shin", side = side, parent = hip, at = V(0, -1.3, 0), main = { cf = C(0, -0.54, 0) * A(0, 0, math.pi / 2), size = V(1.1, 0.27, 0.27), shape = "Cylinder" } })
		pieces[hip] = { strip(V(side * 0.19, -0.3, 0), V(side * 0.16, -1.26, 0), 0.036) }
		pieces[hip + 1] = {
			ball(V(0, 0, 0), 0.31),
			{ cf = C(0, -1.14, -0.02), size = V(0.24, 0.16, 0.36) }, -- a shoe: the heel, then a toe
			{ cf = C(0, -1.155, -0.3), size = V(0.22, 0.12, 0.34) },
			strip(V(side * 0.155, -0.04, 0), V(side * 0.15, -1.04, 0), 0.034),
			strip(V(side * 0.13, -1.19, 0.16), V(side * 0.12, -1.19, -0.46), 0.034),
		}
	end
	return { joints = joints, pieces = pieces, height = 5.4, dots = 9, hair = true }
end

-- Repeatable, 0 to 1: every petal is a little different, and the same every night.
local function odd(n: number): number
	local v = math.sin(n * 91.7 + 13.1) * 4375.85
	return v - math.floor(v)
end

local PETALS = 8
local THROAT = 0.17
local INNER = 0.96 -- how long the first half of a petal is
local THORNS = { 1.15, 0.5, 0.92, 0.36, 1.32, 0.62, 0.28, 1 } -- and the second. It has been in a great many doorways

--[[
	The deputy head. He had the horn made larger, and went on having it made larger. What is left of him holds it up: a frock
	coat with nobody much in it, arms that reach his shins, and where his neck was, the swan neck of a gramophone.
	The horn is eight plates on two hinges each, with whatever is left of a rim. Shut it is a bud, and that is how it listens. In the throat is a cochlea.
]]
local function listener()
	local joints = {
		{ name = "Pelvis", parent = 0, at = V(0, 1.9, 0), main = { cf = C(0, 0, 0), size = V(0.6, 0.36, 0.34) } },
		{ name = "Chest", parent = 1, at = V(0, 0.1, 0), main = { cf = C(0, 0.5, 0.02), size = V(0.34, 1.1, 0.36) } },
		{ name = "Neck", parent = 2, at = V(0, 1.62, 0.04), main = { cf = C(0, 0.3, 0.15) * A(0.46, 0, 0) * A(0, 0, math.pi / 2), size = V(0.72, 0.2, 0.2), shape = "Cylinder" } },
		{ name = "Head", parent = 3, at = V(0, 1.14, -0.06), main = { cf = C(0, 0, 0.06), size = V(0.36, 0.36, 0.36), shape = "Ball" } },
	}
	local pieces = { {}, {}, {}, {} }
	local coat, neck, head = pieces[2], pieces[3], pieces[4]
	for _, side in { -1, 1 } do
		table.insert(coat, flank(side, 0.78, 1.72, 0.46))
		-- Shoulders that rise to points, and a collar that stands up by itself.
		table.insert(coat, { cf = C(side * 0.52, 1.72, 0.02) * A(0, 0, side * 0.2), size = V(0.96, 0.2, 0.4) })
		table.insert(coat, { cf = C(side * 0.2, 1.92, 0.17) * A(-0.2, side * 0.5, -side * 0.22), size = V(0.34, 0.56, 0.06) })
		contour(coat, 0.05, { V(side * 0.14, 1.68, 0.1), V(side * 1.02, 1.93, 0.02), V(side * 0.8, 1.5, 0), V(side * 0.32, 0.42, 0.02), V(side * 0.34, -0.1, 0.04) })
		contour(coat, 0.04, { V(side * 0.36, 1.66, 0.22), V(side * 0.44, 2.2, 0.16), V(side * 0.12, 2.12, 0.24) })
		contour(coat, 0.045, { V(side * 0.3, 1.74, -0.22), V(side * 0.36, 1.2, -0.27), V(side * 0.1, 0.1, -0.24) }) -- the coat hangs open
		for rib = 0, 3 do
			local y, wide = 1.36 - rib * 0.24, 0.29 - rib * 0.045
			contour(coat, 0.028, { V(side * 0.03, y, -0.27), V(side * wide * 0.65, y - 0.02, -0.26), V(side * wide, y + 0.09, -0.2) })
		end
	end
	-- More of them have grown out of its back.
	horn(coat, C(-0.5, 1.45, 0.25) * A(0.7, 2.5, 0), 0.06, 0.42, 0.7, 5, false, 0.04)
	horn(coat, C(0.42, 0.95, 0.25) * A(-0.1, -2.7, 0), 0.05, 0.3, 0.5, 5, false, 0.035)
	-- Up and back out of the collar, then over and down again.
	local bend = { V(0, 0, 0), V(0, 0.6, 0.3), V(0, 0.98, 0.32), V(0, 1.2, 0.12), V(0, 1.14, -0.06) }
	for index = 2, #bend - 1 do
		local a, b = bend[index], bend[index + 1]
		local thick = 0.2 + index * 0.025
		table.insert(neck, { cf = CFrame.lookAt((a + b) / 2, b, X) * A(0, math.pi / 2, 0), size = V((b - a).Magnitude + 0.1, thick, thick), shape = "Cylinder" })
	end
	for _, side in { -1, 1 } do
		local line = {}
		for index, point in bend do
			line[index] = point + V(side * (0.1 + index * 0.012), 0, 0)
		end
		contour(neck, 0.036, line)
	end
	-- The cochlea: two turns and a half, coming towards you.
	local spiral = {}
	for index = 0, 13 do
		local t = index / 13
		local angle, reach = t * 2.4 * TAU, 0.035 + 0.25 * t
		table.insert(spiral, V(math.cos(angle) * reach, math.sin(angle) * reach, -0.36 + 0.2 * t))
	end
	contour(head, 0.034, spiral)
	table.insert(head, { cf = C(0, 0, -0.38), size = V(0.07, 0.07, 0.05), glow = true, mark = true })

	for _, side in { -1, 1 } do
		local shoulder = #joints + 1
		table.insert(joints, { name = "Arm", side = side, parent = 2, at = V(side * 0.86, 1.6, 0), main = { cf = C(0, -1.12, 0), size = V(0.2, 2.3, 0.24) } })
		table.insert(joints, { name = "Forearm", side = side, parent = shoulder, at = V(0, -2.24, 0), main = { cf = C(0, -1.02, 0), size = V(0.17, 2.1, 0.2) } })
		pieces[shoulder] = { strip(V(side * 0.12, 0, 0), V(side * 0.12, -2.2, 0), 0.046) }
		pieces[shoulder + 1] = {
			{ cf = C(0, -1.86, 0), size = V(0.3, 0.42, 0.34) }, -- a cuff, much too wide for what comes out of it
			strip(V(side * 0.1, 0, 0), V(side * 0.1, -1.66, 0), 0.046),
			strip(V(side * 0.16, -1.66, 0), V(side * 0.16, -2.07, 0), 0.04),
			strip(V(-0.15, -2.08, -0.17), V(0.15, -2.08, -0.17), 0.036),
			strip(V(-0.15, -2.08, 0.17), V(0.15, -2.08, 0.17), 0.036),
		}
	end
	for _, side in { -1, 1 } do
		local hip = #joints + 1
		table.insert(joints, { name = "Thigh", side = side, parent = 1, at = V(side * 0.26, 0, 0), main = { cf = C(0, -1.15, 0), size = V(0.2, 2.3, 0.24) } })
		table.insert(joints, { name = "Shin", side = side, parent = hip, at = V(0, -2.3, 0), main = { cf = C(0, -1.3, 0), size = V(0.14, 2.6, 0.17) } })
		pieces[hip] = { strip(V(side * 0.12, -0.05, 0), V(side * 0.12, -2.26, 0), 0.046) }
		pieces[hip + 1] = {
			ball(V(0, 0, 0), 0.25),
			{ cf = C(0, -2.47, -0.24) * A(0.09, 0, 0), size = V(0.17, 0.13, 0.82) }, -- good shoes, once
			strip(V(side * 0.09, -0.1, 0), V(side * 0.09, -2.56, 0), 0.046),
			strip(V(0, -2.55, 0.16), V(0, -2.47, -0.7), 0.04),
		}
	end
	for index, side in { -1, 1 } do
		local hand = #joints + 1
		table.insert(joints, { name = "Hand", side = side, parent = 4 + index * 2, with = 4 + index * 2, at = V(0, -2.1, 0), main = { cf = C(0, -0.14, 0), size = V(0.2, 0.32, 0.09) } })
		local fingers = {}
		for finger = 0, 4 do
			local across = (finger - 2) * 0.05
			local long = if finger == 0 then 0.66 else 1.02 - math.abs(finger - 2.4) * 0.11
			local knuckle = V(across * 1.6, -0.28, 0)
			local middle = knuckle + V(across * 2.6, -long * 0.5, -0.04)
			contour(fingers, 0.03, { knuckle, middle, middle + V(across * 1.5, -long * 0.6, -0.3) })
		end
		pieces[hand] = fingers
	end
	-- Coat tails, each on its own hinge: they arrive after he does.
	for index, tail in { { -0.2, 0.18, 2.5 }, { 0.2, 0.18, 2.3 }, { -0.37, 0.02, 1.95 }, { 0.37, 0.02, 2.15 } } do
		local x, z, long = tail[1], tail[2], tail[3]
		local wide = if index <= 2 then 0.4 else 0.1
		local deep = if index <= 2 then 0.06 else 0.36
		local out = if x < 0 then -1 else 1
		table.insert(joints, { name = "Tail" .. index, parent = 1, with = 1, at = V(x, 0.14, z), main = { cf = C(0, -long / 2, 0), size = V(wide, long, deep) } })
		local edgeX, edgeZ = if index <= 2 then out * wide / 2 else out * 0.06, if index <= 2 then 0.04 else deep / 2
		pieces[#joints] = {
			strip(V(edgeX, 0, edgeZ), V(edgeX, -long, edgeZ), 0.04),
			-- Torn, not cut.
			strip(V(edgeX, -long, edgeZ), V(0, -long - 0.24, 0), 0.036),
			strip(V(0, -long - 0.24, 0), V(if index <= 2 then -edgeX else 0, -long + 0.04, if index <= 2 then edgeZ else -edgeZ), 0.036),
		}
	end
	local petals = {}
	for index = 1, PETALS do
		local angle = (index - 0.75) / PETALS * TAU
		local long = THORNS[index]
		local wide = 0.17 + 0.05 * long
		local inner = #joints + 1
		petals[index] = { inner = inner, angle = angle, slack = if index == 6 then -0.6 else (odd(index + 40) - 0.5) * 0.5 }
		table.insert(joints, { name = "Petal" .. index, parent = 4, with = 4, at = V(math.cos(angle) * THROAT, math.sin(angle) * THROAT, -0.06), main = { cf = C(0, 0, -INNER / 2), size = V(0.05, 0.5, INNER) } })
		table.insert(joints, { name = "Tip" .. index, parent = inner, with = 4, at = V(0, 0, -INNER), main = { cf = C(0, wide / 2, -long / 2), size = V(0.05, wide, long), wedge = true } })
		pieces[inner] = {
			strip(V(-0.02, -0.29, -INNER), V(-0.02, 0.29, -INNER), 0.055), -- the lip
			-- Teeth, long and short. You only see them once it opens.
			strip(V(-0.03, 0.06, -INNER + 0.06), V(-0.3 - 0.12 * odd(index + 7), 0.03, -INNER - 0.1), 0.034),
			strip(V(-0.03, -0.12, -INNER + 0.1), V(-0.2 - 0.1 * odd(index + 21), -0.09, -INNER - 0.02), 0.028),
		}
		pieces[inner + 1] = {
			{ cf = C(0, -wide / 2, -long / 2) * A(0, 0, math.pi), size = V(0.05, wide, long), wedge = true },
			strip(V(0, wide, 0), V(0, 0, -long), 0.046),
			strip(V(0, -wide, 0), V(0, 0, -long), 0.046),
		}
	end
	return { joints = joints, pieces = pieces, height = 9, dots = 0, petals = petals }
end

local SPECS = {}
Rig.Leg = { Person = { 1.3, 1.26, 2.55 }, Listener = { 2.3, 2.68, 4.9 } } -- thigh, shin, hip height

---------------------------------------------------------------- motion

-- Two-bone leg. `forward` and `down` place the foot from the hip. Returns thigh and knee pitch; positive swings forwards.
function Rig.SolveLeg(upper: number, lower: number, forward: number, down: number): (number, number)
	local distance = math.clamp(math.sqrt(forward * forward + down * down), math.abs(upper - lower) + 0.05, upper + lower - 0.005)
	local toFoot = math.atan2(forward, down)
	local atHip = math.acos(math.clamp((upper * upper + distance * distance - lower * lower) / (2 * upper * distance), -1, 1))
	local atKnee = math.acos(math.clamp((upper * upper + lower * lower - distance * distance) / (2 * upper * lower), -1, 1))
	return toFoot + atHip, atKnee - math.pi
end

-- Where a foot is through its cycle: on the ground for the first half, in the air for the second.
local function foot(phase: number, reach: number, lift: number): (number, number)
	phase %= 1
	if phase < 0.5 then
		return reach * (1 - 4 * phase), 0
	end
	local u = (phase - 0.5) * 2
	return -reach * math.cos(math.pi * u), math.sin(math.pi * u) * lift
end

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

local ACT_TIME = { Strike = 0.46, Clap = 0.5, Throw = 0.55 }

-- Joint order for a person: 1 pelvis, 2 chest, 3 head, 4-7 arms (left, right), 8-11 legs (left, right).
local function posePerson(self, speed: number, stance: number, dt: number)
	local p, turn = self._p, self._turn
	local k = if dt <= 0 then 1 else 1 - math.exp(-dt * 11)
	p.move += (math.clamp(speed / 4, 0, 1) - p.move) * k
	p.crouch += ((if stance == STANCE.Crouch then 1 else 0) - p.crouch) * k
	p.sprint += (math.clamp((speed - 12) / 6, 0, 1) - p.sprint) * k
	p.clock += dt
	local stride = Config.Move.Stride[stance] or Config.Move.Stride[STANCE.Walk]
	p.phase = (p.phase + speed * dt / (2 * stride)) % 1
	local move, crouch, sprint = p.move, p.crouch, p.sprint
	local cycle = p.phase * TAU
	local breath = math.sin(p.clock * 1.6 + self._seed) * (1 - move)
	-- Weight: the hips travel over whichever foot is down, and the body leans into a start and back from a stop.
	local gained = if dt > 0 then math.clamp((speed - p.speed) / dt, -60, 60) else 0
	p.speed = speed
	p.lean += (gained * 0.0045 - p.lean) * (if dt <= 0 then 1 else 1 - math.exp(-dt * 7))
	local sway = math.sin(cycle) * 0.07 * move + math.sin(p.clock * 0.55 + self._seed) * 0.05 * (1 - move)
	local tip = math.cos(cycle) * 0.055 * move

	local drop = 0.05 + 0.12 * move + 0.92 * crouch + 0.1 * sprint
	local bob = math.cos(cycle * 2) * 0.06 * move * (1 + sprint)
	turn[1] = C(sway, bob - drop, 0) * A(0, math.sin(cycle) * 0.12 * move, tip)
	local twist = -math.sin(cycle) * (0.16 + 0.14 * sprint) * move
	turn[2] = A(-(0.03 + 0.06 * move + 0.36 * sprint + 0.55 * crouch) + breath * 0.012 - p.lean, twist, -tip * 1.7 - sway * 0.5)
	-- The head stays level and turns a little by itself, listening.
	turn[3] = A(0.05 * move + 0.28 * sprint + 0.42 * crouch, -twist * 0.8 + math.sin(p.clock * 0.7 + self._seed) * 0.22 * (1 - move), breath * 0.03)

	local swing = (0.42 + 0.55 * sprint - 0.2 * crouch) * move
	local bend = 0.16 + 0.95 * sprint + 0.85 * crouch
	for side = 0, 1 do
		local sign = if side == 0 then -1 else 1
		local pitch = sign * math.cos(cycle) * swing + 0.4 * crouch
		turn[4 + side * 2] = A(pitch, 0, sign * (0.09 + 0.02 * breath + 0.1 * crouch))
		turn[5 + side * 2] = A(bend + math.max(0, pitch) * 0.4, 0, -sign * 0.05)
	end

	local leg = Rig.Leg.Person
	local hip = leg[3] - drop + bob
	local reach = (0.92 + 0.5 * sprint - 0.2 * crouch) * move
	local lift = 0.3 + 0.55 * sprint
	for side = 0, 1 do
		local forward, up = foot(p.phase + side * 0.5, reach, lift * move)
		local rest = (if side == 0 then 0.1 else -0.12) * (1 - move) + crouch * 0.25 * (1 - move) * (if side == 0 then 1.4 else -1)
		local thigh, knee = Rig.SolveLeg(leg[1], leg[2], forward + rest, hip - up)
		turn[8 + side * 2] = A(thigh, 0, (if side == 0 then -1 else 1) * (0.03 + 0.12 * crouch))
		turn[9 + side * 2] = A(knee, 0, 0)
	end

	-- Something is standing over you. Both hands over your mouth, shoulders up, and not quite still.
	p.fear += ((self.Fear or 0) * (1 - move) - p.fear) * (if dt <= 0 then 1 else 1 - math.exp(-dt * 6))
	local fear = p.fear
	if fear > 0.01 then
		local shiver = math.sin(p.clock * 37 + self._seed) * 0.011 * fear
		turn[2] *= A(-0.16 * fear + shiver, shiver, 0)
		turn[3] *= A(-0.14 * fear, shiver * 2, 0)
		for side = 0, 1 do
			local sign = if side == 0 then -1 else 1
			turn[4 + side * 2] = turn[4 + side * 2]:Lerp(A(0.62, 0, -sign * 0.1), fear)
			turn[5 + side * 2] = turn[5 + side * 2]:Lerp(A(2.5 + shiver * 2, 0, -sign * 0.42), fear)
		end
	end

	local act = self._act
	if act then
		self._actTime += dt
		local t = self._actTime / ACT_TIME[act]
		if t >= 1 then
			self._act = nil
		else
			local weight = smooth(t * 7) * smooth((1 - t) * 3.2)
			if act == "Strike" then
				local cut = smooth((t - 0.16) / 0.2)
				turn[6] = turn[6]:Lerp(A(2.7 - 2.3 * cut, 0, 0.5 - 1.1 * cut), weight)
				turn[7] = turn[7]:Lerp(A(1.2 - 1.05 * cut, 0, 0), weight)
				turn[2] *= A(-0.22 * cut * weight, (-0.55 + 1.25 * cut) * weight, 0)
			elseif act == "Clap" then
				local meet = smooth((t - 0.08) / 0.2)
				local apart = 0.95 - 1.42 * meet
				turn[4] = turn[4]:Lerp(A(1.35, 0, 0) * A(0, 0, -apart), weight)
				turn[6] = turn[6]:Lerp(A(1.35, 0, 0) * A(0, 0, apart), weight)
				turn[5] = turn[5]:Lerp(A(0.35, 0, 0), weight)
				turn[7] = turn[7]:Lerp(A(0.35, 0, 0), weight)
			else
				local fling = smooth((t - 0.22) / 0.2)
				turn[6] = turn[6]:Lerp(A(3.1 - 1.9 * fling, 0, 0.35), weight)
				turn[7] = turn[7]:Lerp(A(1.7 - 1.6 * fling, 0, 0), weight)
				turn[2] *= A((0.2 - 0.45 * fling) * weight, (-0.5 + 1.0 * fling) * weight, 0)
			end
		end
	end
end

local LATE = 0.13

-- Its head does not sweep. It is pointed one way, and then it is pointed another.
local function glance(clock: number): number
	local at = clock * 0.62
	local index = math.floor(at)
	return (odd(index) + (odd(index + 1) - odd(index)) * smooth((at - index) * 7) - 0.5) * 2
end

--[[
	1 pelvis, 2 chest, 3 neck, 4 head, 5-8 arms, 9-12 legs, 13 14 hands, 15-18 coat tails, then the petals in pairs.
	Knees and elbows run behind the beat, so its limbs arrive late. `Held` stops it in the middle of a stride, like a photograph;
	the horn goes on living. What it is doing (Rig:Express) shows in the horn and in how far it bends down.
]]
local function poseListener(self, speed: number, stance: number, dt: number)
	local p, turn = self._p, self._turn
	local function towards(value: number, goal: number, rate: number): number
		return value + (goal - value) * (if dt <= 0 then 1 else 1 - math.exp(-dt * rate))
	end
	p.clock += dt
	if not self.Held or dt <= 0 then
		p.phase = (p.phase + speed * dt / (2 * Config.Listener.Stride)) % 1
		p.move = towards(p.move, math.clamp(speed / 5, 0, 1), 7)
		p.sprint = towards(p.sprint, math.clamp((speed - 11) / 6, 0, 1), 7)
		p.crouch = towards(p.crouch, if stance == STANCE.Crouch then 1 else 0, 7)
	end
	p.snap = math.max(0, p.snap - dt * 3.4)
	p.howl = math.max(0, p.howl - dt * 0.75)
	p.peer = towards(p.peer, if self.Peering then 1 else 0, if self.Peering then 2.2 else 6)
	p.bow = towards(p.bow, if self.Bowing then 1 else 0, if self.Bowing then 2.6 else 6)
	local clock = p.clock + self._seed
	local howl = math.min(1, p.howl * 1.8)
	local goal = 0.28 + 0.05 * math.sin(clock * 1.3) + 0.12 * p.move + 0.34 * p.sprint
	if self.Intent then
		goal = 0.06 -- a bud, pointed at you
	end
	goal = math.max(goal, 0.8 * p.bow, 1.05 * howl, 0.62 * p.peer ^ 4) -- at a cupboard it is a bud until it is level with you
	p.open = towards(p.open, goal, if goal > p.open then 9 else 3.5)
	local move, sprint, bow = p.move, p.sprint, p.bow
	local cycle = p.phase * TAU
	local late = (p.phase - LATE) * TAU
	local breath = math.sin(clock * 1.15) * (1 - move)
	local shake = howl * 0.05

	local drop = 0.25 + 0.3 * move + 0.4 * sprint + 2 * p.crouch + 0.2 * bow + 2.35 * p.peer
	local bob = math.cos(cycle * 2) * 0.16 * move
	turn[1] = C(math.sin(cycle) * 0.12 * move, bob - drop, 0) * A(0, math.sin(cycle) * 0.2 * move, math.sin(cycle) * 0.05 * move)
	-- It throws its chest back to scream, and folds in half to look at you.
	local hunch = 0.4 + 0.2 * move + 0.35 * sprint + 0.3 * bow - 0.34 * howl * (1 - bow) + 0.02 * breath
	turn[2] = A(-hunch, -math.sin(late) * 0.24 * move, math.sin(clock * 0.9) * 0.04)
	local crane = -0.18 + 0.2 * sprint - 0.12 * bow
	turn[3] = A(crane, 0, math.sin(clock * 0.6) * 0.1)
	-- The horn is carried level whatever the body does. Standing still, it searches. Over you, it looks down.
	local scan = glance(clock) * 0.85 * (1 - 0.75 * move) * (1 - bow) * (1 - 0.85 * p.peer)
	local cock = (glance(clock * 0.7 + 9) * 0.34 + (if self.Intent then 0.3 else 0)) * (1 - 0.5 * move)
	local level = hunch - crane - 0.72 * bow + 0.3 * howl * (1 - bow)
	turn[4] = A(level + math.sin(clock * 53) * shake, scan + math.sin(clock * 47) * shake, cock + breath * 0.03)

	for side = 0, 1 do
		local sign = if side == 0 then -1 else 1
		-- Bent over somebody, it puts an arm down on either side of them.
		turn[5 + side * 2] = A(sign * math.cos(cycle) * 0.38 * move + hunch * 0.85 + 0.5 * sprint + 0.42 * bow - 0.5 * howl * (1 - bow), 0, sign * (0.12 + 0.3 * bow + 0.4 * howl))
		turn[6 + side * 2] = A(0.32 + (0.12 + sign * math.cos(late) * 0.42) * move + 0.45 * sprint + 0.3 * bow, 0, -sign * (0.08 + 0.3 * bow))
		if p.peer > 0.01 then -- a hand on either side of the door
			turn[5 + side * 2] = turn[5 + side * 2]:Lerp(A(hunch + 0.95, 0, sign * 0.42), p.peer)
			turn[6 + side * 2] = turn[6 + side * 2]:Lerp(A(0.95, 0, -sign * 0.5), p.peer)
		end
		turn[13 + side] = A(0.18 + 0.1 * math.sin(clock * 1.7 + side * 2) - 0.5 * howl + 0.25 * bow, sign * 1.1, 0)
	end
	local leg = Rig.Leg.Listener
	local hip = leg[3] - drop + bob
	for side = 0, 1 do
		local forward, up = foot(p.phase + side * 0.5, 1.75 * move + 0.4 * sprint, (1.1 + 0.5 * sprint) * move)
		local rest = (if side == 0 then 0.35 else -0.4) * (1 - move)
		local thigh, knee = Rig.SolveLeg(leg[1], leg[2], forward + rest, hip - up)
		turn[9 + side * 2] = A(thigh, 0, (if side == 0 then -1 else 1) * 0.06)
		turn[10 + side * 2] = A(knee, 0, 0)
	end
	for index = 1, 4 do
		local sign = if index % 2 == 1 then -1 else 1
		local swing = math.sin(late * 2 + index * 1.3) * 0.12 * move + math.sin(clock * 0.8 + index) * 0.025
		local back = -(0.1 + 0.34 * move + 0.5 * sprint)
		turn[14 + index] = A((if index <= 2 then back else back * 0.55) + swing, 0, sign * ((if index <= 2 then 0.06 else 0.13) + swing * 0.4))
	end
	-- Two very large hands, brought together once.
	p.clap = math.max(0, p.clap - dt / 1.1)
	if p.clap > 0 then
		local t = 1 - p.clap
		local weight = smooth(t * 9) * smooth(p.clap * 4)
		local apart = 0.5 - 0.72 * smooth((t - 0.05) / 0.12)
		for side = 0, 1 do
			local sign = if side == 0 then -1 else 1
			turn[5 + side * 2] = turn[5 + side * 2]:Lerp(A(hunch + 1.05, 0, sign * apart), weight)
			turn[6 + side * 2] = turn[6 + side * 2]:Lerp(A(0.3, 0, 0), weight)
			turn[13 + side] = turn[13 + side]:Lerp(A(0, sign * 1.5, 0), weight)
		end
	end
	-- By its feet, from the ceiling. Everything loose falls the other way: arms past its head, the coat over its back.
	if self.Hanging then
		for side = 0, 1 do
			local sign = if side == 0 then -1 else 1
			turn[5 + side * 2] = A(hunch + 2.75 + 0.05 * math.sin(clock * 0.9 + side), 0, sign * 0.2)
			turn[6 + side * 2] = A(0.25, 0, -sign * 0.1)
		end
		for index = 1, 4 do
			local sign = if index % 2 == 1 then -1 else 1
			turn[14 + index] = A(-2.5 + 0.06 * math.sin(clock * 0.7 + index), 0, sign * 0.14)
		end
	end
	local open = p.open + p.snap * 0.32
	for index, petal in self._spec.petals do
		local flutter = math.sin(clock * 2.3 + index * 1.9) * 0.035 + math.sin(clock * 61 + index * 2.6) * shake
		turn[petal.inner] = A(0, 0, petal.angle) * A(0, -(0.12 + 0.68 * open + flutter), 0)
		turn[petal.inner + 1] = A(0, -(0.04 + 0.98 * open + petal.slack * math.min(1, open * 2) + flutter * 1.6), 0)
	end
end

---------------------------------------------------------------- building

local function newPart(class: string, name: string, size: Vector3, glow: boolean, shape: string?): BasePart
	local part = Instance.new(class)
	part.Name = name
	part.Size = size
	part.Material = if glow then Enum.Material.Neon else Enum.Material.SmoothPlastic
	part.Color = if glow then Color3.new() else SKIN
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = not glow
	if shape then
		part.Shape = Enum.PartType[shape]
	end
	part.Massless = true
	part.Anchored = false
	return part
end

-- options: simple (no sigil grains), motors (default true; false makes a picture that only :Pose() can move), parent
function Rig.new(kind: string, colour: number, options)
	options = options or {}
	local spec = SPECS[kind]
	if not spec then
		spec = if kind == "Listener" then listener() else person()
		SPECS[kind] = spec
	end
	local model = Instance.new("Model")
	model.Name = kind
	local root = newPart("Part", "HumanoidRootPart", V(2, 2, 1), false)
	root.Transparency = 1
	root.CanCollide = true
	root.CastShadow = false
	root.Massless = false
	root.Parent = model
	model.PrimaryPart = root

	local self = setmetatable({
		Model = model,
		Root = root,
		Kind = kind,
		Colour = colour,
		Height = spec.height,
		Glow = 1,
		_spec = spec,
		_turn = table.create(#spec.joints, IDENTITY),
		_joint = table.create(#spec.joints, IDENTITY),
		_motors = {},
		_parts = {}, -- moved by BulkMoveTo; [n] belongs to joint _owner[n] at _offset[n]
		_owner = {},
		_seen = {}, -- [n]: the joint that part n is drawn together with, for :Only()
		_offset = {},
		_frames = {},
		_glow = {},
		_marks = {}, -- the lit pieces that carry the wearer's own hue
		_dots = {},
		_seed = math.random() * 40,
		_p = { move = 0, crouch = 0, sprint = 0, phase = 0, clock = 0, speed = 0, lean = 0, fear = 0, open = 0.34, snap = 0, howl = 0, bow = 0, clap = 0, peer = 0 },
		_hair = {}, -- the pieces that change with the colour
		Fear = 0, -- a person: 0 to 1, how close it is
		Held = false, -- the Listener: caught in the middle of a stride
		Hanging = false, -- upside down. The caller turns the frame over, the rig does the rest
		_at = table.create(#spec.joints), -- where each joint sits. The horn's move apart as it grows
		_grown = 1,
		_kinematic = false,
		_level = 0,
	}, Rig)

	local function add(part, owner, offset)
		local index = #self._parts + 1
		self._parts[index] = part
		self._owner[index] = owner
		self._seen[index] = spec.joints[owner].with or owner
		self._offset[index] = offset
		self._frames[index] = IDENTITY
		return index
	end
	local mains = {}
	for index, joint in spec.joints do
		self._at[index] = joint.at
		local main = newPart(if joint.main.wedge then "WedgePart" else "Part", joint.name .. (if joint.side then (if joint.side < 0 then "L" else "R") else ""), joint.main.size, false, joint.main.shape)
		mains[index] = main
		add(main, index, joint.main.cf)
		if options.motors ~= false then
			local motor = Instance.new("Motor6D")
			motor.Name = if joint.name == "Head" then "Neck" else joint.name
			local parent = spec.joints[joint.parent]
			motor.Part0 = if parent then mains[joint.parent] else root
			motor.Part1 = main
			motor.C1 = joint.main.cf:Inverse()
			motor.Parent = main
			self._motors[index] = { motor = motor, base = if parent then parent.main.cf:Inverse() else IDENTITY }
		end
		main.Parent = model
	end
	local function attach(piece, owner)
		local part = newPart(if piece.wedge then "WedgePart" else "Part", if piece.glow then "Line" else "Facet", piece.size, piece.glow == true, piece.shape)
		local index = add(part, owner, piece.cf)
		if piece.glow then
			table.insert(if piece.mark then self._marks else self._glow, part)
		end
		if options.motors ~= false then
			local weld = Instance.new("Weld")
			weld.Part0 = mains[owner]
			weld.Part1 = part
			weld.C0 = spec.joints[owner].main.cf:Inverse() * piece.cf
			weld.Parent = part
			part.Parent = model
			return index, weld
		end
		part.Parent = model
		return index, nil
	end
	for owner, list in spec.pieces do
		for _, piece in list do
			attach(piece, owner)
		end
	end
	if spec.hair then
		for index = 1, HAIR + STRANDS do
			local lock = { cf = IDENTITY, size = V(0.05, 0.05, 0.05), glow = index > HAIR }
			local at, weld = attach(lock, 3)
			self._hair[index] = { index = at, weld = weld }
		end
	end
	if spec.dots > 0 and not options.simple then
		for _ = 1, spec.dots do
			local index, weld = attach({ cf = IDENTITY, size = V(0.06, 0.06, 0.06), glow = true, mark = true }, 2)
			table.insert(self._dots, { index = index, weld = weld })
		end
	end
	if options.motors == false then
		self:_anchor()
	end
	self:SetColour(colour)
	self:Animate(0, STANCE.Still, 0)
	model.Parent = options.parent or workspace
	return self
end

---------------------------------------------------------------- interface

function Rig:SetColour(colour: number)
	self.Colour = colour
	self._ramp = Ramp.Get(colour, 1)
	self._markRamp = Ramp.Mark(colour)
	self._level = 0
	self:SetGlow(self.Glow)
	if #self._hair > 0 then
		self:_comb(HEADS[colour] or HEADS[1])
	end
	-- The wearer's sigil, in grains between the shoulder blades, where the follow camera sees it.
	local entry = Palette.Players[colour] or Palette.Players[1]
	if #self._dots > 0 then
		local points = Chladni.Points(entry.mode[1], entry.mode[2], #self._dots)
		for index, dot in self._dots do
			local point = points[(index - 1) % #points + 1]
			local offset = C(point.X * 0.26, 1.06 + point.Y * 0.26, 0.27)
			self._offset[dot.index] = offset
			if dot.weld then
				dot.weld.C0 = self._spec.joints[2].main.cf:Inverse() * offset
			end
		end
	end
end

function Rig:_comb(style)
	local base = self._spec.joints[3].main.cf:Inverse()
	for slot, lock in self._hair do
		local offset, size, round = C(0, 0.5, 0), V(0.05, 0.05, 0.05), false -- not needed: inside the skull
		if slot <= HAIR then
			local piece = style[slot]
			if piece then
				round = piece[5] == nil
				offset = C(piece[1], piece[2], piece[3]) * A(piece[7] or 0, 0, piece[8] or 0)
				size = V(piece[4], piece[5] or piece[4], piece[6] or piece[4])
			end
		else
			local line = style.lines[slot - HAIR]
			if line then
				local made = strip(line[1], line[2], 0.034)
				offset, size = made.cf, made.size
			end
		end
		local part = self._parts[lock.index]
		part.Shape = if round then Enum.PartType.Ball else Enum.PartType.Block
		part.Size = size
		self._offset[lock.index] = offset
		if lock.weld then
			lock.weld.C0 = base * offset
		end
	end
end

-- 0 is an unlit body, 1 is fully lit. Skips the white-hot end of the ramp unless pushed past 1.
function Rig:SetGlow(glow: number)
	self.Glow = glow
	local level = math.clamp(math.floor(1 + (1 - glow) * (Ramp.Steps - 1) + 0.5), 1, Ramp.Steps)
	if level ~= self._level then
		self._level = level
		local color = self._ramp[level]
		for _, part in self._glow do
			part.Color = color
		end
		for _, part in self._marks do
			part.Color = self._markRamp[level]
		end
	end
end

function Rig:Act(action: string)
	if ACT_TIME[action] and self.Kind == "Body" then
		self._act = action
		self._actTime = 0
	end
end

--[[
	What the Listener is doing, by the name of the sound it made: "Click", "Turn", "Drag", "Breath", "Loom", "Scream", "Answer", "Peer", or
	anything else for a step. Click and Scream are over by themselves; the rest lasts until the next one.
]]
function Rig:Express(name: string?)
	local p = self._p
	if name == "Click" then
		p.snap = 1
	elseif name == "Scream" then
		p.howl = 1
	elseif name == "Answer" then
		p.clap = 1
	end
	if name ~= "Scream" then
		self.Peering = name == "Peer"
		self.Bowing = name == "Loom" or (self.Bowing and name == "Breath") or false
		self.Intent = name == "Turn" or name == "Click"
	end
end

-- He had the horn made larger. scale 1 is how he started. Only for rigs without motors.
function Rig:Grow(scale: number)
	local by = scale / self._grown
	if math.abs(by - 1) < 1e-3 or not self._spec.petals then
		return
	end
	self._grown = scale
	local plate = {}
	for _, petal in self._spec.petals do
		for index = petal.inner, petal.inner + 1 do
			plate[index] = true
			self._at[index] *= by
		end
	end
	for index, owner in self._owner do
		if plate[owner] then
			local part, offset = self._parts[index], self._offset[index]
			part.Size *= by
			self._offset[index] = offset.Rotation + offset.Position * by
		end
	end
end

function Rig:_solve(speed, stance, dt)
	if self.Kind == "Listener" then
		poseListener(self, speed or 0, stance or 0, dt or 0)
	else
		posePerson(self, speed or 0, stance or 0, dt or 0)
	end
end

-- Limbs only, through the motors: for a body that physics moves.
function Rig:Animate(speed: number, stance: number, dt: number)
	self:_solve(speed, stance, dt)
	for index, entry in self._motors do
		entry.motor.C0 = entry.base * (self._turn[index] + self._spec.joints[index].at)
	end
end

function Rig:_anchor()
	self._kinematic = true
	for _, entry in self._motors do
		entry.motor:Destroy()
	end
	table.clear(self._motors)
	for _, part in self._parts do
		part.Anchored = true
		local weld = part:FindFirstChildOfClass("Weld")
		if weld then
			weld:Destroy()
		end
	end
	for _, list in { self._dots, self._hair } do
		for _, entry in list do
			entry.weld = nil
		end
	end
	self.Root.Anchored = true
	self.Root.CanCollide = false
	self.Root.CanQuery = false
	table.insert(self._parts, self.Root) -- last, so facet indexes stay as they are
	self._frames[#self._parts] = IDENTITY
end

-- From the next :Pose() on, draws only these joints: { [joint index] = true }, or nil for all of it.
function Rig:Only(joints)
	self._only = joints
end

-- Places the whole body: `frame` is the root centre, facing its look vector.
function Rig:Pose(frame: CFrame, stance: number, speed: number, dt: number)
	if not self._kinematic then
		self:_anchor()
	end
	self:_solve(speed, stance, dt)
	self.Frame = frame
	self._still = nil
	local joints, world, turn = self._spec.joints, self._joint, self._turn
	for index, joint in joints do
		local parent = if joint.parent == 0 then frame else world[joint.parent]
		world[index] = parent * (turn[index] + self._at[index])
	end
	local frames, owner, seen, offset, only = self._frames, self._owner, self._seen, self._offset, self._only
	for index = 1, #owner do
		frames[index] = if only and not only[seen[index]] then PARK else world[owner[index]] * offset[index]
	end
	frames[#owner + 1] = frame
	workspace:BulkMoveTo(self._parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
end

--[[
	Takes a posed body apart. u runs from 0 to 1. Even slices slide left, odd slices right, and everything rises
	like dust from a slapped curtain, feet first.
]]
function Rig:Dissolve(u: number)
	if not self.Frame then
		return
	end
	local still = self._still
	if not still then
		still = table.clone(self._frames)
		self._still = still
	end
	local frames = self._frames
	local base = self.Frame.Position.Y - Config.Body.RootHeight
	local right = self.Frame.RightVector
	for index = 1, #self._owner do
		local rest = still[index]
		local height = math.clamp((rest.Position.Y - base) / self.Height, 0, 1)
		local t = math.clamp((u - height * 0.35) / 0.65, 0, 1)
		local slide = (if math.floor(height * 9) % 2 == 0 then 1 else -1) * t * (0.35 + 0.5 * height)
		frames[index] = rest + right * slide + V(0, t * t * (1.1 + (index % 5) * 0.35), 0)
	end
	workspace:BulkMoveTo(self._parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
end

function Rig:SetVisible(on: boolean)
	if self.Hidden ~= not on then
		self.Hidden = not on
		for index, part in self._parts do
			if part ~= self.Root then
				part.LocalTransparencyModifier = if on then 0 else 1
			end
		end
	end
end

function Rig:Park()
	if self._kinematic then
		for index = 1, #self._parts do
			self._frames[index] = PARK
		end
		workspace:BulkMoveTo(self._parts, self._frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
	self.Frame = nil
end

-- For pictures: begins somewhere in the stride, with the feet alternating between calls.
function Rig:SetPhase(phase: number)
	self._p.phase = phase % 1
end

function Rig:Destroy()
	self.Model:Destroy()
	table.clear(self._parts)
	table.clear(self._glow)
	table.clear(self._marks)
	table.clear(self._motors)
	table.clear(self._hair)
end

return Rig
