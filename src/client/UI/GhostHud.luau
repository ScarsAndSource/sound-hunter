--!nonstrict
--[[
	The dead see everything and may do almost nothing. Bets on the right edge, lies in the bottom left, the time on top.
	All of it stays at the edges: the map in the middle is the point.
]]
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Palette = require(Shared.Palette)
local Kit = require(script.Parent.Kit)
local Theme = require(script.Parent.Theme)
local Hud = require(script.Parent.Hud)

local S
local GhostHud = { Shown = false }

local LIVE = { Hunt = true, Silence = true, Overtime = true }
local ROWS = Config.Players.MaxActors
local CLOSED_FOR = 3 -- seconds the "too late" line stays up
local COUNT = { [0] = "NO", "ONE", "TWO", "THREE", "FOUR", "FIVE" }
local HOW = {
	Keyboard = "Click the floor. It will sound like feet.",
	Gamepad = "A, at the centre. It will sound like feet.",
	Touch = "Tap the floor. It will sound like feet.",
}

-- What the betting column should be showing. Pure, so it can be tested.
function GhostHud.Ledger(round, me: number, predicted: number?)
	local living = {}
	local pick
	for _, entry in round.roster do
		if entry.id == predicted then
			pick = entry
		end
		if entry.alive and entry.id ~= me then
			table.insert(living, entry)
		end
	end
	if predicted then
		if not pick or not pick.alive then
			return "Lost", if pick then { pick } else {}
		end
		return "Placed", { pick }
	elseif round.phase == "Hunt" then
		return if #living >= 2 then "Open" else "Closed", living
	end
	return "Closed", {}
end

local TITLES = {
	Open = ("WHO WINS?  +%d"):format(Config.Ghost.PredictReward),
	Placed = "YOUR BET",
	Lost = "YOUR BET IS DEAD",
	Closed = "BETS ARE CLOSED",
}

function GhostHud:_buildRow(index)
	local word = Kit.WordButton(self.Bets, {
		Name = "Bet" .. index,
		Text = "",
		TextSize = 22,
		Align = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Accent = Palette.Bone,
	})
	local sigil = Kit.Sigil(word.Instance, { Size = 32, Count = 80, Grain = 1.6, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, -4) })
	local row = { word = word, sigil = sigil, x = Kit.Spring(1, 2.6, 0.85), y = Kit.Spring(0, 3, 1), entry = nil }
	word.Pressed:Connect(function()
		self:_bet(row)
	end)
	return row
end

function GhostHud:_bet(row)
	if self._ledger ~= "Open" or not row.entry then
		return
	end
	-- Shown at once; the server's answer arrives as Self.predicted.
	self._picked = row.entry.id
	Net.Fire("Act", "Predict", row.entry.id)
	self:_refresh()
end

function GhostHud:_refresh()
	local ledger, entries = GhostHud.Ledger(S.State.Round, S.State.Me.id, S.State.Self.predicted or self._picked)
	if ledger ~= self._ledger then
		self._ledger = ledger
		self._ledgerAt = os.clock()
		self.BetTitle.Text = TITLES[ledger]
	end
	local wanted = {}
	for _, entry in entries do
		wanted[entry.id] = entry
	end
	-- A name keeps its row while it lives, so nothing moves under a finger that is about to press.
	for _, row in self._rows do
		local entry = row.entry and wanted[row.entry.id]
		if entry then
			row.entry = entry
			wanted[entry.id] = nil
		else
			row.leaving = row.entry ~= nil
			row.entry = nil
		end
	end
	for _, entry in entries do
		if wanted[entry.id] then
			for _, row in self._rows do
				if not row.entry then
					row.entry = entry
					row.leaving = false
					row.x.Value, row.x.Velocity = 1, 0
					break
				end
			end
		end
	end
	local place = 0
	for _, row in self._rows do
		local entry = row.entry
		row.word:SetEnabled(entry ~= nil and ledger == "Open")
		row.word.Instance.Selectable = entry ~= nil and ledger == "Open"
		row.word:SetActive(entry ~= nil and ledger == "Placed")
		if entry then
			row.y.Target = place
			place += 1
			row.word:SetText(entry.name:upper())
			row.word.Label.TextTransparency = if ledger == "Lost" then 0.6 else 0
			row.sigil:SetTransparency(if ledger == "Lost" then 0.7 else 0)
			if row.colour ~= entry.colour or row.mode ~= Palette.Mode then
				row.colour, row.mode = entry.colour, Palette.Mode
				row.sigil:SetColour(entry.colour)
			end
		end
	end
end

function GhostHud:_layout()
	local size = Hud.Canvas()
	local k = Hud.TypeScale()
	local left, _, right, bottom = Hud.Insets()
	self._k = k
	self._rowHeight = math.max(48, 45 / Kit.Scale)
	self._betsWidth = 250 * k
	self.Bets.Size = UDim2.fromOffset(self._betsWidth, size.Y)
	self.Bets.Position = UDim2.fromOffset(size.X - right - 40, 0)
	self.BetTitle.Size = UDim2.fromOffset(self._betsWidth, 24 * k)
	self.BetTitle.TextSize = Theme.Type.Small[1] * k
	for _, row in self._rows do
		row.word.Instance.Size = UDim2.fromOffset(self._betsWidth, self._rowHeight)
		row.word.Label.TextSize = 27 * k
		row.word.Label.Size = UDim2.new(1, -46 * k, 1, -8)
		row.sigil.Instance.Size = UDim2.fromOffset(32 * k, 32 * k)
	end
	self.Clock.TextSize = Theme.Type.Label[1] * k
	self.Clock.Size = UDim2.fromOffset(300 * k, 28 * k)
	self.Clock.Position = UDim2.new(0.5, 0, 0, 14 * k)

	self._liesAt = Vector2.new(left + 40, size.Y - bottom - 34)
	self.Lies.Size = UDim2.fromOffset(460 * k, 70 * k)
	self.LieCount.TextSize = 32 * k
	self.LieCount.Position = UDim2.fromOffset(0, 0)
	self.LieCount.Size = UDim2.fromOffset(240 * k, 32 * k)
	self.LieHow.TextSize = Theme.Type.Small[1] * k
	self.LieHow.Position = UDim2.fromOffset(0, 50 * k)
	self.LieHow.Size = UDim2.fromOffset(460 * k, 22 * k)
	for index, wave in self._waves do
		wave.trace.Instance.Size = UDim2.fromOffset(74 * k, 18 * k)
		wave.trace.Instance.Position = UDim2.fromOffset((index - 1) * 88 * k, 32 * k)
	end
	self._storeyAt = Vector2.new(left + 40, self._liesAt.Y - 84 * k)
	self.Storey.Instance.Size = UDim2.fromOffset(150 * k, self._rowHeight)
	self.Storey.Label.TextSize = 27 * k
	self.Watch.Size = UDim2.fromOffset(350 * k, self._rowHeight)
	self._watchAt = Vector2.new(size.X / 2, size.Y - bottom - 22)
	self.WatchName.TextSize = 27 * k
	for _, arrow in { self.Previous, self.Next } do
		arrow.Label.TextSize = 26 * k
		arrow.Instance.Size = UDim2.fromOffset(self._rowHeight, self._rowHeight)
	end
end

function GhostHud:Init(services)
	S = services
	self._show = Kit.Spring(0, 1.8, 1)
	self._ledger, self._ledgerAt = nil, 0
	self._closed = Kit.Spring(0, 1.6, 1)
	self._device = "Keyboard"
	self._fakes = 0
end

function GhostHud:Start()
	local gui, root = Kit.Screen("GhostHud", 11)
	self.Gui = gui
	self.Clock = Hud.Label({ Name = "Clock", AnchorPoint = Vector2.new(0.5, 0), TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = Palette.Ash, Parent = root })
	self.Bets = Kit.New("Frame", { Name = "Bets", AnchorPoint = Vector2.new(1, 0), Parent = root })
	self.BetTitle = Hud.Label({ TextColor3 = Palette.Ash, TextXAlignment = Enum.TextXAlignment.Right, AnchorPoint = Vector2.new(1, 0), Parent = self.Bets })
	self._rows = {}
	for index = 1, ROWS do
		self._rows[index] = self:_buildRow(index)
	end

	self.Lies = Kit.New("Frame", { Name = "Lies", AnchorPoint = Vector2.new(0, 1), Parent = root })
	self.LieCount = Hud.Label({ Parent = self.Lies })
	self.LieHow = Hud.Label({ TextColor3 = Palette.Ash, Parent = self.Lies })
	self._waves = {}
	for index = 1, Config.Ghost.Fakes do
		self._waves[index] = {
			trace = Kit.Trace(self.Lies, { Points = 24, Thickness = 2.5 }),
			power = Kit.Spring(0, 2.4, 0.8),
		}
	end

	self.Watch = Kit.New("Frame", { Name = "Watch", AnchorPoint = Vector2.new(0.5, 1), Visible = false, Parent = root })
	self.WatchName = Hud.Label({ TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1), Parent = self.Watch })
	self.Previous = Kit.WordButton(self.Watch, { Name = "Previous", Text = "<", TextSize = 26, Width = 48, Align = Enum.TextXAlignment.Center, Accent = Palette.Bone })
	self.Next = Kit.WordButton(self.Watch, { Name = "Next", Text = ">", TextSize = 26, Width = 48, Align = Enum.TextXAlignment.Center, Accent = Palette.Bone, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0) })
	-- Keyboards and pads have keys for this; a thumb only has this word.
	self.Storey = Kit.WordButton(root, { Name = "Storey", Text = "FLOOR 1", TextSize = 22, Width = 130, AnchorPoint = Vector2.new(0, 1), Accent = Palette.Bone })
	self.Storey.Pressed:Connect(function()
		local ghost = S.Ghost
		if ghost and ghost.SetLevel then
			local before = ghost.Level
			ghost:SetLevel(before + 1)
			if ghost.Level == before then
				ghost:SetLevel(1)
			end
		end
	end)
	self.Previous.Pressed:Connect(function()
		self:_cycle(-1)
	end)
	self.Next.Pressed:Connect(function()
		self:_cycle(1)
	end)

	local function device()
		self._device = S.Input and S.Input.Device or "Keyboard"
		self:_layout()
	end
	if S.Input and S.Input.DeviceChanged then
		S.Input.DeviceChanged:Connect(device)
	end
	device()
	Kit.Resized:Connect(function()
		self:_layout()
	end)
	local function refresh()
		if self.Shown then
			self:_refresh()
		end
	end
	S.State.RoundChanged:Connect(refresh)
	S.State.SelfChanged:Connect(refresh)
	S.State.SettingsChanged:Connect(refresh)
	gui.Enabled = false
end

function GhostHud:_living()
	local list = {}
	for _, entry in S.State.Round.roster do
		if entry.alive and entry.id ~= S.State.Me.id then
			table.insert(list, entry)
		end
	end
	return list
end

-- nil is the free camera; the cycle passes through it once per lap.
function GhostHud:_cycle(step: number)
	if not (S.Ghost and S.Ghost.Follow) then
		return
	end
	local list = self:_living()
	local at = 0
	for index, entry in list do
		if entry.id == S.Ghost.Following then
			at = index
		end
	end
	at = (at + step) % (#list + 1)
	S.Ghost:Follow(if at == 0 then nil else list[at].id)
end

function GhostHud:_stepBets(dt, away)
	local size = Hud.Canvas()
	local ledger = self._ledger
	local since = os.clock() - self._ledgerAt
	local closing = (ledger == "Closed" or ledger == "Lost") and since > CLOSED_FOR
	local shown = 0
	for _, row in self._rows do
		if row.entry then
			shown += 1
		end
	end
	local top = math.max(70 * self._k, (size.Y - shown * self._rowHeight) / 2)
	self._closed.Target = if closing then 1 else 0
	local shut = self._closed:Step(dt)
	local slide = (away + shut) * (self._betsWidth + 80)
	self.BetTitle.Position = UDim2.new(1, slide, 0, top - 30 * self._k)
	for index, row in self._rows do
		row.x.Target = if row.entry then 0 else 1
		local x = row.x:Step(dt)
		-- Names arrive one after another, like strings being hung.
		row.word.Instance.Visible = x < 0.98
		row.word.Instance.Position = UDim2.new(1, slide + x * (self._betsWidth + 80) * (1 + index * 0.12), 0, top + row.y:Step(dt) * self._rowHeight)
	end
end

function GhostHud:_stepLies(dt, clock, away)
	local fakes = S.State.Self.fakes or 0
	if fakes ~= self._fakes then
		if fakes < self._fakes then
			self._spentAt = clock
			local wave = self._waves[fakes + 1]
			if wave then
				wave.power:Kick(9) -- the lie rings once as it leaves
			end
		end
		self._fakes = fakes
		self.LieCount.Text = `{COUNT[fakes] or fakes} {if fakes == 1 then "LIE" else "LIES"} LEFT`
	end
	local waiting = self._spentAt ~= nil and clock - self._spentAt < Config.Ghost.FakeCooldown
	local how = if fakes <= 0 then "Now you may only watch." elseif waiting then "Let the last one fade." else HOW[self._device]
	if how ~= self._how then
		self._how = how
		self.LieHow.Text = how
	end
	for index, wave in self._waves do
		local owned = index <= fakes
		wave.power.Target = if not owned then 0 elseif waiting then 0.2 else 0.62
		local power = wave.power:Step(dt)
		if power > 0.005 or not wave.flat then
			wave.flat = power <= 0.005
			wave.trace:Draw(function(x)
				return math.clamp(math.sin(x * math.pi) * math.sin(x * 21 + clock * 7 + index) * power, -1, 1)
			end)
			wave.trace:SetColor(Hud.Dim(Palette.Bone, 0.25 + math.clamp(power, 0, 1)))
		end
	end
	self.Lies.Position = UDim2.fromOffset(self._liesAt.X, self._liesAt.Y + away * 160 * self._k)
end

function GhostHud:_stepClock()
	local round = S.State.Round
	local text = `{Kit.Clock(round.endsAt - S.State.Now())}   {round.alive} LEFT`
	if text ~= self._clock then
		self._clock = text
		self.Clock.Text = text
	end
end

function GhostHud:_stepWatch(away)
	local ghost = S.Ghost
	local level = ghost and ghost.Level
	if level ~= self._storey then
		self._storey = level
		self.Storey:SetText(`FLOOR {level or 1}`)
	end
	self.Storey.Instance.Visible = level ~= nil
	self.Storey.Instance.Position = UDim2.fromOffset(self._storeyAt.X - away * 300 * self._k, self._storeyAt.Y)
	local can = ghost ~= nil and type(ghost.Follow) == "function"
	self.Watch.Visible = can
	self.Watch.Position = UDim2.fromOffset(self._watchAt.X, self._watchAt.Y + away * 200 * self._k)
	if not can then
		return
	end
	local entry = ghost.Following and S.State.RosterEntry(ghost.Following)
	local text = if entry then entry.name:upper() else "WATCHING EVERYONE"
	if text ~= self._watching then
		self._watching = text
		self.WatchName.Text = text
	end
	self.WatchName.TextColor3 = if entry then Palette.Get(entry.colour) else Palette.Ash
end

function GhostHud:Step(dt)
	local wanted = S.State.Me.state == "Ghost" and LIVE[S.State.Round.phase] == true
	if wanted and not self.Shown then
		-- The sand of your own death gets a moment first.
		self._waitUntil = os.clock() + 1.4
		self._picked = nil
		self._ledger = nil
		self._fakes = -1
		self._spentAt = nil
		self.Shown = true
		self:_refresh()
	end
	self.Shown = wanted
	local open = wanted and os.clock() > (self._waitUntil or 0)
	self._show.Target = if open then 1 else 0
	local show = self._show:Step(dt)
	self.Gui.Enabled = show > 0.01
	if not self.Gui.Enabled then
		return
	end
	local away = 1 - show
	self:_stepBets(dt, away)
	self:_stepLies(dt, os.clock(), away)
	self:_stepWatch(away)
	self:_stepClock()
	self.Clock.TextTransparency = math.clamp(away, 0, 1)
end

return GhostHud
