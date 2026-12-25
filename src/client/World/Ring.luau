--!nonstrict
-- A thin circle drawn with Beams. Each beam is one cubic bezier arc between two attachments.
local Ring = {}
Ring.__index = Ring

local PARK = CFrame.new(0, 6000, 0)
local UP = Vector3.yAxis
-- The ribbon leans outwards like the crest of a wave, so it reads from above and at floor level alike.
local CREST = math.rad(38)

Ring.Park = PARK

-- A sound on boards is never one clean line. Every arc gets one of these, made once, so a broken line costs nothing per frame.
local function skips(seed: number): NumberSequence
	local rng = Random.new(seed)
	local keys = {}
	for index = 0, 17 do
		local gap = rng:NextNumber()
		table.insert(keys, NumberSequenceKeypoint.new(index / 17, if gap > 0.8 then rng:NextNumber(0.75, 1) else gap * 0.4))
	end
	return NumberSequence.new(keys)
end
local SKIPS = { skips(3), skips(11), skips(29), skips(41), skips(57) }

-- Handle length, as a fraction of the radius, that makes `count` bezier arcs form a circle. 0.5523 for four.
function Ring.Kappa(count: number): number
	return 4 / 3 * math.tan(math.pi / (2 * count))
end

-- A beam leaves its attachment along +X (the tangent) and spreads its width along Y (outwards).
function Ring.Frame(angle: number, tilt: number): CFrame
	local radial = Vector3.new(math.cos(angle), 0, math.sin(angle))
	local tangent = Vector3.new(-math.sin(angle), 0, math.cos(angle))
	return CFrame.fromMatrix(Vector3.zero, tangent, radial * math.cos(tilt) + UP * math.sin(tilt))
end

-- options: count (arcs), jagged (straight chords with alternating radii), tilt
function Ring.new(parent: Instance, options)
	options = options or {}
	local count = options.count or 4
	local host = Instance.new("Part")
	host.Name = "Ring"
	host.Size = Vector3.new(0.05, 0.05, 0.05)
	host.Transparency = 1
	host.Anchored = true
	host.CanCollide = false
	host.CanQuery = false
	host.CanTouch = false
	host.CastShadow = false
	host.CFrame = PARK
	local self = setmetatable({
		Host = host,
		Count = count,
		Radius = 0,
		_kappa = if options.jagged then 0 else Ring.Kappa(count),
		_jagged = options.jagged or false,
		_attachments = table.create(count),
		_beams = table.create(count),
		_directions = table.create(count),
		_bright = -1,
		_width = -1,
	}, Ring)
	for index = 1, count do
		local angle = (index - 1) / count * 2 * math.pi
		local attachment = Instance.new("Attachment")
		attachment.CFrame = Ring.Frame(angle, options.tilt or CREST)
		attachment.Parent = host
		self._attachments[index] = attachment
		self._directions[index] = Vector3.new(math.cos(angle), 0, math.sin(angle))
	end
	for index = 1, count do
		local beam = Instance.new("Beam")
		beam.Attachment0 = self._attachments[index]
		beam.Attachment1 = self._attachments[index % count + 1]
		beam.FaceCamera = false
		-- Fully additive, so Brightness alone fades it out and the skips never have to be rebuilt.
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.Transparency = SKIPS[index % #SKIPS + 1]
		beam.Segments = if options.jagged then 1 else (options.segments or 18)
		beam.CurveSize0 = 0
		beam.CurveSize1 = 0
		beam.Enabled = false
		beam.Parent = host
		self._beams[index] = beam
	end
	host.Parent = parent
	return self
end

-- `arcs`: how many arcs to show, starting from the facing direction. nil shows the whole circle.
function Ring:Place(position: Vector3, yaw: number, color: ColorSequence, arcs: number?)
	-- Two arcs span half a circle, so the extra quarter turn centres them on the facing direction.
	self.Host.CFrame = CFrame.new(position) * CFrame.Angles(0, yaw + math.pi, 0)
	for index, beam in self._beams do
		beam.Color = color
		beam.Enabled = arcs == nil or index <= arcs
	end
	self._bright = -1
	self._width = -1
end

function Ring:Set(radius: number, wobble: number, phase: number)
	self.Radius = radius
	local directions = self._directions
	local jagged = self._jagged
	for index, attachment in self._attachments do
		local bend = if jagged
			then (if index % 2 == 0 then wobble else -wobble) * (0.6 + 0.4 * math.sin(phase * 3 + index * 1.9))
			else wobble * math.sin(phase + index * 2.4)
		attachment.Position = directions[index] * (radius * (1 + bend))
	end
	if not jagged then
		local handle = self._kappa * radius
		for _, beam in self._beams do
			beam.CurveSize0 = handle
			beam.CurveSize1 = handle
		end
	end
end

-- Writes only when the change could be seen.
function Ring:SetLook(brightness: number, width: number)
	if math.abs(brightness - self._bright) > 0.03 then
		self._bright = brightness
		for _, beam in self._beams do
			beam.Brightness = brightness
		end
	end
	if math.abs(width - self._width) > 0.025 then
		self._width = width
		for _, beam in self._beams do
			beam.Width0 = width
			beam.Width1 = width
		end
	end
end

function Ring:Hide()
	for _, beam in self._beams do
		beam.Enabled = false
	end
	self.Host.CFrame = PARK
end

function Ring:Destroy()
	self.Host:Destroy()
end

return Ring
