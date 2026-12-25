--!nonstrict
--[[
	Our own chalk capitals, as strokes. Coordinates are parts of the capital height: x to the right, y down from the top.
	Every stroke becomes a polyline, in the order a hand would write it, so a word can be drawn part way.
	Pure data and sums: no instances, so it can be measured and tested without a screen.
]]
local Alphabet = {}

local NARROW = 0.84 -- the letters are drawn square and set a little condensed
local GAP = 0.15
local SPACE = 0.3
local CURVE = 4 -- pieces per span of a curve

-- { width, stroke, stroke... }. A stroke that starts with "~" bends through its points; the others have corners.
local GLYPHS = {
	A = { 0.74, { 0, 1, 0.36, 0, 0.74, 1 }, { 0.14, 0.67, 0.63, 0.64 } },
	B = { 0.6, { 0.05, 0, 0.04, 1 }, { "~", 0.05, 0.02, 0.4, 0.05, 0.52, 0.24, 0.38, 0.44, 0.05, 0.48 }, { "~", 0.05, 0.48, 0.44, 0.52, 0.6, 0.74, 0.42, 0.97, 0.04, 1 } },
	C = { 0.62, { "~", 0.61, 0.17, 0.42, 0.01, 0.16, 0.12, 0.03, 0.5, 0.15, 0.88, 0.42, 0.99, 0.62, 0.83 } },
	D = { 0.66, { 0.05, 0, 0.04, 1 }, { "~", 0.05, 0.02, 0.36, 0.06, 0.62, 0.34, 0.62, 0.64, 0.38, 0.94, 0.04, 0.99 } },
	E = { 0.54, { 0.51, 0.01, 0.05, 0.03, 0.04, 0.99, 0.54, 0.97 }, { 0.05, 0.5, 0.43, 0.48 } },
	F = { 0.52, { 0.52, 0.01, 0.05, 0.03, 0.04, 1 }, { 0.05, 0.5, 0.42, 0.48 } },
	G = { 0.68, { "~", 0.62, 0.17, 0.42, 0.01, 0.16, 0.12, 0.03, 0.5, 0.15, 0.88, 0.42, 0.99, 0.65, 0.84 }, { 0.38, 0.57, 0.67, 0.56, 0.66, 0.99 } },
	H = { 0.66, { 0.05, 0, 0.04, 1 }, { 0.62, 0, 0.61, 1 }, { 0.05, 0.5, 0.62, 0.48 } },
	I = { 0.1, { 0.06, 0, 0.05, 1 } },
	J = { 0.48, { "~", 0.45, 0, 0.45, 0.5, 0.42, 0.84, 0.24, 1, 0.07, 0.93, 0.01, 0.76 } },
	K = { 0.62, { 0.05, 0, 0.04, 1 }, { 0.58, 0.01, 0.06, 0.57 }, { 0.22, 0.42, 0.62, 1 } },
	L = { 0.5, { 0.05, 0, 0.04, 0.99, 0.5, 0.96 } },
	M = { 0.82, { 0.03, 1, 0.1, 0, 0.41, 0.68, 0.73, 0, 0.8, 1 } },
	N = { 0.64, { 0.04, 1, 0.05, 0, 0.59, 1, 0.6, 0 } },
	O = { 0.74, { "~", 0.4, 0.01, 0.13, 0.13, 0.02, 0.5, 0.13, 0.87, 0.38, 1, 0.63, 0.87, 0.73, 0.5, 0.62, 0.13, 0.34, 0 } },
	P = { 0.56, { 0.05, 0, 0.04, 1 }, { "~", 0.05, 0.02, 0.38, 0.03, 0.55, 0.26, 0.4, 0.51, 0.05, 0.56 } },
	Q = { 0.76, { "~", 0.4, 0.01, 0.13, 0.13, 0.02, 0.5, 0.13, 0.87, 0.38, 1, 0.63, 0.87, 0.73, 0.5, 0.62, 0.13, 0.34, 0 }, { 0.46, 0.72, 0.76, 1.08 } },
	R = { 0.6, { 0.05, 0, 0.04, 1 }, { "~", 0.05, 0.02, 0.38, 0.03, 0.55, 0.26, 0.4, 0.5, 0.05, 0.54 }, { 0.26, 0.53, 0.6, 1 } },
	S = { 0.54, { "~", 0.51, 0.15, 0.32, 0.01, 0.1, 0.09, 0.07, 0.3, 0.27, 0.46, 0.48, 0.62, 0.48, 0.87, 0.26, 1, 0.02, 0.87 } },
	T = { 0.64, { 0, 0.03, 0.64, 0 }, { 0.32, 0.02, 0.33, 1 } },
	U = { 0.64, { "~", 0.04, 0, 0.04, 0.55, 0.11, 0.9, 0.32, 1, 0.53, 0.9, 0.6, 0.55, 0.61, 0 } },
	V = { 0.68, { 0, 0, 0.34, 1, 0.68, 0 } },
	W = { 0.94, { 0, 0, 0.22, 1, 0.47, 0.3, 0.71, 1, 0.94, 0 } },
	X = { 0.62, { 0.02, 0, 0.62, 1 }, { 0.6, 0, 0, 1 } },
	Y = { 0.62, { 0, 0, 0.31, 0.5 }, { 0.62, 0, 0.31, 0.5, 0.29, 1 } },
	Z = { 0.6, { 0.02, 0.03, 0.58, 0.01, 0.02, 0.98, 0.6, 0.96 } },
	["0"] = { 0.6, { "~", 0.32, 0, 0.1, 0.16, 0.03, 0.5, 0.1, 0.86, 0.31, 1, 0.52, 0.84, 0.58, 0.5, 0.5, 0.14, 0.27, 0 } },
	["1"] = { 0.32, { 0.03, 0.22, 0.24, 0, 0.23, 1 } },
	["2"] = { 0.56, { "~", 0.05, 0.22, 0.2, 0.02, 0.44, 0.06, 0.52, 0.28, 0.36, 0.6, 0.03, 0.98 }, { 0.03, 0.98, 0.56, 0.96 } },
	["3"] = { 0.56, { "~", 0.05, 0.1, 0.28, 0, 0.49, 0.14, 0.45, 0.36, 0.2, 0.46 }, { "~", 0.2, 0.46, 0.47, 0.52, 0.55, 0.76, 0.36, 0.99, 0.02, 0.91 } },
	["4"] = { 0.62, { 0.42, 0, 0.02, 0.69, 0.62, 0.66 }, { 0.46, 0.36, 0.45, 1 } },
	["5"] = { 0.56, { 0.51, 0.01, 0.12, 0.03, 0.08, 0.45 }, { "~", 0.08, 0.45, 0.36, 0.38, 0.55, 0.64, 0.42, 0.94, 0.2, 1, 0.02, 0.89 } },
	["6"] = { 0.56, { "~", 0.45, 0.01, 0.18, 0.28, 0.04, 0.64, 0.14, 0.94, 0.38, 0.98, 0.54, 0.74, 0.4, 0.52, 0.16, 0.56, 0.05, 0.72 } },
	["7"] = { 0.56, { 0.02, 0.03, 0.56, 0.01, 0.2, 1 } },
	["8"] = { 0.56, { "~", 0.49, 0.14, 0.28, 0, 0.09, 0.14, 0.15, 0.36, 0.43, 0.58, 0.51, 0.82, 0.28, 1, 0.05, 0.84, 0.13, 0.6, 0.41, 0.38, 0.49, 0.14 } },
	["9"] = { 0.56, { "~", 0.51, 0.28, 0.36, 0.48, 0.12, 0.44, 0.03, 0.22, 0.2, 0.01, 0.42, 0.05, 0.52, 0.28, 0.47, 0.68, 0.28, 1 } },
	["."] = { 0.12, { 0.04, 0.92, 0.09, 1 } },
	[","] = { 0.14, { 0.1, 0.9, 0.03, 1.14 } },
	["'"] = { 0.1, { 0.07, 0, 0.04, 0.2 } },
	["!"] = { 0.12, { 0.07, 0, 0.05, 0.7 }, { 0.04, 0.92, 0.09, 1 } },
	["?"] = { 0.5, { "~", 0.04, 0.2, 0.22, 0, 0.46, 0.14, 0.42, 0.38, 0.24, 0.52, 0.23, 0.7 }, { 0.21, 0.92, 0.26, 1 } },
	[":"] = { 0.12, { 0.05, 0.3, 0.08, 0.38 }, { 0.04, 0.8, 0.08, 0.88 } },
	["-"] = { 0.36, { 0.03, 0.53, 0.34, 0.5 } },
	["_"] = { 0.5, { 0, 1.04, 0.5, 1.01 } },
	["+"] = { 0.44, { 0.02, 0.53, 0.43, 0.51 }, { 0.22, 0.3, 0.21, 0.74 } },
	["/"] = { 0.44, { 0.42, 0, 0.02, 1.04 } },
	["%"] = { 0.7, { 0.62, 0, 0.08, 1 }, { "~", 0.16, 0.02, 0.04, 0.16, 0.16, 0.32, 0.28, 0.16, 0.14, 0.02 }, { "~", 0.56, 0.68, 0.44, 0.82, 0.56, 0.98, 0.68, 0.82, 0.54, 0.68 } },
}

local built = {} -- [character] = { width, strokes = { { x, y, x, y... } } }

local function bend(points: { number }): { number }
	local out = {}
	local count = #points / 2
	local function at(index: number): (number, number)
		index = math.clamp(index, 1, count)
		return points[index * 2 - 1], points[index * 2]
	end
	for span = 1, count - 1 do
		local ax, ay = at(span - 1)
		local bx, by = at(span)
		local cx, cy = at(span + 1)
		local dx, dy = at(span + 2)
		for step = 0, CURVE - 1 do
			local t = step / CURVE
			local t2, t3 = t * t, t * t * t
			-- Catmull-Rom: passes through every point the glyph lists.
			table.insert(out, 0.5 * (2 * bx + (cx - ax) * t + (2 * ax - 5 * bx + 4 * cx - dx) * t2 + (3 * bx - ax - 3 * cx + dx) * t3))
			table.insert(out, 0.5 * (2 * by + (cy - ay) * t + (2 * ay - 5 * by + 4 * cy - dy) * t2 + (3 * by - ay - 3 * cy + dy) * t3))
		end
	end
	local x, y = at(count)
	table.insert(out, x)
	table.insert(out, y)
	return out
end

local function glyph(char: string)
	local ready = built[char]
	if ready then
		return ready
	end
	local source = GLYPHS[char]
	if not source then
		return nil
	end
	ready = { width = source[1] * NARROW, strokes = {} }
	for index = 2, #source do
		local stroke = source[index]
		local points = if stroke[1] == "~" then bend(table.move(stroke, 2, #stroke, 1, {})) else table.clone(stroke)
		for at = 1, #points, 2 do
			points[at] *= NARROW
		end
		ready.strokes[index - 1] = points
	end
	built[char] = ready
	return ready
end

-- Whether every character can be written. Anything else falls back to a label.
function Alphabet.Knows(text: string): boolean
	for index = 1, #text do
		local char = text:sub(index, index)
		if char ~= " " and not GLYPHS[char] then
			return false
		end
	end
	return true
end

-- Width of a word, in capital heights. Never zero, so it is safe to divide by.
function Alphabet.Measure(text: string): number
	if not Alphabet.Knows(text) then
		return math.max(1, utf8.len(text) or #text) * 0.92
	end
	local width = 0
	for index = 1, #text do
		local shape = glyph(text:sub(index, index))
		width += if shape then shape.width + GAP else SPACE
	end
	return math.max(width - GAP, 0.1)
end

-- The strokes of a word, in writing order: { { points = { x, y... }, letter = n } }, in capital heights.
function Alphabet.Strokes(text: string)
	local out = {}
	local x = 0
	for index = 1, #text do
		local shape = glyph(text:sub(index, index))
		if shape then
			for _, stroke in shape.strokes do
				local points = table.create(#stroke)
				for at = 1, #stroke, 2 do
					points[at] = stroke[at] + x
					points[at + 1] = stroke[at + 1]
				end
				table.insert(out, { points = points, letter = index })
			end
			x += shape.width + GAP
		else
			x += SPACE
		end
	end
	return out
end

return Alphabet
