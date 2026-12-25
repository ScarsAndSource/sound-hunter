--!nonstrict
-- Today's three detentions typed out like a report, the lifetime record, and a strip of badges.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)
local Challenges = require(Shared.Challenges)
local Progression = require(Shared.Progression)
local Kit = require(script.Parent.Parent.Kit)
local Theme = require(script.Parent.Parent.Theme)
local Fx = require(script.Parent.Fx)
local Strip = require(script.Parent.Strip)

local Contracts = { Title = "CONTRACTS" }

-- 4:12:07 for a countdown of hours.
function Contracts.Countdown(seconds: number): string
	local whole = math.max(0, math.ceil(seconds))
	return ("%d:%02d:%02d"):format(whole // 3600, whole // 60 % 60, whole % 60)
end

function Contracts.Progress(entry): string
	if entry.done then
		return "DONE"
	end
	local source = Challenges.Get(entry.id)
	if source and source.stat == "seconds" then
		return Kit.Clock(entry.progress) .. " / " .. Kit.Clock(entry.goal)
	end
	return ("%d / %d"):format(entry.progress, entry.goal)
end

local RECORD = {
	{ "ROUNDS", function(stats) return tostring(stats.rounds or 0) end },
	{ "WINS", function(stats) return tostring(stats.wins or 0) end },
	{ "REMOVED", function(stats) return tostring(stats.elims or 0) end },
	{ "CLOSEST", function(stats) return if stats.closest then ("%.1f st"):format(stats.closest) else "-" end },
	{ "STREAK", function(stats) return tostring(stats.streak or 0) end },
	{ "BEST", function(stats) return tostring(stats.bestStreak or 0) end },
}

function Contracts.Open(ctx)
	local L, State, content = ctx.Layout, ctx.State, ctx.Content
	local colour = Palette.Get(State.Me.colour)
	local width = L.Pick(L.W * 0.56, L.Right - L.X)
	local top = L.Pick(146, 104)

	local reset = Kit.Text({
		TextSize = L.Body,
		TextColor3 = Theme.Color.Muted,
		Position = UDim2.fromOffset(L.X, top),
		Size = UDim2.fromOffset(width, L.Pick(22, 32)),
		Parent = content,
	})

	local pitch = L.Pick(86, 88)
	local rows = {}
	for index = 1, 3 do
		local row = Kit.New("Frame", {
			Name = "Contract" .. index,
			Position = UDim2.fromOffset(L.X, top + L.Pick(32, 38) + (index - 1) * pitch),
			Size = UDim2.fromOffset(width, pitch),
			Parent = content,
		})
		local payWidth = L.Pick(150, 230)
		rows[index] = {
			frame = row,
			text = Kit.Text({
				TextSize = L.Pick(23, 32),
				TextWrapped = true,
				TextYAlignment = Enum.TextYAlignment.Bottom,
				Size = UDim2.new(1, -payWidth - 20, 0, L.Pick(42, 52)),
				Parent = row,
			}),
			pay = Kit.Text({
				TextSize = L.Type("Label"),
				TextXAlignment = Enum.TextXAlignment.Right,
				TextYAlignment = Enum.TextYAlignment.Bottom,
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(1, 0),
				Size = UDim2.fromOffset(payWidth, L.Pick(42, 52)),
				Parent = row,
			}),
			rest = Kit.Rule(row, { Width = width, Position = UDim2.fromOffset(0, L.Pick(53, 65)), Ground = Theme.Color.Surface, Seed = index * 41 }),
			trace = Kit.Trace(row, {
				Position = UDim2.fromOffset(0, L.Pick(46, 58)),
				Size = UDim2.new(1, 0, 0, 20),
				Points = 48,
				Thickness = 4,
				Color = colour,
			}),
			value = 0,
			target = 0,
		}
	end

	-- The filled part of each line is alive; the rest of it is not.
	Kit.OnStep(content, function(dt, clock)
		for index, row in rows do
			row.value += (row.target - row.value) * math.min(1, dt * 2.2)
			local filled = row.value
			row.trace.Path.Visible = filled > 0.004
			if filled > 0.004 then
				row.trace.Instance.Size = UDim2.new(filled, 0, 0, 20)
				local cycles = math.max(1, math.floor(filled * 16))
				local rise = if row.done then 0.22 else 0.6
				row.trace:Draw(function(x)
					return math.sin(x * math.pi * cycles) * math.sin(clock * (7 + index)) * math.sin(x * math.pi) * rise
				end)
			end
		end
	end)

	-- The lifetime record. Beside the detentions where there is room, under them on a phone.
	local under = top + L.Pick(32, 38) + 3 * pitch + L.Pick(12, 2)
	local recordX = if L.Compact then L.X else L.X + width + 70
	local record = Kit.New("Frame", {
		Name = "Record",
		Position = UDim2.fromOffset(recordX, if L.Compact then under else top),
		Size = if L.Compact then UDim2.fromOffset(width, 66) else UDim2.fromOffset(L.Right - recordX, under - top),
		Parent = content,
	})
	local cells = {}
	if not L.Compact then
		Kit.Rule(record, { Name = "Divide", Vertical = true, Width = under - top - 24, Position = UDim2.fromOffset(-38, 4), Ground = Theme.Color.Surface })
	end
	for index, entry in RECORD do
		local across, down = (index - 1) % 2, (index - 1) // 2
		local spot = if L.Compact then UDim2.fromScale((index - 1) / #RECORD, 0) else UDim2.new(across * 0.5, 0, 0, down * 96 + 6)
		local wide = if L.Compact then 1 / #RECORD else 0.5
		Kit.Text({
			Text = entry[1],
			TextSize = L.Small,
			TextColor3 = Theme.Color.Muted,
			Position = spot,
			Size = UDim2.new(wide, 0, 0, L.Pick(22, 28)),
			Parent = record,
		})
		cells[index] = Kit.Text({
			TextSize = L.Pick(46, 42),
			Position = spot + UDim2.fromOffset(0, L.Pick(22, 28)),
			Size = UDim2.new(wide, 0, 0, L.Pick(48, 42)),
			Parent = record,
		})
	end

	-- Badges ride on the same kind of band as the locker's dial.
	local stripTop = under + L.Pick(26, 74)
	local strip = Strip.new(content, {
		Name = "Badges",
		Position = UDim2.fromOffset(0, stripTop),
		Width = L.W,
		Height = math.min(L.Bottom - stripTop, L.Pick(120, 200)),
		Spacing = L.Pick(290, 430),
		Needle = L.X + L.Pick(145, 215),
		Make = function(holder)
			return {
				mark = Kit.Line({ Size = UDim2.fromOffset(4, L.Pick(70, 76)), Position = UDim2.fromOffset(0, 6), Parent = holder }),
				name = Kit.Text({
					TextSize = L.Pick(27, 40),
					TextWrapped = true,
					TextYAlignment = Enum.TextYAlignment.Top,
					Position = UDim2.fromOffset(12, 0),
					Size = UDim2.new(1, -30, 0, L.Pick(30, 40)),
					Parent = holder,
				}),
				text = Kit.Text({
					TextSize = L.Small,
					TextWrapped = true,
					TextYAlignment = Enum.TextYAlignment.Top,
					Position = UDim2.fromOffset(12, L.Pick(32, 42)),
					Size = UDim2.new(1, -30, 0, L.Pick(62, 62)),
					Parent = holder,
				}),
			}
		end,
		Bind = function(cell, index)
			local badge = Progression.Badges[index]
			local has = State.Profile ~= nil and State.Profile.badges ~= nil and State.Profile.badges[badge.id] == true
			cell.name.Text = badge.name:upper()
			cell.text.Text = badge.text
			cell.name.TextColor3 = if has then Theme.Color.Text else Theme.Color.Muted
			cell.text.TextColor3 = if has then Theme.Color.Text else Theme.Color.Muted
			cell.mark.BackgroundColor3 = if has then colour else Theme.Color.Rule
			-- Long names need a smaller size to stay on one line.
			cell.name.TextSize = if #badge.name > 24 then L.Pick(23, 34) else L.Pick(27, 40)
		end,
		Changed = function()
			Fx.Sound("Tick")
		end,
	})
	strip:SetCount(#Progression.Badges, 1)
	ctx.Maid:Give(function()
		strip:Destroy()
	end)

	local typed = false
	local function refresh()
		local profile = State.Profile
		for index, row in rows do
			local entry = profile and profile.daily and profile.daily[index]
			row.frame.Visible = entry ~= nil
			if entry then
				row.done = entry.done
				row.text.Text = entry.text
				row.text.TextColor3 = if entry.done then Theme.Color.Muted else Theme.Color.Text
				row.pay.Text = Contracts.Progress(entry) .. (if entry.done then "" else "  +" .. entry.coins)
				row.pay.TextColor3 = if entry.done then colour else Theme.Color.Currency
				row.target = if entry.done then 1 else math.clamp(entry.progress / math.max(1, entry.goal), 0, 1)
				if not typed then
					Fx.Type(row.text, 0.25 + index * 0.22, 55)
				end
			end
		end
		typed = typed or profile ~= nil
		for index, entry in RECORD do
			cells[index].Text = if profile then entry[2](profile.stats or {}) else "."
		end
		strip:Rebind()
	end
	ctx.Maid:Give(State.ProfileChanged:Connect(refresh))
	refresh()

	local shown
	Kit.OnStep(content, function()
		local profile = State.Profile
		local text = if profile
			then "Three detentions a day. New ones in " .. Contracts.Countdown((profile.dailyEndsAt or 0) - State.Now())
			else "Looking for your file."
		if text ~= shown then
			shown = text
			reset.Text = text
		end
	end)

	return {
		Focus = strip.Instance,
		Nudge = function(direction)
			strip:Nudge(direction)
		end,
	}
end

return Contracts
