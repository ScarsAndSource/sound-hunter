--!nonstrict
-- World and interface colour, of which there is almost none: you do not see, you hear. A sound is cold white. The Listener
-- is the only red thing there is. A player's hue survives as a tint on the marks that say who it was. See docs/art-direction.md.
local Palette = {}

local rgb = Color3.fromRGB

Palette.Void = rgb(3, 4, 5) -- where no sound has been
Palette.Wave = rgb(214, 226, 236) -- what a sound looks like, whoever made it
Palette.Board = rgb(7, 8, 10)
Palette.Ink = rgb(9, 11, 13)
Palette.Bone = rgb(228, 234, 238)
Palette.Ash = rgb(128, 137, 145)
Palette.Soot = rgb(40, 45, 51)
Palette.Signal = Palette.Bone
Palette.Listener = rgb(214, 20, 28)
Palette.Hazard = rgb(208, 188, 150)
Palette.Gilt = rgb(214, 208, 190)
Palette.Neutral = rgb(196, 206, 214)
Palette.Paper = rgb(12, 14, 17)
Palette.PaperRule = rgb(34, 38, 43)
Palette.PaperAsh = rgb(128, 137, 145)

-- Colour indexes sent over the network: 0 neutral, 1-12 players, 13 Listener, 14 hazard.
-- `mode` is the Chladni figure (n, m) that identifies the colour without relying on hue.
Palette.Players = {
	{ name = "Cyan", color = rgb(143, 202, 208), mode = { 2, 5 } },
	{ name = "Mint", color = rgb(162, 214, 183), mode = { 1, 3 } },
	{ name = "Violet", color = rgb(166, 147, 204), mode = { 2, 3 } },
	{ name = "Azure", color = rgb(116, 149, 197), mode = { 1, 4 } },
	{ name = "Orchid", color = rgb(217, 163, 200), mode = { 1, 2 } },
	{ name = "Frost", color = rgb(231, 237, 238), mode = { 3, 4 } },
	{ name = "Lime", color = rgb(206, 220, 148), mode = { 1, 5 } },
	{ name = "Indigo", color = rgb(126, 122, 190), mode = { 3, 5 } },
	{ name = "Lagoon", color = rgb(92, 162, 152), mode = { 2, 4 } },
	{ name = "Iris", color = rgb(203, 191, 225), mode = { 4, 5 } },
	{ name = "Fern", color = rgb(131, 183, 131), mode = { 1, 6 } },
	{ name = "Glacier", color = rgb(173, 200, 221), mode = { 3, 6 } },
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

-- What a colour index looks like once it is sound: white with a breath of who it was. The Listener stays what it is.
function Palette.Echo(index: number?, tint: number?): Color3
	if index == Palette.ListenerIndex then
		return Palette.Listener
	elseif index == nil or index == 0 then
		return Palette.Wave
	end
	return Palette.Wave:Lerp(Palette.Get(index), tint or 0.1)
end

function Palette.Name(index: number?): string
	local entry = index and Palette.Players[index]
	return if entry then entry.name else "Unknown"
end

return Palette
