--!nonstrict
-- A body coming apart into sand. Grains are anchored and moved by hand, so a death costs no physics.
local Crumble = {}

local GRAIN = Vector3.new(0.17, 0.17, 0.17)
local LIFE = 1.7
local GRAVITY = 30

local running = {}

-- `parts` are copied, not touched. `color` tints the sand and `floorY` is where it lands.
function Crumble.Burst(parts: { BasePart }, color: Color3, floorY: number, count: number, parent: Instance)
	local volume, volumes = 0, {}
	local top = floorY + 0.1
	for index, part in parts do
		local size = part.Size
		volumes[index] = size.X * size.Y * size.Z
		volume += volumes[index]
		top = math.max(top, part.Position.Y)
	end
	if volume <= 0 then
		return
	end
	local rng = Random.new()
	local burst = { parts = {}, cframes = {}, grains = {}, clock = 0, floorY = floorY + GRAIN.Y / 2 }
	local folder = Instance.new("Folder")
	folder.Name = "Sand"
	burst.folder = folder
	for index, source in parts do
		local share = math.max(1, math.floor(count * volumes[index] / volume + 0.5))
		for _ = 1, share do
			local half = source.Size / 2
			local offset = Vector3.new(rng:NextNumber(-half.X, half.X), rng:NextNumber(-half.Y, half.Y), rng:NextNumber(-half.Z, half.Z))
			local at = source.CFrame * offset
			local grain = Instance.new("Part")
			grain.Anchored = true
			grain.CanCollide = false
			grain.CanQuery = false
			grain.CanTouch = false
			grain.CastShadow = false
			grain.Material = Enum.Material.Neon
			grain.Color = color:Lerp(Color3.new(), rng:NextNumber(0.12, 0.6))
			grain.Size = GRAIN * rng:NextNumber(0.6, 1.3)
			grain.CFrame = CFrame.new(at)
			grain.Parent = folder
			table.insert(burst.parts, grain)
			table.insert(burst.cframes, grain.CFrame)
			table.insert(burst.grains, {
				p = at,
				v = Vector3.new(rng:NextNumber(-2.2, 2.2), rng:NextNumber(-0.5, 2.5), rng:NextNumber(-2.2, 2.2)),
				-- The head goes first, then the rest follows it down.
				delay = (top - at.Y) * 0.09 + rng:NextNumber(0, 0.12),
			})
		end
	end
	folder.Parent = parent
	table.insert(running, burst)
end

function Crumble.Step(dt: number)
	for index = #running, 1, -1 do
		local burst = running[index]
		burst.clock += dt
		if burst.clock > LIFE then
			burst.folder:Destroy()
			table.remove(running, index)
			continue
		end
		local sink = math.max(0, burst.clock - LIFE + 0.45) * 0.5 -- the pile sinks away at the end
		for at, grain in burst.grains do
			if burst.clock > grain.delay then
				grain.v -= Vector3.new(0, GRAVITY * dt, 0)
				grain.p += grain.v * dt
				if grain.p.Y < burst.floorY then
					grain.p = Vector3.new(grain.p.X, burst.floorY, grain.p.Z)
					grain.v = Vector3.new(grain.v.X * 0.5, math.abs(grain.v.Y) * 0.18, grain.v.Z * 0.5)
				end
			end
			burst.cframes[at] = CFrame.new(grain.p - Vector3.new(0, sink, 0))
		end
		workspace:BulkMoveTo(burst.parts, burst.cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

function Crumble.Clear()
	for _, burst in running do
		burst.folder:Destroy()
	end
	table.clear(running)
end

return Crumble
