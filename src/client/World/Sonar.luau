--!nonstrict
--[[
	What a sound shows you. Rays leave the noise in every direction, and wherever one lands a short dash lies on the surface,
	across the way the wave was going. Dashes light as the front reaches them and go out behind it, so the shape of a room
	passes over you once and is gone. A few small lights run outwards on the same front and die against the first wall.
	Everything is pooled. Nothing here knows about walls a sound could not have reached.
]]
local Ramp = require(script.Parent.Ramp)

local Sonar = {}

local PARK = CFrame.new(0, 6000, 0)
local LAST = Ramp.Steps
local GOLDEN = 2.39996
local UP = Vector3.yAxis
local EAR = Vector3.new(0, 1.7, 0) -- the rays start a little above the floor the noise was made on

local folder
local dashes, runners = {}, {}
local nextDash = 1
local live = 0
local clock = 0
local soft = false
local rng = Random.new(5)
local moveParts, moveFrames, moveCount = {}, {}, 0

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Include
Sonar.Targets = {} -- [name] = the folder of solid things that belongs to it

function Sonar.SetTarget(name: string, target: Instance?)
	Sonar.Targets[name] = target
	local list = {}
	for _, entry in Sonar.Targets do
		table.insert(list, entry)
	end
	params.FilterDescendantsInstances = list
end

local function move(part, frame)
	moveCount += 1
	moveParts[moveCount], moveFrames[moveCount] = part, frame
end

local function flush()
	if moveCount > 0 then
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
		table.clear(moveParts)
		table.clear(moveFrames)
		moveCount = 0
	end
end

local function newDash()
	local part = Instance.new("Part")
	part.Name = "Dash"
	part.Size = Vector3.new(0.04, 0.02, 0.3)
	part.Material = Enum.Material.Neon
	part.Color = Color3.new()
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = PARK
	part.Parent = folder
	return { part = part, live = false, born = 0, life = 1, first = 1, level = 0, ramp = nil, frame = PARK, lit = false }
end

function Sonar.Resize(parent: Instance, host: Instance, tier)
	Sonar.Clear()
	folder = parent
	while #dashes < tier.dashes do
		table.insert(dashes, newDash())
	end
	while #dashes > tier.dashes do
		table.remove(dashes).part:Destroy()
	end
	while #runners < tier.runners do
		local attachment = Instance.new("Attachment")
		local bulb = Instance.new("PointLight")
		bulb.Enabled = false
		bulb.Shadows = false
		bulb.Parent = attachment
		attachment.Parent = host
		table.insert(runners, { attachment = attachment, light = bulb, live = false, now = 0 })
	end
	while #runners > tier.runners do
		table.remove(runners).attachment:Destroy()
	end
	nextDash = 1
end

function Sonar.SetSoft(on: boolean)
	soft = on
end

local function retire(dash)
	dash.live, dash.lit = false, false
	live -= 1
	move(dash.part, PARK)
end

local function lay(position: Vector3, normal: Vector3, heading: Vector3, distance: number, spec)
	local dash = dashes[nextDash]
	if not dash then
		return
	end
	nextDash = nextDash % #dashes + 1
	if dash.live then
		retire(dash)
	end
	-- Along the front: at right angles to the way the sound was travelling, flat on the surface.
	local across = normal:Cross(heading)
	across = if across.Magnitude > 0.05 then across.Unit else (if math.abs(normal.Y) > 0.9 then Vector3.xAxis else UP)
	dash.frame = CFrame.lookAlong(position + normal * 0.02, across, normal)
	local far = distance / spec.radius
	dash.live, dash.lit = true, false
	dash.born = clock + distance / spec.speed
	dash.life = spec.life * (1 - 0.35 * far)
	dash.first = 1 + math.floor((1 - spec.reveal * (1 - 0.5 * far)) * 7)
	dash.level = 0
	dash.ramp = spec.ramp
	-- Dashes stand further apart the further they went, so they grow to keep the front in one piece.
	dash.length = math.clamp(distance * rng:NextNumber(0.018, 0.05), 0.08, 0.9)
	dash.width = rng:NextNumber(0.022, 0.045) * (1 + far * 0.9)
	live += 1
end

local function run(origin: Vector3, heading: Vector3, reach: number, spec)
	local best
	for _, slot in runners do
		if not slot.live then
			best = slot
			break
		elseif not best or slot.now < best.now then
			best = slot
		end
	end
	if not best or (best.live and best.now > spec.light) then
		return
	end
	best.live = true
	best.born = clock
	best.origin, best.heading, best.reach = origin, heading, reach
	best.spec = spec
	best.now = spec.light
	best.light.Color = spec.tint
	best.light.Enabled = true
end

--[[
	origin: floor level. spec: { radius, speed, count (dashes), runners, reveal 0-1, life, light, ramp, tint }.
	Returns how many rays found something.
]]
function Sonar.Cast(origin: Vector3, spec): number
	if next(Sonar.Targets) == nil then
		return 0
	end
	local from = origin + EAR
	local eye = workspace.CurrentCamera.CFrame.Position
	local turn = rng:NextNumber(0, 6.28)
	local count = math.min(spec.count, #dashes)
	local hits = 0
	for index = 1, count do
		-- Evenly spread, but flattened: a room is mostly beside you, not above you.
		local lift = (1 - 2 * (index - 0.5) / count)
		lift = lift * math.abs(lift) * 0.82 + 0.04
		local flat = math.sqrt(math.max(0, 1 - lift * lift))
		local angle = turn + index * GOLDEN
		local heading = Vector3.new(math.cos(angle) * flat, lift, math.sin(angle) * flat)
		local hit = workspace:Raycast(from, heading * spec.radius, params)
		-- One that lands beside your eye is a plank across the screen, not part of a wall.
		if hit and (hit.Position - eye).Magnitude > 5 then
			hits += 1
			lay(hit.Position, hit.Normal, heading, hit.Distance, spec)
		end
	end
	for index = 1, spec.runners do
		local angle = turn + (index - 1) / spec.runners * 2 * math.pi
		local heading = Vector3.new(math.cos(angle), 0.05, math.sin(angle)).Unit
		local hit = workspace:Raycast(from, heading * spec.radius, params)
		run(from, heading, if hit then math.max(0.5, hit.Distance - 1.4) else spec.radius, spec)
	end
	return hits
end

local HOLD = 0.32 -- seconds a runner takes to die against what stopped it

function Sonar.Step(dt: number)
	clock += dt
	if live > 0 then
		for _, dash in dashes do
			if dash.live and clock >= dash.born then
				local level = dash.first + math.floor((clock - dash.born) / dash.life * (LAST - dash.first))
				if level >= LAST then
					retire(dash)
				else
					if not dash.lit then
						dash.lit = true
						dash.part.Size = Vector3.new(dash.width, 0.02, dash.length)
						move(dash.part, dash.frame)
					end
					if level ~= dash.level then
						dash.level = level
						dash.part.Color = dash.ramp[level]
					end
				end
			end
		end
	end
	flush()
	for _, slot in runners do
		if slot.live then
			local spec = slot.spec
			local age = clock - slot.born
			local travelled = age * spec.speed
			local far = math.min(travelled, slot.reach)
			local over = math.max(0, travelled - slot.reach) / spec.speed
			local fade = (1 - 0.6 * far / spec.radius) * math.max(0, 1 - over / HOLD) ^ 2
			slot.now = spec.light * fade * (if soft then 0.4 else 1)
			if over >= HOLD then
				slot.live = false
				slot.now = 0
				slot.light.Enabled = false
			else
				slot.attachment.Position = slot.origin + slot.heading * far
				slot.light.Range = math.clamp(6 + far * 0.4, 6, 20)
				slot.light.Brightness = slot.now
			end
		end
	end
end

function Sonar.Clear()
	for _, dash in dashes do
		if dash.live then
			retire(dash)
		end
	end
	flush()
	for _, slot in runners do
		slot.live, slot.now = false, 0
		slot.light.Enabled = false
	end
end

function Sonar.Live(): (number, number)
	return live, #dashes
end

return Sonar
