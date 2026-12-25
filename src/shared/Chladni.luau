--!nonstrict
-- Chladni figures: the lines where a vibrating square plate stands still and sand collects.
-- They are the game's signature shape: player sigils, the lobby floor, loading marks.
local Chladni = {}

local PI = math.pi
local cos, sin = math.cos, math.sin

-- Displacement of the plate at (x, y), both in [-1, 1].
function Chladni.Field(n: number, m: number, x: number, y: number): number
	local u, v = (x + 1) * 0.5 * PI, (y + 1) * 0.5 * PI
	return cos(n * u) * cos(m * v) - cos(m * u) * cos(n * v)
end

function Chladni.Gradient(n: number, m: number, x: number, y: number): (number, number)
	local u, v = (x + 1) * 0.5 * PI, (y + 1) * 0.5 * PI
	local k = 0.5 * PI
	local gx = (-n * sin(n * u) * cos(m * v) + m * sin(m * u) * cos(n * v)) * k
	local gy = (-m * cos(n * u) * sin(m * v) + n * cos(m * u) * sin(n * v)) * k
	return gx, gy
end

-- Slides a grain towards the nearest still line, the way sand migrates. Returns the new position.
function Chladni.Settle(n: number, m: number, x: number, y: number, steps: number): (number, number)
	for _ = 1, steps do
		local f = Chladni.Field(n, m, x, y)
		local gx, gy = Chladni.Gradient(n, m, x, y)
		local len2 = gx * gx + gy * gy
		if len2 < 1e-4 then
			break
		end
		local stepLength = f / len2
		x = math.clamp(x - math.clamp(gx * stepLength, -0.12, 0.12), -1, 1)
		y = math.clamp(y - math.clamp(gy * stepLength, -0.12, 0.12), -1, 1)
	end
	return x, y
end

-- `count` points lying on the figure. The same arguments always give the same points.
function Chladni.Points(n: number, m: number, count: number, seed: number?): { Vector2 }
	local rng = Random.new(seed or (n * 31 + m * 7))
	local points = {}
	local attempts = 0
	while #points < count and attempts < count * 6 do
		attempts += 1
		local x, y = Chladni.Settle(n, m, rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), 8)
		if math.abs(Chladni.Field(n, m, x, y)) < 0.06 then
			table.insert(points, Vector2.new(x, y))
		end
	end
	return points
end

return Chladni
