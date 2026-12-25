--!nonstrict
-- Numerals as strokes on a unit box (x right, y up), poured out as points for the sand to follow.
local Digits = {}

local STROKES = {
	["1"] = { 0.2, 0.8, 0.54, 1, 0.54, 0 },
	["2"] = { 0.1, 0.78, 0.2, 0.94, 0.42, 1, 0.66, 0.98, 0.86, 0.82, 0.84, 0.62, 0.1, 0, 0.92, 0 },
	["3"] = { 0.1, 0.9, 0.34, 1, 0.62, 1, 0.84, 0.86, 0.84, 0.68, 0.66, 0.54, 0.4, 0.52, 0.66, 0.5, 0.88, 0.34, 0.86, 0.14, 0.64, 0.01, 0.34, 0, 0.08, 0.1 },
	["4"] = { 0.66, 0, 0.66, 1, 0.06, 0.3, 0.94, 0.3 },
	["5"] = { 0.86, 1, 0.16, 1, 0.12, 0.56, 0.32, 0.64, 0.56, 0.64, 0.78, 0.54, 0.88, 0.36, 0.84, 0.16, 0.66, 0.02, 0.4, 0, 0.1, 0.1 },
}
local ASPECT = 0.56 -- condensed, like the headline face
local WEIGHT = 0.075

-- `count` points centred on the origin, one unit tall.
function Digits.Points(digit: number, count: number, rng: Random): { Vector2 }
	local stroke = STROKES[tostring(digit)]
	local points = table.create(count)
	if not stroke then
		return points
	end
	local lengths, total = {}, 0
	for at = 1, #stroke - 3, 2 do
		local dx, dy = (stroke[at + 2] - stroke[at]) * ASPECT, stroke[at + 3] - stroke[at + 1]
		local length = math.sqrt(dx * dx + dy * dy)
		table.insert(lengths, length)
		total += length
	end
	for index = 1, count do
		-- Even spacing along the stroke keeps thin numerals readable with few grains.
		local along = (index - rng:NextNumber()) / count * total
		local part = 1
		while part < #lengths and along > lengths[part] do
			along -= lengths[part]
			part += 1
		end
		local at = (part - 1) * 2 + 1
		local alpha = math.clamp(along / lengths[part], 0, 1)
		local x = stroke[at] + (stroke[at + 2] - stroke[at]) * alpha
		local y = stroke[at + 1] + (stroke[at + 3] - stroke[at + 1]) * alpha
		local angle, radius = rng:NextNumber(0, 2 * math.pi), math.sqrt(rng:NextNumber()) * WEIGHT
		points[index] = Vector2.new((x - 0.5) * ASPECT + math.cos(angle) * radius, y - 0.5 + math.sin(angle) * radius)
	end
	return points
end

return Digits
