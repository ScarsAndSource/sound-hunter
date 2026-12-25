--!nonstrict
-- Works out which way to throw so the bottle breaks where the crosshair points.
local Aim = {}

-- The unit launch direction from `origin` to `target`, or 45 degrees towards it when it is out of reach.
function Aim.Launch(origin: Vector3, target: Vector3, speed: number, gravity: number): Vector3
	local offset = target - origin
	local flat = Vector3.new(offset.X, 0, offset.Z)
	local distance = flat.Magnitude
	if distance < 0.5 then
		return if offset.Magnitude > 0.01 then offset.Unit else Vector3.new(0, -1, 0)
	end
	local v2 = speed * speed
	local root = v2 * v2 - gravity * (gravity * distance * distance + 2 * offset.Y * v2)
	-- The lower of the two arcs: faster, and it fits under a ceiling.
	local slope = if root >= 0 then (v2 - math.sqrt(root)) / (gravity * distance) else 1
	local direction = flat.Unit
	return Vector3.new(direction.X, slope, direction.Z).Unit
end

-- The server tips every throw upwards by `lift`. This undoes that, so the final launch direction is `launch`.
function Aim.Compensate(launch: Vector3, lift: number): Vector3
	local inner = lift * lift * launch.Y * launch.Y + 1 - lift * lift
	local k = lift * launch.Y + math.sqrt(math.max(inner, 0))
	local direction = launch * k - Vector3.new(0, lift, 0)
	return if direction.Magnitude > 1e-3 then direction.Unit else launch
end

return Aim
