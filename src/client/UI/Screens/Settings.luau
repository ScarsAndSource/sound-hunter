--!nonstrict
-- Settings as an instrument panel of strings. Everything changes at once; the server hears about it when you let go.
local Kit = require(script.Parent.Parent.Kit)
local Theme = require(script.Parent.Parent.Theme)
local Fx = require(script.Parent.Fx)
local String = require(script.Parent.String)

local Settings = { Title = "SETTINGS" }

local function percent(value: number): string
	return ("%d%%"):format(math.floor(value * 100 + 0.5))
end

local ROWS = {
	{ key = "palette", name = "COLOUR VISION", choices = { { "Normal", "NORMAL" }, { "Deutan", "DEUTAN" }, { "Protan", "PROTAN" }, { "Tritan", "TRITAN" } } },
	{ key = "volume", name = "VOLUME", low = 0, high = 1, format = percent },
	{ key = "sensitivity", name = "LOOK SPEED", low = 0.2, high = 2, format = function(value)
		return ("%.1fx"):format(value)
	end },
	{ key = "cameraShake", name = "CAMERA SHAKE", low = 0, high = 1, format = percent },
	{ key = "quality", name = "QUALITY", choices = { { "Auto", "AUTO" }, { "High", "HIGH" }, { "Low", "LOW" } } },
	{ key = "soundCompass", name = "SOUND COMPASS", hint = "Draws where sounds come from, for playing without audio.", choices = { { false, "OFF" }, { true, "ON" } } },
	{ key = "reducedFlash", name = "REDUCED FLASHING", hint = "Slower, softer light.", choices = { { false, "OFF" }, { true, "ON" } } },
	{ key = "captions", name = "CAPTIONS", hint = "What there is to hear, in words, and from where.", choices = { { false, "OFF" }, { true, "ON" } } },
	{ key = "gentle", name = "GENTLE MODE", hint = "No teeth, no tricks, and you always see all of it coming.", choices = { { false, "OFF" }, { true, "ON" } } },
}

function Settings.Open(ctx)
	local L, State, content = ctx.Layout, ctx.State, ctx.Content
	local tint = Theme.Color.Text
	local top = L.Pick(144, 106)
	local width = L.Pick(L.W * 0.76, L.Right - L.X)
	local first, sigils
	local buttons = {}

	-- Shown everywhere at once, sent only on release.
	local function preview(key, value)
		State.Settings[key] = value
		State.SettingsChanged:Fire(State.Settings)
	end

	local function choice(parent, row, x, height)
		local made = {}
		for _, option in row.choices do
			local size = L.Pick(28, 46)
			local optionWidth = math.max(L.Pick(46, 86), #option[2] * size * 0.42 + 6)
			local button = Kit.WordButton(parent, {
				Text = option[2],
				Kind = "Tab",
				TextSize = size,
				Width = optionWidth,
				Height = L.Touch,
				Position = UDim2.fromOffset(x, (height - L.Touch) * 0.5),
				Accent = tint,
			})
			x += optionWidth + L.Pick(22, 26)
			made[option[1]] = button
			first = first or button.Instance
			button.Pressed:Connect(function()
				if State.Settings[row.key] == option[1] then
					return
				end
				State.SetSetting(row.key, option[1])
				Fx.Sound("Press")
				for value, other in made do
					other:SetActive(value == option[1])
				end
			end)
		end
		for value, button in made do
			button:SetActive(State.Settings[row.key] == value)
		end
		buttons[row.key] = made
		return x
	end

	local function build(row, position, size, labelWidth)
		local frame = Kit.New("Frame", { Name = row.key, Position = position, Size = size, Parent = content })
		local height = size.Y.Offset
		local tall = L.Pick(30, 44)
		Kit.Text({
			Text = row.name,
			TextSize = L.Pick(28, 42),
			Position = UDim2.fromOffset(0, (height - tall) * 0.5),
			Size = UDim2.fromOffset(labelWidth, tall),
			Parent = frame,
		})
		if row.hint and not L.Compact then
			Kit.Text({
				Text = row.hint,
				TextSize = L.Small,
				TextColor3 = Theme.Color.Muted,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Position = UDim2.new(0, labelWidth + 160, 0, 0),
				Size = UDim2.new(1, -labelWidth - 160, 1, 0),
				TextWrapped = true,
				Parent = frame,
			})
		end
		if row.choices then
			local x = choice(frame, row, labelWidth, height)
			if row.key == "palette" then
				sigils = {}
				local span = L.Pick(34, 58)
				local start = if L.Compact then x + 20 else labelWidth
				local count = math.min(12, math.floor((size.X.Offset - start) / (span + L.Pick(5, 8))))
				for index = 1, count do
					sigils[index] = Kit.Sigil(frame, {
						Size = span,
						Count = 32,
						Grain = L.Pick(2, 3.4),
						Colour = index,
						Position = if L.Compact
							then UDim2.fromOffset(start + (index - 1) * (span + 8), (height - span) * 0.5)
							else UDim2.fromOffset(start + (index - 1) * (span + 5), height),
					})
				end
			end
			return
		end
		local wire = String.new(frame, {
			Name = row.key,
			Position = UDim2.fromOffset(labelWidth, (height - math.max(L.Touch, 46)) * 0.5),
			Width = size.X.Offset - labelWidth,
			Height = math.max(L.Touch, 46),
			Readout = L.Pick(76, 110),
			TextSize = L.Type("Label"),
			Bead = L.Pick(20, 34),
			Min = row.low,
			Max = row.high,
			Value = State.Settings[row.key] or row.high,
			Step = 0.05,
			Format = row.format,
			Changed = function(value)
				preview(row.key, value)
				Fx.Sound("Tick")
			end,
			Released = function(value)
				State.SetSetting(row.key, value)
			end,
		})
		buttons[row.key] = wire
	end

	if L.Compact then
		-- Nine rows do not fit a phone in one column, so the short ones pair up.
		local pitch = (L.Bottom - top) / 5
		local column = (width - 60) * 0.5
		local label = 270
		build(ROWS[1], UDim2.fromOffset(L.X, top), UDim2.fromOffset(width, pitch), label)
		for index = 2, #ROWS do
			local at = index - 2
			build(
				ROWS[index],
				UDim2.fromOffset(L.X + (at % 2) * (column + 60), top + (1 + at // 2) * pitch),
				UDim2.fromOffset(column, pitch),
				label + (if at % 2 == 1 then 20 else 0)
			)
		end
	else
		local sigilRoom = 44
		local pitch = (L.Bottom - top - sigilRoom) / #ROWS
		for index, row in ROWS do
			build(
				row,
				UDim2.fromOffset(L.X, top + (index - 1) * pitch + (if index > 1 then sigilRoom else 0)),
				UDim2.fromOffset(width, pitch),
				270
			)
		end
	end

	local mode = State.Settings.palette
	ctx.Maid:Give(State.SettingsChanged:Connect(function(settings)
		if settings.palette ~= mode then
			mode = settings.palette
			for index, sigil in sigils do
				sigil:SetColour(index)
			end
		end
	end))

	return { Focus = first }
end

return Settings
