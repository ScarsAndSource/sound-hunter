--!nonstrict
-- The tutorial's own bottle. Same flight as the server's: 20 steps a second, one bounce, then it breaks.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)

local Bottle = {}

local STEP = 1 / 20
local BOUNCE = 0.42

-- cast(origin, displacement) returns a RaycastResult or nil. Returns where it breaks and after how many seconds.
function Bottle.Fly(origin: Vector3, aim: Vector3, cast): (Vector3, number)
	local direction = aim + Vector3.new(0, Config.Bottle.Lift, 0)
	direction = if direction.Magnitude > 1e-3 then direction.Unit else Vector3.new(0, 1, 0)
	local position, velocity = origin, direction * Config.Bottle.Speed
	local bounced, time = false, 0
	while time < Config.Bottle.MaxTime do
		time += STEP
		velocity -= Vector3.new(0, Config.Bottle.Gravity * STEP, 0)
		local hit = cast(position, velocity * STEP)
		if not hit then
			position += velocity * STEP
			continue
		end
		position = hit.Position + hit.Normal * 0.1
		if hit.Normal.Y > 0.6 or (bounced and hit.Normal.Y > -0.6) then
			break
		end
		bounced = bounced or hit.Normal.Y > -0.6
		velocity = (velocity - hit.Normal * (2 * velocity:Dot(hit.Normal))) * BOUNCE
	end
	return position, time
end

return Bottle
