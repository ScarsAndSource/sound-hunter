--!nonstrict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)
local scripts = Players.LocalPlayer and Players.LocalPlayer:FindFirstChild("PlayerScripts")
local Client = (scripts and scripts:FindFirstChild("Client")) or game:GetService("StarterPlayer").StarterPlayerScripts.Client
local Body = Client.Body
local Aim, Bottle, Digits = require(Body.Aim), require(Body.Bottle), require(Body.Digits)
local Interp, Motion, Sand = require(Body.Interp), require(Body.Motion), require(Body.Sand)

return {
	["facing and yaw agree with the contract"] = function()
		for _, yaw in { 0, 1, -2.5, 3 } do
			expectNear(Motion.YawOf(Motion.Facing(yaw)), yaw, 1e-4)
			expectNear(Motion.Facing(yaw), CFrame.Angles(0, yaw, 0).LookVector, 1e-4)
		end
	end,
	["turning takes the short way round"] = function()
		expectNear(Motion.Turn(3, -3, 0.1), 3.1, 1e-5)
		expectNear(math.abs(Motion.Wrap(Motion.Turn(3, -3, 10) + 3)), 0, 1e-5)
	end,
	["stick forward walks where the camera looks"] = function()
		for _, yaw in { 0, 0.7, -2 } do
			expectNear(Motion.WorldDirection(Vector3.new(0, 0, -1), yaw), Motion.Facing(yaw), 1e-4)
			local right = CFrame.Angles(0, yaw, 0).RightVector
			expectNear(Motion.WorldDirection(Vector3.new(1, 0, 0), yaw), right, 1e-4)
		end
		expectEq(Motion.WorldDirection(Vector3.new(0.05, 0, 0), 1), Vector3.zero)
	end,
	["crouch beats sprint"] = function()
		expectEq(Motion.Stance(true, true, true), 1)
		expectEq(Motion.Stance(true, false, true), 3)
		expectEq(Motion.Stance(true, false, true, true), 1)
		expectEq(Motion.Stance(false, true, true), 0)
	end,
	["a bottle breaks where the crosshair points"] = function()
		local origin = Vector3.new(0, 4.5, 0)
		local up = Vector3.new(0, 1, 0)
		for _, target in { Vector3.new(0, 0, -12), Vector3.new(15, 0, 9), Vector3.new(-24, 0, 4) } do
			local launch = Aim.Launch(origin, target, Config.Bottle.Speed, Config.Bottle.Gravity)
			launch = (launch * Config.Bottle.Speed + up * (Config.Bottle.Gravity / 40)).Unit
			local aim = Aim.Compensate(launch, Config.Bottle.Lift)
			expectNear(aim.Magnitude, 1, 1e-4)
			local at = Bottle.Fly(origin, aim, function(from, step)
				if from.Y + step.Y > 0 then
					return nil
				end
				return { Position = from + step * (from.Y / -step.Y), Normal = up }
			end)
			expectNear(at, target, 1.2)
		end
	end,
	["a bottle always comes down"] = function()
		local at, time = Bottle.Fly(Vector3.zero, Vector3.new(0, 1, 0), function()
			return nil
		end)
		expect(time <= Config.Bottle.MaxTime + 0.06 and at.Y == at.Y)
	end,
	["sand finds the figure"] = function()
		for _, entry in Palette.Players do
			local sand = Sand.new(120, 4)
			sand:SetFigure(entry.mode[1], entry.mode[2])
			for _ = 1, 240 do
				sand:Step(1 / 60)
			end
			sand.Energy = 0.22
			for _ = 1, 90 do
				sand:Step(1 / 60)
			end
			expect(sand:Settled() > 0.6, entry.name .. " settled " .. sand:Settled())
		end
	end,
	["claps, digits and blasts keep every grain finite and bring it home"] = function()
		local sand = Sand.new(150, 4)
		sand:Clap(9, 0, 1)
		local jumped = false
		for _ = 1, 60 do
			sand:Step(1 / 60)
			for index = 1, 150 do
				jumped = jumped or sand.Y[index] > 0.3
			end
		end
		expect(jumped, "the wave moved nothing")
		local rng = Random.new(1)
		local targets = Digits.Points(4, 150, rng)
		for index, point in targets do
			targets[index] = Vector3.new(point.X * 7, 4.4 + point.Y * 7, 0)
		end
		sand:Form(targets)
		for _ = 1, 45 do
			sand:Step(1 / 60)
		end
		local off = 0
		for index = 1, 150 do
			off += (Vector3.new(sand.X[index], sand.Y[index], sand.Z[index]) - targets[index]).Magnitude / 150
		end
		expect(off < 0.6, "digit is off by " .. off)
		sand:Blast(34)
		for _ = 1, 60 do
			sand:Step(1 / 60)
		end
		sand:Release()
		for _ = 1, 200 do
			sand:Step(1 / 60)
		end
		for index = 1, 150 do
			expect(math.abs(sand.X[index]) <= 4.6 and math.abs(sand.Z[index]) <= 4.6 and sand.Y[index] >= 0)
		end
	end,
	["every countdown digit has a shape"] = function()
		for digit = 1, 5 do
			local points = Digits.Points(digit, 180, Random.new(3))
			expectEq(#points, 180)
			for _, point in points do
				expect(math.abs(point.X) < 0.5 and math.abs(point.Y) < 0.6)
			end
		end
		expectEq(#Digits.Points(9, 50, Random.new(3)), 0)
	end,
	["snapshots interpolate, survive reordering and wrap angles"] = function()
		local buffer = Interp.new(0.15)
		local function entry(x, yaw)
			return { { id = 3, pos = Vector3.new(x, 3, 0), yaw = yaw, stance = 2 } }
		end
		buffer:Push(10, entry(0, 6.2))
		buffer:Push(10.2, entry(2, 0.1))
		buffer:Push(10.1, entry(1, 6.28))
		local state = buffer:Sample(10.2)[3] -- shows 10.05
		expectNear(state.pos.X, 0.5, 1e-3)
		expectNear(state.speed, 10, 1e-2)
		expectNear(buffer:Sample(10.3)[3].yaw, Motion.Wrap((6.28 + 0.1 + 2 * math.pi) / 2), 0.02)
		expectNear(buffer:Sample(99)[3].pos.X, 2, 1e-6)
		buffer:Push(10.3, entry(60, 0))
		expectNear(buffer:Sample(10.4)[3].pos.X, 60, 1e-6, "a teleport must not slide")
		buffer:Push(10.4, {})
		expect(buffer:Sample(10.55)[3] == nil)
		buffer:Clear()
		expect(next(buffer:Sample(11)) == nil)
	end,
}
