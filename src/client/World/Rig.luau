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
-- An ordinary person, a little underfed. Shoulders, ribs, a waist, hips: enough that a flash across them is somebody.
local function person()
	local joints = {
		{ name = "Pelvis", parent = 0, at = V(0, -0.45, 0), main = { cf = C(0, 0.02, 0) * A(0, 0, 0), size = V(0.56, 0.4, 0.4), shape = "Cylinder" } },
		{ name = "Chest", parent = 1, at = V(0, 0.15, 0), main = { cf = C(0, 0.34, 0) * A(0, 0, math.pi / 2), size = V(0.6, 0.5, 0.46), shape = "Cylinder" } },
		{ name = "Head", parent = 2, at = V(0, 1.66, 0), main = { cf = C(0, 0.56, 0), size = V(0.66, 0.66, 0.66), shape = "Ball" } },
	}
	local pieces = { {}, {}, {} }
	local torso, head = pieces[2], pieces[3]
	table.insert(torso, limb(V(0, 0.92, 0), 0.72, 0.68))
	table.insert(torso, limb(V(0, 1.4, 0), 1.16, 0.36, "x"))
	table.insert(torso, limb(V(0, 1.66, 0), 0.34, 0.24))
	for _, side in { -1, 1 } do
		contour(torso, 0.042, { V(side * 0.14, 1.74, 0.12), V(side * 0.4, 1.6, 0.1), V(side * 0.62, 1.44, 0.04), V(side * 0.4, 0.92, 0.06), V(side * 0.27, 0.36, 0.05), V(side * 0.32, -0.06, 0.04) })
	end
	table.insert(torso, { cf = C(0, 1.08, 0) * A(0, 0, math.pi / 4), size = V(0.17, 0.17, 0.74), glow = true, mark = true })
	-- Jaw, then the line of the skull from ear to ear, set back because that is the side its owner looks at.
	table.insert(head, { cf = C(0, 0.3, -0.09), size = V(0.36, 0.26, 0.42) })
	local skull = {}
	for index = 0, 8 do
		local angle = -0.75 + index / 8 * (math.pi + 1.5)
		table.insert(skull, V(math.cos(angle) * 0.35, 0.57 + math.sin(angle) * 0.36, 0.06))
	end
	contour(head, 0.042, skull)
	for _, side in { -1, 1 } do
		local shoulder = #joints + 1
		table.insert(joints, { name = "Arm", side = side, parent = 2, at = V(side * 0.7, 1.42, 0), main = { cf = C(0, -0.55, 0) * A(0, 0, math.pi / 2), size = V(1.1, 0.25, 0.25), shape = "Cylinder" } })
		table.insert(joints, { name = "Forearm", side = side, parent = shoulder, at = V(0, -1.12, 0), main = { cf = C(0, -0.5, 0) * A(0, 0, math.pi / 2), size = V(1, 0.19, 0.19), shape = "Cylinder" } })
		pieces[shoulder] = { ball(V(0, 0, 0), 0.34), strip(V(side * 0.14, 0, 0), V(side * 0.13, -1.06, 0), 0.036) }
		pieces[shoulder + 1] = {
			ball(V(0, 0, 0), 0.23),
			{ cf = C(0, -1.2, -0.02), size = V(0.1, 0.36, 0.2) }, -- a hand, half closed
			strip(V(side * 0.11, -0.04, 0), V(side * 0.09, -1.02, 0), 0.034),
			strip(V(side * 0.08, -1.04, 0), V(side * 0.03, -1.38, -0.05), 0.034),
		}
	end
	for _, side in { -1, 1 } do
		local hip = #joints + 1
		table.insert(joints, { name = "Thigh", side = side, parent = 1, at = V(side * 0.23, 0, 0), main = { cf = C(0, -0.62, 0) * A(0, 0, math.pi / 2), size = V(1.24, 0.35, 0.35), shape = "Cylinder" } })
		table.insert(joints, { name = "Shin", side = side, parent = hip, at = V(0, -1.3, 0), main = { cf = C(0, -0.56, 0) * A(0, 0, math.pi / 2), size = V(1.12, 0.25, 0.25), shape = "Cylinder" } })
		pieces[hip] = { strip(V(side * 0.18, 0, 0), V(side * 0.15, -1.24, 0), 0.038) }
		pieces[hip + 1] = {
			ball(V(0, 0, 0), 0.29),
			{ cf = C(0, -1.16, -0.16), size = V(0.24, 0.16, 0.66) }, -- a shoe
			strip(V(side * 0.14, -0.04, 0), V(side * 0.12, -1.1, 0), 0.036),
			strip(V(side * 0.12, -1.19, 0.16), V(side * 0.1, -1.19, -0.48), 0.036),
		}
	end
	return { joints = joints, pieces = pieces, height = 5.4, dots = 9 }
end

local function listener()
	local joints = {
		{ name = "Pelvis", parent = 0, at = V(0, 1.9, 0), main = { cf = C(0, 0, 0), size = V(0.6, 0.34, 0.34) } },
		{ name = "Chest", parent = 1, at = V(0, 0.1, 0), main = { cf = C(0, 0.8, 0), size = V(0.2, 1.7, 0.42) } },
		{ name = "Neck", parent = 2, at = V(0, 1.6, 0), main = { cf = C(0, 0.55, 0), size = V(0.15, 1.15, 0.17) } },
		{ name = "Head", parent = 3, at = V(0, 1.1, 0), main = { cf = C(0, 0, 0.12), size = V(0.34, 0.34, 0.5) } },
	}
	local pieces = { {}, {}, {}, {} }
	pieces[2] = {
		flank(1, 0.72, 1.65, 0.46),
		flank(-1, 0.72, 1.65, 0.46),
		strip(V(-0.74, 1.68, 0), V(0.74, 1.68, 0), 0.07),
		strip(V(-0.74, 1.66, 0), V(-0.05, 0.03, 0), 0.055),
		strip(V(0.74, 1.66, 0), V(0.05, 0.03, 0), 0.055),
	}
	-- Two more ears have grown out of its back.
	horn(pieces[2], C(-0.5, 1.45, 0.25) * A(0.7, 2.5, 0), 0.06, 0.42, 0.7, 5, false, 0.045)
	horn(pieces[2], C(0.42, 0.95, 0.25) * A(-0.1, -2.7, 0), 0.05, 0.3, 0.5, 5, false, 0.04)
	pieces[3] = { strip(V(0, 0, 0.1), V(0, 1.1, 0.1), 0.045) }
	horn(pieces[4], C(0, 0, -0.1), 0.16, 1.18, 1.35, 8, true, 0.075)
	table.insert(pieces[4], { cf = C(0, 0, -0.16), size = V(0.13, 0.13, 0.05), glow = true, mark = true })
	for _, side in { -1, 1 } do
		local shoulder = #joints + 1
		table.insert(joints, { name = "Arm", side = side, parent = 2, at = V(side * 0.8, 1.58, 0), main = { cf = C(0, -1.15, 0), size = V(0.17, 2.3, 0.2) } })
		table.insert(joints, { name = "Forearm", side = side, parent = shoulder, at = V(0, -2.3, 0), main = { cf = C(0, -1.3, 0), size = V(0.12, 2.6, 0.14) } })
		pieces[shoulder] = { strip(V(side * 0.1, 0, 0), V(side * 0.1, -2.26, 0), 0.05) }
		pieces[shoulder + 1] = {
			strip(V(side * 0.08, 0, 0), V(side * 0.08, -2.6, 0), 0.05),
			strip(V(0, -2.6, 0), V(-0.16, -3.3, -0.12), 0.045),
			strip(V(0, -2.6, 0), V(0, -3.45, -0.05), 0.045),
			strip(V(0, -2.6, 0), V(0.16, -3.3, -0.12), 0.045),
		}
	end
	for _, side in { -1, 1 } do
		local hip = #joints + 1
		table.insert(joints, { name = "Thigh", side = side, parent = 1, at = V(side * 0.28, 0, 0), main = { cf = C(0, -1.15, 0), size = V(0.2, 2.3, 0.24) } })
		table.insert(joints, { name = "Shin", side = side, parent = hip, at = V(0, -2.3, 0), main = { cf = C(0, -1.32, 0), size = V(0.13, 2.65, 0.16) } })
		pieces[hip] = { strip(V(side * 0.12, -0.05, 0), V(side * 0.12, -2.26, 0), 0.05) }
		pieces[hip + 1] = { strip(V(side * 0.09, 0, 0), V(side * 0.09, -2.65, 0), 0.05) }
	end
	return { joints = joints, pieces = pieces, height = 9, dots = 0 }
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

-- 1 pelvis, 2 chest, 3 neck, 4 head, 5-8 arms, 9-12 legs. Knees and elbows run behind the beat, so its limbs arrive late.
local LATE = 0.13
local FRAME = 1 / 15 -- it moves in stop motion

local function poseListener(self, speed: number, stance: number, dt: number)
	local p, turn = self._p, self._turn
	p.clock += dt
	p.phase = (p.phase + speed * dt / (2 * Config.Listener.Stride)) % 1
	p.hold += dt
	if dt > 0 and p.hold < FRAME then
		return
	end
	local k = if dt <= 0 then 1 else 0.45
	p.hold = 0
	p.move += (math.clamp(speed / 5, 0, 1) - p.move) * k
	p.sprint += (math.clamp((speed - 11) / 6, 0, 1) - p.sprint) * k
	p.crouch += ((if stance == STANCE.Crouch then 1 else 0) - p.crouch) * k
	local move, sprint = p.move, p.sprint
	local cycle = p.phase * TAU
	local late = (p.phase - LATE) * TAU
	local clock = p.clock + self._seed

	local drop = 0.25 + 0.3 * move + 0.4 * sprint + 2 * p.crouch
	local bob = math.cos(cycle * 2) * 0.16 * move
	turn[1] = C(math.sin(cycle) * 0.12 * move, bob - drop, 0) * A(0, math.sin(cycle) * 0.2 * move, math.sin(cycle) * 0.05 * move)
	local hunch = 0.42 + 0.2 * move + 0.35 * sprint
	turn[2] = A(-hunch, -math.sin(late) * 0.24 * move, math.sin(clock * 0.9) * 0.05)
	turn[3] = A(-0.25 + 0.2 * sprint, 0, math.sin(clock * 0.6) * 0.12)
	-- The horn is carried level whatever the body does. Standing still, it searches.
	local scan = math.sin(clock * 0.8) * 0.75 + math.sin(clock * 2.1) * 0.18
	turn[4] = A(hunch + 0.25 - 0.2 * sprint, scan * (1 - 0.75 * move), math.sin(clock * 0.5) * 0.35)

	for side = 0, 1 do
		local sign = if side == 0 then -1 else 1
		turn[5 + side * 2] = A(sign * math.cos(cycle) * 0.38 * move + hunch * 0.8, 0, sign * 0.13)
		turn[6 + side * 2] = A(0.22 + sign * math.cos(late) * 0.5 * move + 0.3 * sprint, 0, -sign * 0.1)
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
		_offset = {},
		_frames = {},
		_glow = {},
		_marks = {}, -- the lit pieces that carry the wearer's own hue
		_dots = {},
		_seed = math.random() * 40,
		_p = { move = 0, crouch = 0, sprint = 0, phase = 0, clock = 0, hold = 1, speed = 0, lean = 0 },
		_kinematic = false,
		_level = 0,
	}, Rig)

	local function add(part, owner, offset)
		local index = #self._parts + 1
		self._parts[index] = part
		self._owner[index] = owner
		self._offset[index] = offset
		self._frames[index] = IDENTITY
		return index
	end
	local mains = {}
	for index, joint in spec.joints do
		local main = newPart("Part", joint.name .. (if joint.side then (if joint.side < 0 then "L" else "R") else ""), joint.main.size, false, joint.main.shape)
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
	-- The wearer's sigil, in grains between the shoulder blades, where the follow camera sees it.
	local entry = Palette.Players[colour] or Palette.Players[1]
	if #self._dots > 0 then
		local points = Chladni.Points(entry.mode[1], entry.mode[2], #self._dots)
		for index, dot in self._dots do
			local point = points[(index - 1) % #points + 1]
			local offset = C(point.X * 0.3, 1.08 + point.Y * 0.3, 0.37)
			self._offset[dot.index] = offset
			if dot.weld then
				dot.weld.C0 = self._spec.joints[2].main.cf:Inverse() * offset
			end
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
	for _, dot in self._dots do
		dot.weld = nil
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
		world[index] = parent * (turn[index] + joint.at)
	end
	local frames, owner, offset, only = self._frames, self._owner, self._offset, self._only
	for index = 1, #owner do
		frames[index] = if only and not only[owner[index]] then PARK else world[owner[index]] * offset[index]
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
	self._p.hold = 1
end

function Rig:Destroy()
	self.Model:Destroy()
	table.clear(self._parts)
	table.clear(self._glow)
	table.clear(self._marks)
	table.clear(self._motors)
end

return Rig
