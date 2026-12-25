--!nonstrict
-- What the round came to: a school report on paper, marked in red pen, and your place in class chalked up beside it.
local GuiService = game:GetService("GuiService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Palette = require(Shared.Palette)
local Progression = require(Shared.Progression)
local Signal = require(Shared.Signal)
local Kit = require(script.Parent.Kit)
local Theme = require(script.Parent.Theme)
local Fx = require(script.Parent.Screens.Fx)

local Results = {
	Shown = false,
	ShownChanged = Signal.new(), -- (shown)
}

local FIRST_LINE = 0.8
local LINE_EVERY = 0.24
local FLOW = 1.4 -- seconds for the xp to run down the wire

local S
local gui, root
local message -- the sheet for the round that just ended
local span -- { from, to } xp totals
local death -- how this player went out: { cause, by }
local view
local voted = false
local age = 0

function Results:Init(services)
	S = services
	Fx.Audio = services.Audio
end

-- ---------------------------------------------------------------- words and sums

function Results.Suffix(place: number): string
	local tens, ones = place % 100, place % 10
	if tens >= 11 and tens <= 13 then
		return "TH"
	end
	return if ones == 1 then "ST" elseif ones == 2 then "ND" elseif ones == 3 then "RD" else "TH"
end

-- Xp totals before and after the round. The new Profile may land before or after the sheet, so the level decides.
function Results.Span(current: number, gained: number, level: number): (number, number)
	if Progression.Level(current + gained) == level then
		return current, current + gained
	end
	return math.max(0, current - gained), current
end

function Results.Headline(result, cause: string?, killer: string?): string
	if result.placement == 1 then
		return if (result.elims or 0) == 0 then "YOU NEVER TOUCHED ANYONE" else "YOU WERE THE QUIET ONE"
	elseif cause == "Listener" then
		return "IT HEARD YOU"
	elseif cause == "Circle" then
		return "YOU WANDERED OFF"
	elseif cause == "Strike" and killer then
		return killer:upper() .. " HEARD YOU"
	end
	return "SOMEBODY WAS QUIETER"
end

-- The small print: near miss, bet and badges, in that order.
function Results.Notes(result): { string }
	local notes = {}
	if result.nearMiss and result.nearMiss < 14 then
		table.insert(notes, ("%.1f studs from death. You may not have noticed."):format(result.nearMiss))
	end
	if result.predicted ~= nil then
		table.insert(notes, if result.predicted then "You called it. From the grave, but still." else "You bet on the wrong person.")
	end
	local names = {}
	for _, id in result.badges or {} do
		for _, badge in Progression.Badges do
			if badge.id == id then
				table.insert(names, badge.name)
			end
		end
	end
	if #names > 0 then
		table.insert(notes, (if #names == 1 then "New badge: " else "New badges: ") .. table.concat(names, ", ") .. ".")
	end
	return notes
end

local function plus(value: number): string
	return if value > 0 then "+" .. Fx.Commas(value) else ""
end

-- ---------------------------------------------------------------- the page

local function build(settled: boolean)
	local L = Fx.Layout()
	local result = message
	local total = math.max(result.total or 1, 1)
	local place = math.clamp(result.placement or total, 1, 99)
	local won = place == 1
	local heard = not won and death and death.cause == "Listener"
	local mine = Palette.Get(S.State.Me.colour)
	local chalk = if won then mine elseif heard then Palette.Listener else Theme.Color.Text
	local inked = Fx.Mix(mine, Palette.Ink, 0.42) -- chalk colours are too pale for paper

	local frame = Kit.New("Frame", { Name = "Results", Size = UDim2.fromScale(1, 1), Parent = root })
	view = { frame = frame, L = L, lines = {} }

	local paperX, paperY = L.Pick(36, 78), L.Pick(20, 8)
	local pad = L.Pick(34, 46)
	local left = paperX + pad
	local width = L.Pick(math.min(610, L.W * 0.47), 800)
	local paper = Kit.New("Frame", {
		Name = "Paper",
		Position = UDim2.fromOffset(paperX, paperY),
		Size = UDim2.fromOffset(width + pad * 2, L.H - paperY * 2),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.Color.Paper,
		ZIndex = 0,
		Parent = frame,
	})
	Kit.New("Frame", { Name = "Margin", Position = UDim2.fromOffset(pad - 14, 0), Size = UDim2.new(0, 2, 1, 0), BackgroundTransparency = 0.55, BackgroundColor3 = Theme.Color.Pen, Parent = paper })

	-- Your place in class, on the board beside the paper.
	local boardFrom = paperX + width + pad * 2
	local middle = boardFrom + (L.W - boardFrom) * 0.5
	local art = Kit.New("Frame", { Name = "Place", Size = UDim2.fromScale(1, 1), Parent = frame })
	local numeral = Fx.Headline(art, {
		Text = tostring(place),
		Cap = L.H * 0.52,
		Width = (L.W - boardFrom) * 0.5,
		Weight = 0.085,
		Position = UDim2.new(),
		Amp = if heard then 3 else 0,
		Color = chalk,
	})
	view.numeral = numeral
	numeral:Place(UDim2.fromOffset(middle - numeral.Width * 0.5 - L.Pick(24, 30), L.H * 0.5))
	local shoulder = middle + numeral.Width * 0.5 - L.Pick(4, 6)
	local suffix = Fx.Headline(art, {
		Text = Results.Suffix(place),
		Cap = L.Pick(54, 60),
		Position = UDim2.fromOffset(shoulder, L.H * 0.5 - numeral.Cap * 0.5 + L.Pick(27, 30)),
		Color = chalk,
	})
	Kit.Text({
		Name = "Heading",
		Text = "Place in class",
		TextSize = L.Pick(28, 40),
		TextColor3 = Theme.Color.Muted,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromOffset(middle, L.H * 0.5 - numeral.Cap * 0.5 - L.Pick(24, 22)),
		Size = UDim2.fromOffset(L.W - boardFrom, L.Pick(32, 44)),
		Parent = art,
	})
	Kit.Text({
		Name = "Of",
		Text = ("out of %d"):format(total),
		TextSize = L.Pick(28, 40),
		TextColor3 = Theme.Color.Muted,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(middle, L.H * 0.5 + numeral.Cap * 0.5 + L.Pick(24, 22)),
		Size = UDim2.fromOffset(L.W - boardFrom, L.Pick(32, 44)),
		Parent = art,
	})
	if not settled then
		numeral:Write(0.5, 0.25)
		suffix:Write(0.25, 0.7)
	end

	local headX = L.Pick(left, L.HeadX)
	if not L.Compact then
		-- What the school printed, as opposed to what somebody wrote on it.
		for index, text in { "SCHOOL REPORT", "ROUND " .. tostring(S.State.Round.round or 1) } do
			Kit.Text({
				Name = "Printed" .. index,
				FontFace = Kit.Print,
				Text = text,
				TextSize = 16,
				TextColor3 = Theme.Color.PaperMuted,
				TextXAlignment = if index == 1 then Enum.TextXAlignment.Left else Enum.TextXAlignment.Right,
				Position = UDim2.fromOffset(left, paperY + 18),
				Size = UDim2.fromOffset(width, 20),
				Parent = frame,
			})
		end
	end
	local killer = death and death.by and S.State.RosterEntry(death.by)
	view.title = Fx.Headline(frame, {
		Text = Results.Headline(result, death and death.cause, killer and killer.name),
		Cap = L.Pick(38, 42),
		Width = left + width - headX,
		Position = UDim2.fromOffset(headX, L.Pick(92, 48)),
		Color = Theme.Color.Pen,
		Ground = Theme.Color.Paper,
		Weight = 0.105,
	})

	local winnerTop = L.Pick(130, 80)
	local sigilSize = L.Pick(34, 40)
	local winner = Kit.New("Frame", {
		Name = "Winner",
		Position = UDim2.fromOffset(headX, winnerTop),
		Size = UDim2.fromOffset(left + width - headX, sigilSize),
		Parent = frame,
	})
	local line
	if won then
		line = ("%d went in. You came out."):format(total)
	elseif result.winner then
		line = (result.winnerName or "Somebody") .. " won. You did not."
	else
		line = "Nobody won. That takes effort."
	end
	if result.winner then
		local colour = math.max(1, result.winnerColour or 1)
		Kit.Sigil(winner, { Size = sigilSize, Count = 46, Grain = L.Pick(1.8, 2.6), Colour = colour, Color = Fx.Mix(Palette.Get(colour), Palette.Ink, 0.42) })
	end
	Kit.Text({
		Text = line,
		TextSize = L.Pick(25, 34),
		TextColor3 = Theme.Color.PaperText,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(if result.winner then sigilSize + 14 else 0, 0),
		Size = UDim2.new(1, -sigilSize - 14, 1, 0),
		Parent = winner,
	})

	-- Bottom up: button, wire, small print, total. The bill takes what is left.
	local buttonTop = L.H - paperY - L.Touch - L.Pick(16, 10)
	local wireTop = buttonTop - L.Pick(48, 46)
	local notes = Results.Notes(result)
	local noteLine = L.Pick(24, 33)
	local notesTop = wireTop - math.max(1, #notes) * noteLine - L.Pick(8, 0)
	local totalHeight = L.Pick(40, 42)
	local billTop = winnerTop + sigilSize + L.Pick(18, 8)
	local count = math.max(1, #result.lines)
	local pitch = math.min(if won then L.Pick(32, 36) else L.Pick(40, 46), (notesTop - totalHeight - 10 - billTop) / count)
	local coinsAt, xpAt = width - L.Pick(130, 180), width
	local cell = L.Pick(110, 170)

	local bill = Kit.New("Frame", {
		Name = "Bill",
		Position = UDim2.fromOffset(left, billTop),
		Size = UDim2.fromOffset(width, pitch * count),
		Parent = frame,
	})
	local textSize = math.floor(math.min(L.Pick(26, 34), pitch * L.Pick(0.78, 0.9)))
	local function amounts(parent, y, height, size)
		local made = {}
		for index, x in { coinsAt, xpAt } do
			made[index] = Kit.Text({
				TextSize = size,
				TextXAlignment = Enum.TextXAlignment.Right,
				TextColor3 = if index == 1 then Theme.Color.PaperText else Theme.Color.PaperMuted,
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromOffset(x, y),
				Size = UDim2.fromOffset(cell, height),
				Parent = parent,
			})
		end
		return made
	end
	for index, entry in result.lines do
		local y = (index - 1) * pitch
		local made = amounts(bill, y, pitch, textSize)
		Kit.Line({ Name = "Feint", Position = UDim2.fromOffset(0, y + pitch - 1), BackgroundColor3 = Theme.Color.PaperRule, Parent = bill })
		view.lines[index] = {
			entry = entry,
			label = Kit.Text({
				Text = entry.label,
				TextSize = textSize,
				TextColor3 = Theme.Color.PaperText,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Position = UDim2.fromOffset(0, y),
				Size = UDim2.fromOffset(coinsAt - cell, pitch),
				Visible = false,
				Parent = bill,
			}),
			coins = made[1],
			xp = made[2],
		}
	end
	local totalTop = billTop + pitch * count + 6
	local sum = Kit.New("Frame", {
		Name = "Total",
		Position = UDim2.fromOffset(left, totalTop),
		Size = UDim2.fromOffset(width, totalHeight),
		Parent = frame,
	})
	Kit.Rule(sum, { Width = width, Color = Theme.Color.PaperText, Ground = Theme.Color.Paper })
	view.total = amounts(sum, 6, totalHeight - 6, L.Pick(34, 40))
	view.total[2].TextColor3 = Theme.Color.PaperText

	-- The rest of the form is ruled and empty, as they come.
	local gap = L.Pick(34, 42)
	for y = totalTop + totalHeight + gap, notesTop - 10, gap do
		Kit.Line({ Name = "Feint", Position = UDim2.fromOffset(left, y), Size = UDim2.fromOffset(width, 1), BackgroundColor3 = Theme.Color.PaperRule, BackgroundTransparency = 0.35, Parent = frame })
	end

	-- The winner's figure is stamped on the bill like a seal, in whatever space the bill leaves.
	local sealTop = totalTop + totalHeight + 8
	local sealSize = math.min(notesTop - sealTop - 8, 260)
	if won and sealSize >= 80 then
		view.sand = Fx.Grains(frame, {
			Size = sealSize,
			Count = 150,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromOffset(left + width, sealTop),
		})
		view.sand:SetColour(S.State.Me.colour, settled)
		view.sand:SetColor(inked)
	end

	view.notes = {}
	for index, text in notes do
		view.notes[index] = Kit.Text({
			Name = "Note",
			Text = text,
			TextSize = L.Pick(21, 30),
			TextColor3 = Theme.Color.PaperMuted,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.fromOffset(left, notesTop + (index - 1) * noteLine),
			Size = UDim2.fromOffset(width, noteLine),
			Visible = false,
			Parent = frame,
		})
	end

	-- The xp wire: a pulse runs down it and what it leaves behind stays lit.
	local wire = Kit.New("Frame", {
		Name = "Wire",
		Position = UDim2.fromOffset(left, wireTop),
		Size = UDim2.fromOffset(width, 40),
		Parent = frame,
	})
	local run = width - L.Pick(176, 230)
	Kit.Line({ Position = UDim2.fromOffset(0, 20), Size = UDim2.fromOffset(run, 1), BackgroundColor3 = Theme.Color.PaperRule, Parent = wire })
	Kit.Line({ Position = UDim2.fromOffset(run, 10), Size = UDim2.fromOffset(2, 21), BackgroundColor3 = Theme.Color.PaperMuted, Parent = wire })
	view.run = run
	view.wire = Kit.Trace(wire, { Size = UDim2.fromOffset(run, 40), Points = 50, Thickness = L.Pick(3, 4), Color = inked })
	view.level = Fx.Headline(wire, {
		Text = "LEVEL 1",
		Cap = L.Pick(26, 34),
		Width = width - run - 16,
		Position = UDim2.fromOffset(run + 16, 20),
		Color = Theme.Color.PaperText,
		Ground = Theme.Color.Paper,
	})

	view.rematch = Kit.WordButton(frame, {
		Name = "Rematch",
		Text = "REMATCH",
		Kind = "Primary",
		LabelColor = Theme.Color.Paper,
		Ground = Theme.Color.Paper,
		TextSize = L.Pick(32, 50),
		Width = L.Pick(170, 270),
		Height = L.Touch,
		Position = UDim2.fromOffset(left, buttonTop),
		Accent = Theme.Color.PaperText,
	})
	view.rematch.Pressed:Connect(function()
		if not voted then
			voted = true
			Net.Fire("Act", "Rematch")
			Fx.Sound("Press")
			Results:_rematch()
		end
	end)
	view.wait = Kit.Text({
		Name = "Next",
		TextSize = L.Pick(21, 30),
		TextColor3 = Theme.Color.PaperMuted,
		TextWrapped = true,
		Position = UDim2.fromOffset(left + L.Pick(190, 296), buttonTop),
		Size = UDim2.fromOffset(width - L.Pick(190, 296), L.Touch - 2),
		Parent = frame,
	})
	Results:_rematch()
	if not settled then
		Fx.Settle(frame)
		view.title:Write(0.6, 0.35)
	end
end

-- Who still has to agree. The server may or may not count the votes for us.
function Results:_rematch()
	if not view then
		return
	end
	local round = S.State.Round
	local people = 0
	for _, entry in round.roster do
		if not entry.isBot then
			people += 1
		end
	end
	view.rematch:SetActive(voted)
	view.rematch:SetText(if voted then "ASKED" else "REMATCH")
	if round.rematch and round.rematch > 0 then
		view.vote = ("%d of %d want another."):format(round.rematch, math.max(people, round.rematch))
	elseif voted then
		view.vote = if people <= 1 then "Granted. You are the only one here." else ("Now the other %d have to agree."):format(people - 1)
	else
		view.vote = "Quicker, if everyone asks."
	end
end

local function finale(): number
	return FIRST_LINE + #message.lines * LINE_EVERY + 0.15
end

-- Everything on the page is a function of `age`, so a resized window can pick up where it was.
local function animate(dt: number, clock: number)
	local coins, xp = 0, 0
	for index, line in view.lines do
		local t = (age - FIRST_LINE - (index - 1) * LINE_EVERY) / 0.3
		local shown = t > 0
		if shown ~= line.label.Visible then
			line.label.Visible = shown
			if shown and age - dt <= FIRST_LINE + (index - 1) * LINE_EVERY then
				Fx.Sound(if line.entry.coins > 0 then "Coin" else "Tick")
			end
		end
		if shown then
			local part = math.clamp(t, 0, 1)
			local lineCoins = math.floor(line.entry.coins * part + 0.5)
			local lineXp = math.floor(line.entry.xp * part + 0.5)
			coins += lineCoins
			xp += lineXp
			if line.part ~= part then
				line.part = part
				line.coins.Text = plus(lineCoins)
				line.xp.Text = if lineXp > 0 then plus(lineXp) .. " xp" else ""
			end
		end
	end
	if view.coins ~= coins or view.xp ~= xp then
		view.coins, view.xp = coins, xp
		view.total[1].Text = Fx.Commas(coins)
		view.total[2].Text = Fx.Commas(xp) .. " xp"
	end
	local start = finale()
	for index, note in view.notes do
		note.Visible = age > start + (index - 1) * 0.35
	end

	-- The pulse travels, the lit length follows it, and a full wire strikes the level.
	local t = math.clamp((age - start) / FLOW, 0, 1)
	local eased = 1 - (1 - t) ^ 3
	local level, into, need = Progression.Level(span.from + (span.to - span.from) * eased)
	if view.shownLevel ~= level then
		if view.shownLevel then
			view.level:Kick(60)
			view.numeral:Kick(50)
			Fx.Sound("Level")
		end
		view.shownLevel = level
		view.level:SetText("LEVEL " .. level)
	end
	local fill = math.clamp(into / need, 0, 1)
	view.wire.Path.Visible = fill > 0.004
	if fill > 0.004 then
		view.wire.Instance.Size = UDim2.fromOffset(view.run * fill, 40)
		local moving = if t > 0 and t < 1 then 1 else 0
		view.pulse = (view.pulse or 0) + (moving - (view.pulse or 0)) * math.min(1, dt * 6)
		local pulse = view.pulse
		local cycles = math.max(2, math.floor(fill * 26))
		view.wire:Draw(function(x)
			local front = math.exp(-((1 - x) * fill * 9) ^ 2)
			return math.sin(x * math.pi * cycles - clock * 22) * math.sin(math.min(1, (1 - x) * 14) * math.pi * 0.5) * (0.1 + pulse * (0.25 + front * 0.65))
		end)
	end

	-- A winner's number has a pulse.
	if message.placement == 1 and age % 1.15 < dt then
		view.numeral:Kick(if Kit.ReducedFlash then 6 else 20)
		if view.sand and age > 2 then
			view.sand:Shake(0.12)
		end
	end

	local round = S.State.Round
	local left = math.max(0, (round.endsAt or 0) - S.State.Now())
	local text = view.vote .. " Lobby in " .. Kit.Clock(left) .. "."
	if view.wait.Text ~= text then
		view.wait.Text = text
	end
end

-- ---------------------------------------------------------------- when

function Results:_show()
	if self.Shown or not message or S.State.Round.phase ~= "Results" then
		return
	end
	self.Shown = true
	age, voted = 0, false
	gui.Enabled = true
	self.Backdrop.BackgroundTransparency = 1
	Kit.Tween(self.Backdrop, 0.35, { BackgroundTransparency = 0.05 })
	build(false)
	if S.Input then
		S.Input.MenuOpen = true
		if S.Input.Device == "Gamepad" then
			GuiService.SelectedObject = view.rematch.Instance
		end
	end
	Fx.Sound(if message.placement == 1 then "Win" else "Lose")
	self.ShownChanged:Fire(true)
end

function Results:_hide()
	message, death = nil, nil
	if not self.Shown then
		return
	end
	self.Shown = false
	local old = view
	view = nil
	if S.Input then
		S.Input.MenuOpen = false
	end
	if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(old.frame) then
		GuiService.SelectedObject = nil
	end
	old.numeral:Kick(120)
	Fx.Scatter(old.frame, function()
		if not self.Shown then
			gui.Enabled = false
		end
	end)
	Kit.Tween(self.Backdrop, 0.35, { BackgroundTransparency = 1 })
	self.ShownChanged:Fire(false)
end

function Results:Start()
	gui, root = Kit.Screen("Results", 30)
	gui.Enabled = false
	self.Backdrop = Kit.New("Frame", {
		Name = "Backdrop",
		BackgroundColor3 = Theme.Color.Surface,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 0,
		Active = true,
		Parent = root,
	})
	S.State.ResultsReady:Connect(function(result)
		message = result
		local current = S.State.Profile and S.State.Profile.xp or 0
		local from, to = Results.Span(current, result.xp or 0, result.level or 1)
		span = { from = from, to = to }
		self:_show()
	end)
	S.State.Eliminated:Connect(function(elim)
		if elim.id == S.State.Me.id then
			death = elim
		end
	end)
	S.State.RoundChanged:Connect(function(round, previous)
		if round.phase == "Drop" and previous ~= "Drop" then
			death = nil
		end
		if round.phase == "Results" then
			self:_show()
			self:_rematch()
		elseif self.Shown or round.phase == "Lobby" or round.phase == "Waiting" then
			self:_hide()
		end
	end)
	Kit.Resized:Connect(function()
		if view then
			view.frame:Destroy()
			build(true)
		end
	end)
end

function Results:Step(dt)
	if view then
		age += dt
		animate(dt, os.clock())
	end
end

return Results
