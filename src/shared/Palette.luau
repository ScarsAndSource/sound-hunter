--!nonstrict
-- World and interface colour: sticks of chalk on a blackboard. Chalk hues belong to players, red pen to the Listener,
-- orange chalk to hazards. Never mix them. See docs/art-direction.md.
local Palette = {}

local rgb = Color3.fromRGB

Palette.Void = rgb(17, 19, 18) -- black as it looks after grading: the board with nothing on it
Palette.Board = rgb(25, 34, 30)
Palette.Ink = rgb(30, 33, 40)
Palette.Bone = rgb(238, 234, 222)
Palette.Ash = rgb(150, 160, 152)
Palette.Soot = rgb(58, 70, 63)
Palette.Signal = Palette.Bone
Palette.Listener = rgb(233, 52, 43)
Palette.Hazard = rgb(243, 178, 72)
Palette.Gilt = rgb(232, 208, 138)
Palette.Neutral = rgb(206, 208, 198)
Palette.Paper = rgb(233, 224, 200)
Palette.PaperRule = rgb(178, 190, 190)
Palette.PaperAsh = rgb(104, 102, 98)
Palette.Wood = rgb(112, 80, 52)

-- Colour indexes sent over the network: 0 neutral, 1-12 players, 13 Listener, 14 hazard.
-- `mode` is the Chladni figure (n, m) that identifies the colour without relying on hue.
Palette.Players = {
	{ name = "Cyan", color = rgb(118, 212, 222), mode = { 2, 5 } },
	{ name = "Mint", color = rgb(142, 226, 176), mode = { 1, 3 } },
	{ name = "Violet", color = rgb(170, 140, 232), mode = { 2, 3 } },
	{ name = "Azure", color = rgb(98, 152, 230), mode = { 1, 4 } },
	{ name = "Orchid", color = rgb(238, 150, 210), mode = { 1, 2 } },
	{ name = "Frost", color = rgb(228, 238, 240), mode = { 3, 4 } },
	{ name = "Lime", color = rgb(204, 228, 112), mode = { 1, 5 } },
	{ name = "Indigo", color = rgb(124, 116, 226), mode = { 3, 5 } },
	{ name = "Lagoon", color = rgb(62, 176, 160), mode = { 2, 4 } },
	{ name = "Iris", color = rgb(206, 186, 242), mode = { 4, 5 } },
	{ name = "Fern", color = rgb(112, 196, 112), mode = { 1, 6 } },
	{ name = "Glacier", color = rgb(160, 204, 238), mode = { 3, 6 } },
}
Palette.ListenerIndex = 13
Palette.HazardIndex = 14

-- Alternative player hues, chosen to stay apart in luminance as well as hue.
local alternatives = {
	Deutan = {
		rgb(61, 245, 255), rgb(240, 228, 66), rgb(86, 100, 255), rgb(0, 114, 178), rgb(204, 121, 167), rgb(255, 255, 255),
		rgb(148, 220, 60), rgb(120, 60, 200), rgb(0, 158, 115), rgb(200, 190, 255), rgb(90, 170, 120), rgb(150, 205, 235),
	},
	Tritan = {
		rgb(0, 220, 200), rgb(120, 255, 160), rgb(200, 90, 200), rgb(40, 110, 170), rgb(255, 130, 200), rgb(255, 255, 255),
		rgb(190, 240, 190), rgb(120, 70, 130), rgb(0, 140, 130), rgb(230, 190, 230), rgb(60, 180, 90), rgb(150, 220, 220),
	},
}
alternatives.Protan = alternatives.Deutan

Palette.Mode = "Normal" -- the client's colourblind setting replaces this

function Palette.Get(index: number?): Color3
	if index == Palette.ListenerIndex then
		return Palette.Listener
	elseif index == Palette.HazardIndex then
		return Palette.Hazard
	end
	local entry = index and Palette.Players[index]
	if not entry then
		return Palette.Neutral
	end
	local set = alternatives[Palette.Mode]
	return if set then set[index] else entry.color
end

function Palette.Name(index: number?): string
	local entry = index and Palette.Players[index]
	return if entry then entry.name else "Unknown"
end

return Palette
