--!nonstrict
--[[
	Sand on a vibrating plate. Grains hop where the plate moves and stay where it is still, which is why
	Chladni figures appear. Pure simulation: X and Z are studs from the plate centre, Y is height above it.
]]
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Chladni = require(Shared.Chladni)

local Sand = {}
Sand.__index = Sand

local GRAVITY = 26
local WAVE_SPEED = 15

function Sand.new(count: number, half: number)
	local rng = Random.new()
	local self = setmetatable({
		Count = count,
		Half = half,
		Mode = "Plate", -- Plate | Shape | Blast
		Energy = 1, -- how hard the plate is driven, 0 to 1
		N = 1,
		M = 2,
		X = table.create(count, 0),
		Y = table.create(count, 0),
		Z = table.create(count, 0),
		_vx = table.create(count, 0),
		_vy = table.create(count, 0),
		_vz = table.create(count, 0),
		_tx = table.create(count, 0),
		_ty = table.create(count, 0),
		_tz = table.create(count, 0),
		_waves = {},
		_rng = rng,
	}, Sand)
	for index = 1, count do
		self.X[index] = rng:NextNumber(-half, half)
		self.Z[index] = rng:NextNumber(-half, half)
	end
	return self
end

function Sand:SetFigure(n: number, m: number)
	self.N, self.M = n, m
end

-- A clap somewhere around the plate: grains jump as the wave front passes under them.
function Sand:Clap(x: number, z: number, power: number)
	if #self._waves >= 5 then
		table.remove(self._waves, 1)
	end
	table.insert(self._waves, { x = x, z = z, r = math.max(0, math.sqrt(x * x + z * z) - self.Half * 1.5), power = power })
end

-- Every grain flies to its own target. `targets` is a list of Vector3 in plate space.
function Sand:Form(targets: { Vector3 })
	if #targets == 0 then
		return
	end
	self.Mode = "Shape"
	for index = 1, self.Count do
		local target = targets[(index - 1) % #targets + 1]
		self._tx[index], self._ty[index], self._tz[index] = target.X, target.Y, target.Z
	end
end

-- Lets go. Grains above the plate fall onto it, and scattered ones are poured back from overhead.
function Sand:Release()
	if self.Mode == "Blast" then
		local half, rng = self.Half, self._rng
		for index = 1, self.Count do
			self.X[index], self.Z[index] = rng:NextNumber(-half, half), rng:NextNumber(-half, half)
			self.Y[index] = rng:NextNumber(3, 14)
			self._vx[index], self._vy[index], self._vz[index] = 0, 0, 0
		end
	end
	self.Mode = "Plate"
end

function Sand:Blast(power: number)
	self.Mode = "Blast"
	local rng = self._rng
	for index = 1, self.Count do
		local x, y, z = self.X[index], self.Y[index] - 3, self.Z[index]
		local length = math.max(math.sqrt(x * x + y * y + z * z), 0.4)
		local speed = power * rng:NextNumber(0.5, 1.3)
		self._vx[index] = x / length * speed + rng:NextNumber(-0.2, 0.2) * power
		self._vy[index] = y / length * speed * 0.7 + rng:NextNumber(0, 0.35) * power
		self._vz[index] = z / length * speed + rng:NextNumber(-0.2, 0.2) * power
	end
end

-- Share of grains lying on a still line, 0 to 1.
function Sand:Settled(): number
	local on = 0
	for index = 1, self.Count do
		if math.abs(Chladni.Field(self.N, self.M, self.X[index] / self.Half, self.Z[index] / self.Half)) < 0.15 then
			on += 1
		end
	end
	return on / self.Count
end

function Sand:Step(dt: number)
	if self.Mode == "Shape" then
		self:_shape(dt)
	elseif self.Mode == "Blast" then
		self:_blast(dt)
	else
		self:_plate(dt)
	end
end

function Sand:_shape(dt)
	local rng = self._rng
	local X, Y, Z, vx, vy, vz = self.X, self.Y, self.Z, self._vx, self._vy, self._vz
	local tx, ty, tz = self._tx, self._ty, self._tz
	local h = math.min(dt, 1 / 30)
	for index = 1, self.Count do
		-- Each grain has its own stiffness, so the numeral assembles raggedly instead of sliding as one.
		local k = 90 + (index * 37 % 70)
		local shake = 26 * self.Energy
		vx[index] += ((tx[index] - X[index]) * k - vx[index] * 15 + rng:NextNumber(-shake, shake)) * h
		vy[index] += ((ty[index] - Y[index]) * k - vy[index] * 15 + rng:NextNumber(-shake, shake)) * h
		vz[index] += ((tz[index] - Z[index]) * k - vz[index] * 15 + rng:NextNumber(-shake, shake)) * h
		X[index] += vx[index] * h
		Y[index] += vy[index] * h
		Z[index] += vz[index] * h
	end
end

function Sand:_blast(dt)
	local X, Y, Z, vx, vy, vz = self.X, self.Y, self.Z, self._vx, self._vy, self._vz
	local drag = math.exp(-1.1 * dt)
	for index = 1, self.Count do
		vx[index] *= drag
		vy[index] = vy[index] * drag - 9 * dt
		vz[index] *= drag
		X[index] += vx[index] * dt
		Y[index] += vy[index] * dt
		Z[index] += vz[index] * dt
	end
end

function Sand:_plate(dt)
	local rng = self._rng
	local X, Y, Z, vx, vy, vz = self.X, self.Y, self.Z, self._vx, self._vy, self._vz
	local half, energy = self.Half, self.Energy
	local n, m = self.N, self.M
	local waves = self._waves
	for _, wave in waves do
		wave.from = wave.r
		wave.r += WAVE_SPEED * dt
	end
	local pull = math.min(1, dt * 3.4 * (0.3 + energy))
	local wander = math.sqrt(dt) * 0.16 * energy
	for index = 1, self.Count do
		local x, y, z = X[index], Y[index], Z[index]
		for _, wave in waves do
			local dx, dz = x - wave.x, z - wave.z
			local distance = math.sqrt(dx * dx + dz * dz)
			if distance >= wave.from and distance < wave.r and y < 0.6 then
				local push = wave.power * rng:NextNumber(0.5, 1.2)
				vx[index] = dx / math.max(distance, 0.1) * push * 1.3 + rng:NextNumber(-1, 1)
				vy[index] = push * 6
				vz[index] = dz / math.max(distance, 0.1) * push * 1.3 + rng:NextNumber(-1, 1)
				y = 0.01
			end
		end
		if y > 0 or vy[index] > 0 then
			vy[index] -= GRAVITY * dt
			x += vx[index] * dt
			y += vy[index] * dt
			z += vz[index] * dt
			if y <= 0 then
				if math.abs(x) <= half and math.abs(z) <= half then
					y = 0
				else
					-- Missed the plate: pour it back on from above.
					x, y, z = rng:NextNumber(-half, half), rng:NextNumber(2, 7), rng:NextNumber(-half, half)
				end
				vx[index], vy[index], vz[index] = 0, 0, 0
			end
		else
			local u, v = x / half, z / half
			local field = Chladni.Field(n, m, u, v)
			local gx, gz = Chladni.Gradient(n, m, u, v)
			local length2 = gx * gx + gz * gz + 0.02
			local size = math.min(math.abs(field), 1)
			u += math.clamp(-gx * field / length2, -0.2, 0.2) * pull + rng:NextNumber(-1, 1) * wander * size
			v += math.clamp(-gz * field / length2, -0.2, 0.2) * pull + rng:NextNumber(-1, 1) * wander * size
			x, z = math.clamp(u, -1, 1) * half, math.clamp(v, -1, 1) * half
			y = 0
			if rng:NextNumber() < size * energy * dt * 16 then
				vy[index] = (1.5 + 3.5 * rng:NextNumber()) * math.sqrt(size)
				vx[index], vz[index] = rng:NextNumber(-0.5, 0.5), rng:NextNumber(-0.5, 0.5)
			end
		end
		X[index], Y[index], Z[index] = x, y, z
	end
	for index = #waves, 1, -1 do
		if waves[index].r > half * 6 then
			table.remove(waves, index)
		end
	end
end

return Sand
