--!nonstrict
-- World and interface colour. Cool hues belong to players, red to the Listener, amber to hazards. Never mix them.
local Palette = {}

local rgb = Color3.fromRGB

Palette.Void = rgb(0, 0, 0)
Palette.Ink = rgb(6, 7, 8)
Palette.Bone = rgb(237, 230, 214)
Palette.Ash = rgb(128, 131, 126)
Palette.Soot = rgb(38, 40, 40)
Palette.Signal = rgb(61, 245, 255)
Palette.Listener = rgb(255, 38, 56)
Palette.Hazard = rgb(255, 176, 0)
Palette.Neutral = rgb(196, 206, 204)

-- Colour indexes sent over the network: 0 neutral, 1-12 players, 13 Listener, 14 hazard.
-- `mode` is the Chladni figure (n, m) that identifies the colour without relying on hue.
Palette.Players = {
	{ name = "Cyan", color = rgb(61, 245, 255), mode = { 2, 5 } },
	{ name = "Mint", color = rgb(88, 255, 178), mode = { 1, 3 } },
	{ name = "Violet", color = rgb(158, 110, 255), mode = { 2, 3 } },
	{ name = "Azure", color = rgb(52, 138, 255), mode = { 1, 4 } },
	{ name = "Orchid", color = rgb(255, 120, 240), mode = { 1, 2 } },
	{ name = "Frost", color = rgb(222, 244, 255), mode = { 3, 4 } },
	{ name = "Lime", color = rgb(186, 255, 74), mode = { 1, 5 } },
	{ name = "Indigo", color = rgb(92, 84, 255), mode = { 3, 5 } },
	{ name = "Lagoon", color = rgb(0, 196, 178), mode = { 2, 4 } },
	{ name = "Iris", color = rgb(196, 168, 255), mode = { 4, 5 } },
	{ name = "Fern", color = rgb(58, 224, 92), mode = { 1, 6 } },
	{ name = "Glacier", color = rgb(140, 206, 255), mode = { 3, 6 } },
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
