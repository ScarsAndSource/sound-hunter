--!nonstrict
--[[
	What people left on the walls. Nothing marks these: they are lines like any other edge, so they show for as long as a
	sound passes over them and then they are gone. The game never mentions them. What they add up to is in
	docs/what-happened.md, and nowhere a player can see.
]]
local Alphabet = require(script.Parent.Parent.UI.Alphabet)

local Traces = {}

local UP = Vector3.yAxis
local OFF = 0.07 -- studs off the plaster
local UPSTAIRS = 16

-- A place to write: where the wall is, which way it faces, and where along it the writing starts (its left end, to a reader).
local function wall(facing: string, face: number, along: number, y: number)
	local normal = if facing == "+x" then Vector3.xAxis elseif facing == "-x" then -Vector3.xAxis elseif facing == "+z" then Vector3.zAxis else -Vector3.zAxis
	local at = if normal.X ~= 0 then Vector3.new(face, y, along) else Vector3.new(along, y, face)
	return { at = at + normal * OFF, right = UP:Cross(normal) }
end

local function line(out, place, ax: number, ay: number, bx: number, by: number)
	local a = place.at + place.right * ax + UP * ay
	local b = place.at + place.right * bx + UP * by
	if (b - a).Magnitude > 0.02 then
		table.insert(out, { a = a, b = b, mid = (a + b) / 2, hazard = false, box = 0 })
	end
end

local function write(out, place, text: string, cap: number)
	for _, stroke in Alphabet.Strokes(text) do
		local p = stroke.points
		for at = 1, #p - 3, 2 do
			line(out, place, p[at] * cap, (1 - p[at + 1]) * cap, p[at + 2] * cap, (1 - p[at + 3]) * cap)
		end
	end
end

local function ring(out, place, x: number, y: number, radius: number, pieces: number)
	for index = 1, pieces do
		local a, b = (index - 1) / pieces * 2 * math.pi, index / pieces * 2 * math.pi
		line(out, place, x + math.cos(a) * radius, y + math.sin(a) * radius, x + math.cos(b) * radius, y + math.sin(b) * radius)
	end
end

local function tally(out, place, count: number)
	for index = 1, count do
		local group, within = (index - 1) // 5, (index - 1) % 5
		local x, y = (group % 4) * 3, -(group // 4) * 2.1
		if within < 4 then
			line(out, place, x + within * 0.45, y, x + within * 0.45 + 0.05, y + 1.4)
		else
			line(out, place, x - 0.25, y + 0.3, x + 1.7, y + 1.1)
		end
	end
end

local PLACES = {}

function PLACES.School(out)
	-- They agreed on a day, and kept count.
	tally(out, wall("+x", -41.5, -38, 6.6), 41)
	write(out, wall("+z", -33.5, -72, UPSTAIRS + 7.6), "DAY 41", 1.7)
	write(out, wall("+z", -33.5, -72, UPSTAIRS + 5.4), "NOT ONE WORD", 1.1)
	for _, x in { -55.5, -10, 26.5, 62 } do
		write(out, wall("+z", -33.5, x, 6.4), "SHH", 0.9)
	end
	write(out, wall("-z", 13.5, -40, 6), "COUNT TO A HUNDRED", 0.7)
	write(out, wall("+z", -19.5, 54, 7), "WHO RANG IT", 1)

	-- Ruled, and never filled in.
	local music = wall("-x", 71.5, -72, 8)
	for system = 0, 1 do
		for stave = 0, 4 do
			for piece = 0, 3 do
				line(out, music, piece * 4, -system * 2.6 - stave * 0.36, piece * 4 + 4, -system * 2.6 - stave * 0.36)
			end
		end
		for _, bar in { 0, 5.4, 10.7, 16 } do
			line(out, music, bar, -system * 2.6, bar, -system * 2.6 - 1.44)
		end
	end

	-- A height chart, by the front door. One of them kept coming back to be measured.
	local chart = wall("-x", -50.5, 42.6, 0)
	line(out, chart, 0, 0.2, 0, 5)
	line(out, chart, 0, 5, 0, 9.8)
	for _, mark in { { 4, "TOM" }, { 4.6, "IDA" }, { 5.6, "MR H" }, { 6.4, "MR H" }, { 7.5, "MR H" }, { 9, "MR H" } } do
		line(out, chart, -0.35, mark[1], 0.5, mark[1])
		write(out, { at = chart.at + chart.right * 0.7 + UP * (mark[1] - 0.2), right = chart.right }, mark[2], 0.42)
	end

	-- The sick bay's chart, for testing something other than eyes.
	local chartY = 8
	for _, row in { { "S", 1.5 }, { "P E A", 1 }, { "K U P I", 0.7 }, { "C A N T H", 0.5 }, { "E A R Y O U", 0.36 } } do
		chartY -= row[2] + 0.25
		local place = wall("+x", 4.5, -11, chartY)
		place.at -= place.right * (Alphabet.Measure(row[1]) * row[2] / 2)
		write(out, place, row[1], row[2])
	end

	write(out, wall("-x", 3.5, -16, UPSTAIRS + 7), "HE IS STILL LISTENING", 1.1)
	write(out, wall("-x", 3.5, -16, UPSTAIRS + 5.3), "FOR US", 1.1)

	-- Where it sleeps, somebody has drawn sound.
	for index = 1, 5 do
		ring(out, wall("+x", -25.5, -12, 5.4), 0, 0, index * 0.62, 10 + index * 2)
	end
	write(out, wall("+z", -19.5, 0, 9), "SPEAK UP", 0.9)

	-- Four nails, at the height of a hand nobody has, the length of the corridor.
	for nail = 0, 3 do
		local place = wall("-z", 25.5, 5, 8.3 + nail * 0.17)
		for piece = 0, 5 do
			local a, b = math.sin(piece * 1.7 + nail) * 0.16, math.sin((piece + 1) * 1.7 + nail) * 0.16
			line(out, place, piece * 6 + nail * 0.3, a, piece * 6 + 5.7 + nail * 0.3, b)
		end
	end

	-- Too big for the room it is in to be anything but shouted.
	write(out, wall("-z", 74, 4, 11), "LOUDER", 3.4)
end

-- Extra lines for a map, in the shape MapKit.Segments returns. Empty for maps nobody has lived in.
function Traces.For(id: string)
	local out = {}
	if PLACES[id] then
		PLACES[id](out)
	end
	return out
end

return Traces
