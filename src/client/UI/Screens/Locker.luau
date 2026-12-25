--!nonstrict
-- Things to wear. One dial per slot; whatever is under the needle is shown large and alive.
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)
local Net = require(Shared.Net)
local Cosmetics = require(Shared.Cosmetics)
local Kit = require(script.Parent.Parent.Kit)
local Theme = require(script.Parent.Parent.Theme)
local Fx = require(script.Parent.Fx)
local Strip = require(script.Parent.Strip)
local Vignettes = require(script.Parent.Vignettes)

local Locker = {
	Title = "LOCKER",
	Slot = "Colour", -- the page opens where you left it
}

-- What can be done with an entry right now. `act` is "Equip", "Buy" or nil; `mark` is the short form under the dial.
function Locker.Describe(entry, profile)
	if not profile then
		return { label = "WAIT", status = "Finding your things.", mark = "" }
	end
	local equipped = profile.equipped and profile.equipped[entry.slot] == entry.id
	if equipped then
		return { label = "WEARING IT", status = "Everyone can see it. When they can see.", mark = "ON", on = true }
	elseif entry.free or (profile.owned and profile.owned[entry.id]) then
		return { act = "Equip", label = "WEAR IT", status = "Yours.", mark = "YOURS", owned = true }
	elseif entry.price then
		local short = entry.price - (profile.coins or 0)
		if short > 0 then
			return { label = Fx.Commas(entry.price) .. " COINS", status = ("You are %s short."):format(Fx.Commas(short)), mark = Fx.Commas(entry.price), short = true }
		end
		return { act = "Buy", label = "BUY " .. Fx.Commas(entry.price), status = "Coins do not refund.", mark = Fx.Commas(entry.price) }
	elseif entry.level then
		return { label = "LEVEL " .. entry.level, status = ("You are level %d."):format(profile.level or 1), mark = "LV " .. entry.level }
	elseif entry.season then
		local tier = profile.season and profile.season.tier or 0
		return {
			label = "TIER " .. entry.season,
			status = (if entry.premium then "Season pass only. " else "On the season track. ") .. ("You are on tier %d."):format(tier),
			mark = "T" .. entry.season,
		}
	end
	return { label = "NOT FOR YOU", status = "No idea how you get this.", mark = "" }
end

function Locker.Open(ctx)
	local L, State, content = ctx.Layout, ctx.State, ctx.Content
	local compact = L.Compact
	local slot = Locker.Slot
	local entries = Cosmetics.InSlot(slot)
	local selected
	local armedUntil, waiting = 0, nil
	local colour = State.Me.colour

	-- The row of slots.
	local tabs = {}
	local tabWidth = L.Pick(118, 215)
	for index, name in Cosmetics.Slots do
		local tab = Kit.WordButton(content, {
			Text = name:upper(),
			Kind = "Tab",
			TextSize = L.Type("Tab"),
			Width = tabWidth - L.Pick(18, 30),
			Height = L.Touch,
			Position = UDim2.fromOffset(L.X + (index - 1) * tabWidth, L.Pick(144, 108)),
			Accent = Palette.Get(colour),
		})
		tabs[name] = tab
	end

	-- The live preview.
	local boxTop = L.Pick(204, 206)
	local dialHeight = L.Pick(146, 156)
	local dialTop = L.Bottom - dialHeight
	local box = math.min(dialTop - boxTop - 14, L.Pick(270, 250))
	local stage = Kit.New("Frame", {
		Name = "Stage",
		Position = UDim2.fromOffset(L.X, boxTop),
		Size = UDim2.fromOffset(box, box),
		Parent = content,
	})
	local views = {
		Colour = Vignettes.Plate(stage, box, colour),
		Steps = Vignettes.Steps(stage, box, Palette.Get(colour)),
		Effect = Vignettes.Effect(stage, box, Palette.Get(colour)),
	}
	Kit.OnStep(stage, function(dt)
		local view = views[slot]
		if view then
			view:Step(dt)
		end
	end)

	-- What it is and what it costs.
	local infoX = L.X + box + L.Pick(34, 50)
	local infoWidth = L.Pick(L.W * 0.65 - infoX, L.Right - infoX)
	local info = Kit.New("Frame", {
		Name = "Info",
		Position = UDim2.fromOffset(infoX, boxTop),
		Size = UDim2.fromOffset(infoWidth, box),
		Parent = content,
	})
	local over = Kit.Text({
		TextSize = L.Small,
		TextColor3 = Theme.Color.Muted,
		Size = UDim2.new(1, 0, 0, L.Pick(20, 30)),
		Parent = info,
	})
	local name = Fx.Headline(info, {
		Text = "X",
		Room = 28,
		Cap = L.Pick(44, 56),
		Width = infoWidth,
		Position = UDim2.fromOffset(0, L.Pick(58, 70)),
	})
	local blurb = Kit.Text({
		TextSize = L.Body,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(0, L.Pick(96, 112)),
		Size = UDim2.new(1, 0, 0, L.Pick(46, 34)),
		Parent = info,
	})
	local action = Kit.WordButton(info, {
		Text = "WAIT",
		Kind = "Primary",
		TextSize = L.Pick(30, 48),
		Width = L.Pick(270, 420),
		Height = L.Touch,
		Position = UDim2.fromOffset(0, L.Pick(148, 150)),
		Accent = Palette.Get(colour),
	})
	local status = Kit.Text({
		TextSize = L.Small,
		TextColor3 = Theme.Color.Muted,
		TextWrapped = true,
		TextYAlignment = if compact then Enum.TextYAlignment.Center else Enum.TextYAlignment.Top,
		Position = if compact then UDim2.fromOffset(450, 150) else UDim2.fromOffset(0, 206),
		Size = if compact then UDim2.new(1, -450, 0, L.Touch) else UDim2.new(1, 0, 0, 40),
		Parent = info,
	})

	-- What you already have on, so a choice can be compared with something.
	local outfit = {}
	if not compact then
		local outfitX = L.W * 0.7
		local list = Kit.New("Frame", {
			Name = "Outfit",
			Position = UDim2.fromOffset(outfitX, boxTop),
			Size = UDim2.fromOffset(L.Right - outfitX, box),
			Parent = content,
		})
		Kit.Rule(list, { Name = "Divide", Vertical = true, Width = box, Position = UDim2.fromOffset(-38, 0), Ground = Theme.Color.Surface })
		Kit.Text({ Text = "You have on", TextSize = L.Small, TextColor3 = Theme.Color.Muted, Size = UDim2.new(1, 0, 0, 22), Parent = list })
		for index, key in Cosmetics.Slots do
			outfit[key] = Kit.Text({
				Name = key,
				TextSize = L.Type("Label"),
				TextTruncate = Enum.TextTruncate.AtEnd,
				Position = UDim2.fromOffset(0, 34 + (index - 1) * 42),
				Size = UDim2.new(1, 0, 0, 32),
				Parent = list,
			})
		end
	end

	local function refresh()
		local worn = State.Profile and State.Profile.equipped or {}
		for key, label in outfit do
			local item = worn[key] and Cosmetics.Get(worn[key])
			label.Text = if item then item.name else "Nothing"
			label.TextColor3 = if key == slot then Theme.Color.Text else Theme.Color.Muted
		end
		local entry = entries[selected]
		if not entry then
			return
		end
		local state = Locker.Describe(entry, State.Profile)
		over.Text = if slot == "Title" then Players.LocalPlayer.DisplayName .. ", also known as" else ("%s %02d / %02d"):format(slot:upper(), selected, #entries)
		if waiting and waiting.id == entry.id and os.clock() < waiting.untilTime then
			action:SetText("ASKING")
			action:SetEnabled(false)
			status.Text = ""
			return
		end
		local armed = state.act == "Buy" and os.clock() < armedUntil
		action:SetText(if armed then "PRESS AGAIN " .. Fx.Commas(entry.price) else state.label)
		action:SetEnabled(state.act ~= nil)
		status.Text = if armed then "Last chance to keep them." else state.status
	end

	local dial
	local strokes = {} -- minor marks between the entries
	local spacing = L.Pick(158, 262)
	local needle = L.X + box * 0.5
	local perCell = 9

	local function change(index)
		selected = index
		armedUntil = 0
		local entry = entries[index]
		if not entry then
			return
		end
		name:SetText(if slot == "Title" then entry.value:upper() else entry.name:upper())
		name:Kick(16)
		name:SetColor(if slot == "Colour" then Palette.Get(entry.value) else Theme.Color.Text)
		blurb.Text = entry.blurb
		if slot == "Title" then
			views.Colour:Set(colour)
		else
			views[slot]:Set(entry.value)
		end
		refresh()
	end

	-- The dial itself.
	local strokeHolder = Kit.New("Frame", {
		Name = "Scale",
		ClipsDescendants = true,
		Position = UDim2.fromOffset(0, dialTop),
		Size = UDim2.fromOffset(L.W, dialHeight),
		Parent = content,
	})
	local gap = spacing / perCell
	for index = 1, math.ceil(L.W / gap) + 2 do
		strokes[index] = Kit.Line({ Size = UDim2.fromOffset(1, 10), BackgroundColor3 = Theme.Color.Rule, Parent = strokeHolder })
	end
	Kit.Line({
		Name = "Needle",
		Position = UDim2.fromOffset(needle - 1, 0),
		Size = UDim2.fromOffset(2, L.Pick(64, 66)),
		BackgroundColor3 = Palette.Get(colour),
		ZIndex = 3,
		Parent = strokeHolder,
	})
	local labelTop = L.Pick(66, 66)
	dial = Strip.new(content, {
		Name = "Dial",
		Position = UDim2.fromOffset(0, dialTop),
		Width = L.W,
		Height = dialHeight,
		Spacing = spacing,
		Needle = needle,
		Make = function(holder)
			return {
				tick = Kit.Line({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0), Size = UDim2.fromOffset(2, 30), Parent = holder }),
				name = Kit.Text({
					TextXAlignment = Enum.TextXAlignment.Center,
					TextWrapped = true,
					TextYAlignment = Enum.TextYAlignment.Top,
					Position = UDim2.new(0, 6, 0, labelTop),
					Size = UDim2.new(1, -12, 0, L.Pick(48, 56)),
					Parent = holder,
				}),
				mark = Kit.Text({
					TextSize = L.Small,
					TextColor3 = Theme.Color.Muted,
					TextXAlignment = Enum.TextXAlignment.Center,
					Position = UDim2.new(0, 0, 0, labelTop + L.Pick(50, 56)),
					Size = UDim2.new(1, 0, 0, L.Pick(20, 30)),
					Parent = holder,
				}),
			}
		end,
		Bind = function(cell, index)
			local entry = entries[index]
			local state = Locker.Describe(entry, State.Profile)
			-- The full forms of long titles are shown above; the dial only needs enough to recognise them.
			local short = entry.name:upper()
			if #short > 20 then
				short = short:sub(1, 18):gsub("%s+$", "") .. "..."
			end
			cell.name.Text = short
			cell.mark.Text = state.mark
			cell.state = state
			cell.priced = state.act == "Buy" or state.short == true
			cell.tint = if slot == "Colour" then Palette.Get(entry.value) else Theme.Color.Text
		end,
		Paint = function(cell, distance)
			local near = math.clamp(1 - math.abs(distance), 0, 1)
			cell.tick.Size = UDim2.fromOffset(2, 28 + near * 34)
			cell.tick.BackgroundColor3 = cell.tint
			cell.name.TextSize = math.floor(L.Pick(24, 40) + near * L.Pick(6, 5))
			local has = cell.state.on or cell.state.owned
			cell.name.TextColor3 = Fx.Mix(if has then Theme.Color.Text else Theme.Color.Muted, cell.tint, near)
			cell.mark.TextColor3 = if cell.state.on then Theme.Color.Text elseif cell.priced then Theme.Color.Currency else Theme.Color.Muted
		end,
		Moved = function(position)
			-- The minor marks are a spectrum that swells around the needle.
			local offset = position * spacing
			local first = math.floor((offset - needle) / gap)
			for index, stroke in strokes do
				local mark = first + index - 1
				local x = needle + mark * gap - offset
				local major = mark % perCell == 0
				stroke.Visible = not major and mark > 0 and mark < (#entries + 1) * perCell
				local close = math.exp(-((x - needle) / (spacing * 0.8)) ^ 2)
				stroke.Position = UDim2.fromOffset(math.floor(x), 0)
				stroke.Size = UDim2.fromOffset(1, 6 + Fx.Hash(mark) * 10 + close * 34 * Fx.Hash(mark + 40))
				stroke.BackgroundColor3 = Fx.Mix(Theme.Color.Rule, Theme.Color.Muted, close)
			end
		end,
		Changed = function(index)
			Fx.Sound("Tick")
			change(index)
		end,
	})

	local function choose(new)
		slot, Locker.Slot = new, new
		entries = Cosmetics.InSlot(slot)
		for key, tab in tabs do
			tab:SetActive(key == slot)
		end
		views.Colour.Instance.Visible = slot == "Colour" or slot == "Title"
		views.Steps.Instance.Visible = slot == "Steps"
		views.Effect.Instance.Visible = slot == "Effect"
		local index = 1
		local worn = State.Profile and State.Profile.equipped and State.Profile.equipped[slot]
		for at, entry in entries do
			if entry.id == worn then
				index = at
			end
		end
		dial:SetCount(#entries, index)
		change(index)
	end
	-- Titles share the plate, so its clock has to run for them too.
	views.Title = { Step = function(_, dt)
		views.Colour:Step(dt)
	end }
	for key, tab in tabs do
		tab.Pressed:Connect(function()
			if slot ~= key then
				Fx.Sound("Press")
				choose(key)
			end
		end)
	end

	action.Pressed:Connect(function()
		local entry = entries[selected]
		local state = Locker.Describe(entry, State.Profile)
		if state.act == "Equip" then
			Fx.Sound("Press")
			Net.Fire("Act", "Equip", { slot = slot, id = entry.id })
		elseif state.act == "Buy" then
			if os.clock() >= armedUntil then
				armedUntil = os.clock() + 3
				Fx.Sound("Tick")
				refresh()
				task.delay(3.05, function()
					if stage.Parent then
						refresh()
					end
				end)
				return
			end
			armedUntil = 0
			Fx.Sound("Press")
			Net.Fire("Act", "Buy", entry.id)
		else
			return
		end
		-- The answer is a new Profile. If none comes, offer the button again.
		waiting = { id = entry.id, untilTime = os.clock() + 3 }
		refresh()
		task.delay(3.05, function()
			if stage.Parent then
				refresh()
			end
		end)
	end)

	ctx.Maid:Give(State.ProfileChanged:Connect(function()
		if waiting then
			waiting = nil
			name:Kick(26)
			views.Colour.Grains:Shake(0.4)
		end
		dial:Rebind()
		refresh()
	end))
	ctx.Maid:Give(function()
		dial:Destroy()
	end)

	-- Real money only appears when the ids exist, and only next to the thing it is for.
	local products = State.Profile and State.Profile.products or {}
	local offers = {}
	for _, amount in { 500, 1500 } do
		if (products["Coins" .. amount] or 0) ~= 0 then
			table.insert(offers, amount)
		end
	end
	for index, amount in offers do
		local buy = Kit.WordButton(content, {
			Text = "+" .. Fx.Commas(amount) .. " COINS",
			TextSize = L.Pick(26, 42),
			Color = Theme.Color.Currency,
			Width = L.Pick(130, 220),
			Height = L.Touch,
			Align = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromOffset(L.Right - (#offers - index) * L.Pick(150, 250), L.Pick(144, 108)),
			Accent = Palette.Get(colour),
		})
		buy.Pressed:Connect(function()
			Net.Fire("Act", "BuyCoins", amount)
		end)
	end

	choose(slot)
	return {
		Focus = tabs[slot].Instance,
		Nudge = function(direction)
			dial:Nudge(direction)
		end,
	}
end

return Locker
