--!nonstrict
-- The interface's tokens. Screens name a job ("Muted", "Type.Small"); only this file and Palette know the value.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)

local Theme = {}

-- Two families. Headlines use neither: they are written with Alphabet.
Theme.Hand = Font.new("rbxasset://fonts/families/PatrickHand.json")
Theme.Print = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Bold)
Theme.CapHeight = 0.496 -- capital height of Hand as a part of TextSize

Theme.Color = {
	Surface = Palette.Board,
	Text = Palette.Bone,
	Muted = Palette.Ash,
	Rule = Palette.Soot,
	OnChalk = Palette.Ink, -- text on a primary button
	Paper = Palette.Paper,
	PaperText = Palette.Ink,
	PaperMuted = Palette.PaperAsh,
	PaperRule = Palette.PaperRule,
	Pen = Palette.Listener,
	Currency = Palette.Gilt,
	Premium = Palette.Gilt,
	Danger = Palette.Hazard,
	Rail = Palette.Wood,
}

-- Text sizes in design units: { on a desk, on a phone }. A phone's canvas is about half scale, hence the jump.
Theme.Type = {
	Body = { 23, 33 },
	Small = { 20, 30 },
	Label = { 26, 38 }, -- names and values
	Button = { 34, 54 },
	Tab = { 31, 48 },
}

Theme.Space = { Margin = 40, MarginCompact = 96, Gap = 12, Touch = 44 }

Theme.Stroke = {
	Weight = 0.1, -- of the letter height
	Thinnest = 1.6,
	Rule = 2,
	Crooked = 0.9, -- pixels a "straight" line wanders
}

Theme.Motion = {
	Write = 0.42, -- seconds to write a headline
	Wipe = 0.24,
	Boil = 12, -- frames a second while the chalk is shaking
	Press = 9,
}

return Theme
