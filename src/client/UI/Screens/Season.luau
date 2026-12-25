--!nonstrict
-- The season as one long recording. The part you have played glows; the rest is waiting to be heard.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)
local Net = require(Shared.Net)
local Cosmetics = require(Shared.Cosmetics)
local Progression = require(Shared.Progression)
local Kit = require(script.Parent.Parent.Kit)
local Theme = require(script.Parent.Parent.Theme)
local Fx = require(script.Parent.Fx)
local Strip = require(script.Parent.Strip)

local Season = { Title = "SEASON" }

local BARS = 11

-- A tier reward as words: the thing, and what kind of thing it is.
function Season.Reward(reward): (string, string)
	if type(reward) == "number" then
		return Fx.Commas(reward), "COINS"
	elseif type(reward) == "string" then
		local entry = Cosmetics.Get(reward)
		if entry then
			return entry.name:upper(), entry.slot:upper()
		end
		return reward:upper(), ""
	end
	return "", ""
end

-- Where a tier stands: "yours", "locked" (needs the pass) or how many tiers away it is.
function Season.Status(index: number, track: string, season): (string, boolean)
	local away = index - (season.tier or 0)
	if track == "premium" and not season.premium then
		return "Needs the pass.", false
	elseif away <= 0 then
		return "Yours.", true
	end
	return if away == 1 then "Next tier." else ("%d tiers away."):format(away), false
end

function Season.Open(ctx)
	local L, State, content = ctx.Layout, ctx.State, ctx.Content
	local tint = Palette.Get(State.Me.colour)
	local tiers = Progression.Season.tiers
	local function season()
		return State.Profile and State.Profile.season
			or { tier = 0, xp = 0, xpPerTier = Progression.Season.xpPerTier, premium = false, name = Progression.Season.name }
	end

	local top = L.Pick(146, 104)
	local summary = Kit.Text({
		TextSize = L.Body,
		TextColor3 = Theme.Color.Muted,
		Position = UDim2.fromOffset(L.X, top),
		Size = UDim2.fromOffset(L.Pick(620, 1100), L.Pick(22, 32)),
		Parent = content,
	})

	-- The tier under the needle, large.
	local stripHeight = L.Pick(252, 236)
	local stripTop = L.Bottom - stripHeight
	local detailTop = top + L.Pick(40, 44)
	local detail = Kit.New("Frame", {
		Name = "Detail",
		Position = UDim2.fromOffset(L.X, detailTop),
		Size = UDim2.fromOffset(L.Right - L.X, stripTop - detailTop),
		Parent = content,
	})
	local numeral = Fx.Headline(detail, {
		Text = "00",
		Room = 3,
		Cap = L.Pick(138, 124),
		Position = UDim2.fromOffset(0, L.Pick(84, 74)),
	})
	local offers = {}
	local columnX = L.Pick(250, 230)
	local columnWidth = L.Pick((L.Right - L.X - 280) * 0.5, 470)
	for index, track in { "free", "premium" } do
		local x = columnX + (index - 1) * (columnWidth + 14)
		offers[track] = {
			head = Kit.Text({
				Text = if track == "free" then "For everyone" else "With the pass",
				TextSize = L.Small,
				TextColor3 = if track == "free" then Theme.Color.Muted else Theme.Color.Premium,
				Position = UDim2.fromOffset(x, 0),
				Size = UDim2.fromOffset(columnWidth, L.Pick(20, 30)),
				Parent = detail,
			}),
			name = Kit.Text({
				TextWrapped = true,
				TextYAlignment = Enum.TextYAlignment.Top,
				Position = UDim2.fromOffset(x, L.Pick(24, 32)),
				Size = UDim2.fromOffset(columnWidth, L.Pick(78, 64)),
				Parent = detail,
			}),
			note = Kit.Text({
				TextSize = L.Small,
				TextColor3 = Theme.Color.Muted,
				TextWrapped = true,
				TextYAlignment = Enum.TextYAlignment.Top,
				Position = UDim2.fromOffset(x, L.Pick(106, 96)),
				Size = UDim2.fromOffset(columnWidth, L.Pick(40, 60)),
				Parent = detail,
			}),
		}
	end

	-- Hidden unless there is something to sell and it has not been bought.
	local pass
	local function passFits()
		local products = State.Profile and State.Profile.products
		return products ~= nil and (products.SeasonPass or 0) ~= 0 and not season().premium
	end
	pass = Kit.WordButton(detail, {
		Text = "GET THE PASS",
		Kind = "Primary",
		TextSize = L.Pick(29, 44),
		Width = L.Pick(210, 320),
		Height = L.Touch,
		Position = if L.Compact then UDim2.new(1, -320, 0, 96) else UDim2.fromOffset(columnX, 128),
		Accent = Theme.Color.Premium,
	})
	pass.Pressed:Connect(function()
		Fx.Sound("Press")
		Net.Fire("Act", "BuyPass")
	end)

	local spacing = L.Pick(148, 236)
	local needle = L.X + spacing * L.Pick(1.5, 1.5) -- a little of the past stays in view
	local middle = math.floor(stripHeight * 0.5)
	local reach = L.Pick(62, 40)
	local barGap = spacing / BARS
	local head -- "you are here"
	local describe

	local strip = Strip.new(content, {
		Name = "Track",
		Position = UDim2.fromOffset(0, stripTop),
		Width = L.W,
		Height = stripHeight,
		Spacing = spacing,
		Needle = needle,
		Make = function(holder)
			local cell = { bars = {} }
			for index = 1, BARS do
				cell.bars[index] = Kit.Line({
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.new(0, (index - 0.5) * barGap, 0, middle),
					Size = UDim2.fromOffset(L.Pick(3, 5), 10),
					Parent = holder,
				})
			end
			cell.number = Kit.Text({
				TextSize = L.Small,
				Position = UDim2.fromOffset(4, middle - reach - L.Pick(20, 30)),
				Size = UDim2.fromOffset(60, L.Pick(18, 28)),
				Parent = holder,
			})
			for index, track in { "free", "premium" } do
				cell[track] = Kit.Text({
					TextSize = L.Pick(24, 37),
					TextWrapped = true,
					TextYAlignment = if index == 1 then Enum.TextYAlignment.Bottom else Enum.TextYAlignment.Top,
					Position = UDim2.fromOffset(4, if index == 1 then 0 else middle + reach + 4),
					Size = UDim2.new(1, -10, 0, middle - reach - L.Pick(22, 32)),
					Parent = holder,
				})
			end
			-- The premium row has no number above it, so it may use the whole height.
			cell.premium.Size = UDim2.new(1, -10, 0, stripHeight - middle - reach - 6)
			return cell
		end,
		Bind = function(cell, index)
			local mine = season()
			local played = (mine.xp or 0) / math.max(1, mine.xpPerTier or 1) - (index - 1)
			cell.number.Text = ("%02d"):format(index)
			cell.shade = if played >= 1 then Theme.Color.Text else Theme.Color.Muted
			for track, row in { free = cell.free, premium = cell.premium } do
				local reward = tiers[index][track]
				local name, kind = Season.Reward(reward)
				row.Text = if type(reward) == "number" then "+" .. name elseif #name > 18 then kind else name
				local _, owned = Season.Status(index, track, mine)
				row.TextColor3 = if owned then Theme.Color.Text else Theme.Color.Muted
			end
			for at, bar in cell.bars do
				local seed = (index - 1) * BARS + at
				-- Loudest at the end of each tier, where the reward is.
				local swell = 0.35 + 0.65 * (at / BARS) ^ 2
				local size = 6 + (Fx.Hash(seed) * 0.6 + Fx.Hash(seed * 3) * 0.4) * swell * reach * 1.9
				bar.Size = UDim2.fromOffset(L.Pick(3, 5), size)
				local lit = played * BARS >= at
				bar.BackgroundColor3 = if lit then Fx.Mix(tint, Theme.Color.Surface, 0.45 - 0.45 * Fx.Hash(seed * 5)) else Theme.Color.Rule
			end
		end,
		Paint = function(cell, distance)
			local near = math.clamp(1 - math.abs(distance), 0, 1)
			cell.number.TextSize = math.floor(L.Small + near * L.Pick(9, 7))
			cell.number.TextColor3 = Fx.Mix(cell.shade, Theme.Color.Text, near)
		end,
		Moved = function(position)
			if head then
				local mine = season()
				local at = math.clamp((mine.xp or 0) / math.max(1, mine.xpPerTier or 1), 0, #tiers)
				head.Position = UDim2.fromOffset(needle + (at + 0.5 - position) * spacing, stripTop + middle - reach - 8)
			end
		end,
		Changed = function()
			Fx.Sound("Tick")
			describe()
		end,
	})
	head = Kit.Line({
		Name = "Playhead",
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.fromOffset(4, reach * 2 + 16),
		ZIndex = 4,
		Parent = content,
	})

	function describe()
		local index = strip.Index
		local tier = tiers[index]
		local mine = season()
		numeral:SetText(("%02d"):format(index))
		numeral:Kick(18)
		numeral:SetColor(if index <= (mine.tier or 0) then tint else Theme.Color.Text)
		for track, offer in offers do
			local name, kind = Season.Reward(tier[track])
			local text = Season.Status(index, track, mine)
			if name == "" then
				offer.name.Text = "NOTHING"
				offer.name.TextColor3 = Theme.Color.Muted
				offer.note.Text = if track == "free" then "Not every week is interesting." else "Not even with the pass."
			else
				offer.name.Text = if kind == "COINS" then name .. " COINS" else name
				offer.name.TextColor3 = Theme.Color.Text
				offer.note.Text = (if kind == "COINS" then "" else kind:sub(1, 1) .. kind:sub(2):lower() .. ". ") .. text
			end
			local long = #offer.name.Text > 18
			offer.name.TextSize = if long then L.Pick(33, 46) else L.Pick(44, 60)
			offer.note.Position = UDim2.fromOffset(offer.note.Position.X.Offset, if long and not L.Compact then 90 else L.Pick(72, 96))
		end
		pass.Instance.Visible = passFits()
	end

	local function refresh()
		local mine = season()
		local per = mine.xpPerTier or Progression.Season.xpPerTier
		local tier = mine.tier or 0
		summary.Text = if tier >= #tiers
			then ("%s. All %d tiers heard. Go outside."):format(mine.name or "", #tiers)
			else ("%s. Tier %d of %d. %d xp to the next."):format(mine.name or "", tier, #tiers, per - (mine.xp or 0) % per)
		strip:Rebind()
		describe()
	end
	strip:SetCount(#tiers, math.min(#tiers, (season().tier or 0) + 1))
	ctx.Maid:Give(State.ProfileChanged:Connect(refresh))
	ctx.Maid:Give(function()
		strip:Destroy()
	end)
	refresh()

	return {
		Focus = strip.Instance,
		Nudge = function(direction)
			strip:Nudge(direction)
		end,
	}
end

return Season
