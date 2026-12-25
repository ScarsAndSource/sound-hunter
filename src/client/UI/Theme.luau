--!nonstrict
-- The interface's tokens. Screens name a job ("Muted", "Type.Small"); only this file and Palette know the value.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)

local Theme = {}

-- One family, plain and cold. Headlines do not use it: they are scratched with Alphabet.
Theme.Text = Font.new("rbxasset://fonts/families/TitilliumWeb.json", Enum.FontWeight.SemiBold)
Theme.CapHeight = 0.455 -- its capital height as a part of TextSize

Theme.Color = {
	Surface = Palette.Board,
	Text = Palette.Bone,
	Muted = Palette.Ash,
	Rule = Palette.Soot,
	OnBlock = Palette.Ink, -- text on a primary button
	Paper = Palette.Paper,
	PaperText = Palette.Bone,
	PaperMuted = Palette.PaperAsh,
	PaperRule = Palette.PaperRule,
	Pen = Palette.Listener,
	Currency = Palette.Gilt,
	Premium = Palette.Gilt,
	Danger = Palette.Hazard,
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
	Weight = 0.082, -- of the letter height
	Thinnest = 1.6,
	Rule = 2,
	Crooked = 0.5, -- pixels a "straight" line wanders
}

Theme.Motion = {
	Write = 0.42, -- seconds to write a headline
	Wipe = 0.24,
	Boil = 12, -- frames a second while a word is shaking
	Press = 9,
}

return Theme
