--!nonstrict
-- Who wins the most. First place is enormous, and everybody after it matters less, visibly.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)
local Net = require(Shared.Net)
local Kit = require(script.Parent.Parent.Kit)
local Fx = require(script.Parent.Fx)

local Boards = { Title = "BOARDS" }

local ROWS = 9
local CACHE = 45
local TABS = { { "Global", "EVERYONE" }, { "Friends", "FRIENDS" }, { "Here", "THIS SERVER" } }

local cache = {} -- [which] = { at, rows }

-- Keeps the first rows, and always keeps you: if you are further down you take the last line.
function Boards.Trim(rows, limit: number)
	local out = {}
	local shown = false
	for rank, row in rows do
		if rank <= limit then
			table.insert(out, { rank = rank, name = row.name, value = row.wins, you = row.you })
			shown = shown or row.you == true
		elseif row.you and not shown then
			out[limit] = { rank = rank, name = row.name, value = row.wins, you = true }
		end
	end
	return out
end

local function here(State)
	local rows = {}
	for _, entry in State.Round.roster do
		table.insert(rows, { name = entry.name, wins = entry.level or 1, you = entry.id == State.Me.id, colour = entry.colour })
	end
	table.sort(rows, function(a, b)
		if a.wins ~= b.wins then
			return a.wins > b.wins
		end
		return a.name < b.name
	end)
	return rows
end

function Boards.Open(ctx)
	local L, State, content = ctx.Layout, ctx.State, ctx.Content
	local tint = Palette.Get(State.Me.colour)
	local which
	local asked = 0

	local tabTop = L.Pick(144, 104)
	local tabs = {}
	local x = L.X
	for _, entry in TABS do
		local width = L.Pick(#entry[2] * 13 + 16, #entry[2] * 22 + 20)
		tabs[entry[1]] = Kit.WordButton(content, {
			Text = entry[2],
			TextSize = L.Pick(28, 48),
			Width = width,
			Height = L.Touch,
			Position = UDim2.fromOffset(x, tabTop),
			Accent = tint,
		})
		x += width + L.Pick(26, 40)
	end

	-- Heights fall away quickly: 1st, 2nd, 3rd, then a list.
	local top = tabTop + L.Touch + L.Pick(12, 6)
	local room = L.Bottom - top
	local weights = { 4.4, 2.7, 1.8, 1, 1, 1, 1, 1, 1 }
	local sum = 0
	for _, weight in weights do
		sum += weight
	end
	local unit = room / sum
	local width = L.Pick(math.min(640, L.W * 0.52), L.Right - L.X)
	local gutter = L.Pick(112, 170) -- numerals live here, the big ones hard against the edge of the screen
	local rows = {}
	local y = top
	for index = 1, ROWS do
		local height = unit * weights[index]
		local row = Kit.New("Frame", {
			Name = "Rank" .. index,
			Position = UDim2.fromOffset(L.X, y),
			Size = UDim2.fromOffset(width, height),
			Visible = false,
			Parent = content,
		})
		local size = math.min(100, height * 0.62)
		local entry = { frame = row, height = height }
		if index <= 3 then
			entry.numeral = Fx.Headline(row, {
				Text = tostring(index),
				Room = 2,
				Cap = height * 0.9,
				Position = UDim2.fromOffset(L.Pick(6 - L.X, 0), height * 0.5),
				Slices = 22 - index * 4,
				Amp = 3 - index * 0.6,
			})
		else
			entry.rank = Kit.Text({
				FontFace = Kit.MonoBold,
				TextSize = math.min(L.Pick(20, 28), height * 0.9),
				TextColor3 = Palette.Ash,
				TextXAlignment = Enum.TextXAlignment.Right,
				Size = UDim2.new(0, gutter - 26, 1, 0),
				Parent = row,
			})
		end
		entry.name = Kit.Text({
			FontFace = Kit.Display,
			TextSize = math.floor(if index <= 3 then size else math.min(height * 0.95, L.Pick(28, 36))),
			TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.fromOffset(gutter, 0),
			Size = UDim2.new(1, -gutter - L.Pick(170, 240), 1, 0),
			Parent = row,
		})
		entry.value = Kit.Text({
			FontFace = Kit.MonoBold,
			TextSize = math.floor(math.clamp(height * 0.4, L.Pick(18, 26), L.Pick(40, 52))),
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.new(0, L.Pick(170, 240), 1, 0),
			Parent = row,
		})
		rows[index] = entry
		y += height
	end

	-- One line and a trace while the server thinks, or when it has nothing to say.
	local notice = Kit.New("Frame", {
		Name = "Notice",
		Position = UDim2.fromOffset(L.X, top + L.Pick(30, 40)),
		Size = UDim2.fromOffset(width, L.Pick(190, 230)),
		Parent = content,
	})
	local noticeText = Kit.Text({ TextSize = L.Mono, TextWrapped = true, Size = UDim2.new(1, 0, 0, L.Pick(46, 70)), Parent = notice })
	local noticeTrace = Kit.Trace(notice, { Position = UDim2.fromOffset(0, L.Pick(54, 76)), Size = UDim2.new(1, 0, 0, 40), Points = 50, Color = Palette.Ash })
	local retry = Kit.WordButton(notice, {
		Text = "ASK AGAIN",
		TextSize = L.Pick(32, 48),
		Width = L.Pick(150, 240),
		Height = L.Touch,
		Position = UDim2.fromOffset(0, L.Pick(110, 130)),
		Accent = tint,
	})
	local busy = false
	Kit.OnStep(notice, function(_, clock)
		if not notice.Visible then
			return
		end
		local energy = if busy then 0.7 else 0.03
		noticeTrace:Draw(function(at)
			return math.sin(at * 40 + clock * 9) * math.sin(at * 13 - clock * 4) * math.sin(at * math.pi) * energy
		end)
	end)

	local function say(text: string, waiting: boolean, again: boolean)
		busy = waiting
		notice.Visible = true
		noticeText.Text = text
		retry.Instance.Visible = again
		for _, row in rows do
			row.frame.Visible = false
		end
	end

	local function show(list, suffix)
		notice.Visible = false
		busy = false
		local trimmed = Boards.Trim(list, ROWS)
		for index, row in rows do
			local entry = trimmed[index]
			row.frame.Visible = entry ~= nil
			if entry then
				local shade = if entry.you then tint else Palette.Bone
				if row.numeral then
					row.numeral:SetText(tostring(entry.rank))
					row.numeral:SetColor(shade)
					row.numeral:Kick(30 / index)
				else
					row.rank.Text = tostring(entry.rank)
					row.rank.TextColor3 = if entry.you then tint else Palette.Ash
				end
				row.name.Text = entry.name:upper()
				row.name.TextColor3 = shade
				row.value.Text = suffix(entry.value)
				row.value.TextColor3 = if index <= 3 then shade else Palette.Ash
			end
		end
	end

	local function wins(value)
		return if value == 1 then "1 win" else Fx.Commas(value) .. " wins"
	end

	local function answer(list)
		local scored = false
		for _, row in list do
			scored = scored or (row.wins or 0) > 0
		end
		if not scored then
			say(
				if which == "Friends" then "None of your friends has won. Neither have you." else "Nobody has won anything yet. The record is zero.",
				false,
				false
			)
		else
			show(list, wins)
		end
	end

	local function choose(new: string, force: boolean?)
		which = new
		asked += 1
		local mine = asked
		for key, tab in tabs do
			tab:SetActive(key == new)
		end
		if new == "Here" then
			show(here(State), function(level)
				return "level " .. level
			end)
			return
		end
		local kept = cache[new]
		if kept and not force and os.clock() - kept.at < CACHE then
			answer(kept.rows)
			return
		end
		say(if new == "Friends" then "Asking around about your friends." else "Asking the school records.", true, false)
		task.spawn(function()
			local ok, list = pcall(function()
				return Net.Get("Query"):InvokeServer("Board", new)
			end)
			if ok and type(list) == "table" then
				cache[new] = { at = os.clock(), rows = list }
			end
			-- The player may have moved on, or closed the page, while the server was thinking.
			if mine ~= asked or not notice.Parent then
				return
			end
			if ok and type(list) == "table" then
				answer(list)
			else
				say("No answer. The records office is pretending to be shut.", false, true)
			end
		end)
	end

	for key, tab in tabs do
		tab.Pressed:Connect(function()
			if which ~= key then
				Fx.Sound("Press")
				choose(key)
			end
		end)
	end
	retry.Pressed:Connect(function()
		choose(which, true)
	end)
	ctx.Maid:Give(State.RoundChanged:Connect(function()
		if which == "Here" then
			choose("Here")
		end
	end))
	ctx.Maid:Give(function()
		asked += 1
	end)
	choose("Global")

	local order = {}
	for index, entry in TABS do
		order[index] = entry[1]
	end
	return {
		Focus = tabs.Global.Instance,
		Nudge = function(direction)
			local at = table.find(order, which) or 1
			choose(order[(at - 1 + direction) % #order + 1])
		end,
	}
end

return Boards
