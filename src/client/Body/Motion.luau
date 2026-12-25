--!nonstrict
-- Small pure helpers for turning, easing and stance. No engine state, so they are easy to test.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)

local Motion = {}

local TAU = 2 * math.pi

-- Wraps an angle to [-pi, pi].
function Motion.Wrap(angle: number): number
	return (angle + math.pi) % TAU - math.pi
end

function Motion.Turn(from: number, to: number, maxStep: number): number
	local difference = Motion.Wrap(to - from)
	return Motion.Wrap(from + math.clamp(difference, -maxStep, maxStep))
end

function Motion.Facing(yaw: number): Vector3
	return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

function Motion.YawOf(direction: Vector3): number
	return math.atan2(-direction.X, -direction.Z)
end

function Motion.Approach(value: number, target: number, step: number): number
	if value < target then
		return math.min(value + step, target)
	end
	return math.max(value - step, target)
end

-- How much of the way to go this frame so that the result does not depend on the frame rate.
function Motion.Blend(rate: number, dt: number): number
	return 1 - math.exp(-rate * dt)
end

-- Turns stick input (X right, Z back) into a flat world direction for a camera yaw.
function Motion.WorldDirection(input: Vector3, yaw: number): Vector3
	local flat = Vector3.new(input.X, 0, input.Z)
	if flat.Magnitude < 0.12 then
		return Vector3.zero
	end
	flat = flat.Unit
	local s, c = math.sin(yaw), math.cos(yaw)
	return Vector3.new(flat.X * c + flat.Z * s, 0, -flat.X * s + flat.Z * c)
end

function Motion.Stance(moving: boolean, crouch: boolean, sprint: boolean, crouchOnly: boolean?): number
	if not moving then
		return Config.Stance.Still
	elseif crouch or crouchOnly then
		return Config.Stance.Crouch
	elseif sprint then
		return Config.Stance.Sprint
	end
	return Config.Stance.Walk
end

return Motion
