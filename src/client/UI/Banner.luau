--!nonstrict
--[[
	The loud moments. Every line of a banner is cut to the same width, like wood type locked in a frame, and the frame fits
	inside a 9:16 crop of the screen because that is where clips end up. One at a time; the rest wait or go stale.
]]
local TextService = game:GetService("TextService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Chladni = require(Shared.Chladni)
local Config = require(Shared.Config)
local Modifiers = require(Shared.Modifiers)
local Palette = require(Shared.Palette)
local Kit = require(script.Parent.Kit)
local Hud = require(script.Parent.Hud)

local S
local Banner = {}

local LINES = 3
local SIZE = 100 -- lines are set at this size and scaled to the column
local EM = 0.675 -- letter size as a part of TextSize, which counts the whole line height
local CAP_TOP, CAP_HEIGHT = 0.255, 0.55 -- where capitals sit inside a line, as parts of TextSize
local GAP = 18
local SAND = 150
local ENTER, LEAVE = 0.14, 0.34
local LIVE = { Hunt = true, Silence = true, Overtime = true }

-- Rough widths of the headline face in ems, used until the engine has measured the real ones.
local WIDTHS = {
	I = 0.27, J = 0.3, M = 0.66, W = 0.74, L = 0.4, E = 0.41, F = 0.39, T = 0.42, S = 0.49, Y = 0.48,
	["1"] = 0.37, ["."] = 0.23, [" "] = 0.2, ["'"] = 0.2, [","] = 0.23,
}

local measured = {} -- [text] = width in pixels at SIZE

function Banner.Estimate(text: string): number
	local ems = 0
	for _, code in utf8.codes(text) do
		local char = utf8.char(code)
		ems += WIDTHS[char] or (if code > 0x2E80 then 1 else 0.51)
	end
	return math.max(ems, 0.3) * SIZE * EM
end

function Banner.Width(text: string): number
	return measured[text] or Banner.Estimate(text)
end

local function ordinal(n: number): string
	local last, teens = n % 10, n % 100
	if teens >= 11 and teens <= 13 then
		return n .. "th"
	end
	return n .. (if last == 1 then "st" elseif last == 2 then "nd" elseif last == 3 then "rd" else "th")
end
Banner.Ordinal = ordinal

-- Player names come from outside, so odd bytes must not break the width loop.
local function clean(name): string
	local text = tostring(name or "SOMEBODY")
	return if utf8.len(text) then text:upper() else "SOMEBODY"
end

--[[
	Turns lines of text into scales and offsets. Each line fills `width`, is no taller than its own `cap`,
	and the whole block shrinks together if it is taller than `height`.
]]
function Banner.Lockup(lines, width: number, height: number)
	local placed, total = {}, 0
	for index, line in lines do
		local scale = width / Banner.Width(line.fit or line.text)
		scale = math.min(scale, (line.cap or 190) / (SIZE * CAP_HEIGHT))
		placed[index] = { scale = scale }
		total += scale * SIZE * CAP_HEIGHT + (if index > 1 then GAP else 0)
	end
	local squeeze = math.min(1, height / math.max(total, 1))
	local y = 0
	for _, entry in placed do
		entry.scale *= squeeze
		entry.y = y - entry.scale * SIZE * CAP_TOP
		y += entry.scale * SIZE * CAP_HEIGHT + GAP * squeeze
	end
	return placed, y - GAP * squeeze
end

-- ---------------------------------------------------------------- queue

-- entry: { key, lines, note?, hold, place = "High"|"Low", colour? (sigil), priority?, stale? }
function Banner:Push(entry)
	entry.born = os.clock()
	entry.priority = entry.priority or 1
	for index = #self._queue, 1, -1 do
		if self._queue[index].key == entry.key then
			table.remove(self._queue, index)
		end
	end
	table.insert(self._queue, entry)
end

function Banner:_waiting(key: string): boolean
	for _, entry in self._queue do
		if entry.key == key then
			return true
		end
	end
	return false
end

-- Cuts the current banner short and forgets everything waiting.
function Banner:Clear()
	table.clear(self._queue)
	if self._now and self._now.leaving == nil then
		self._now.leaving = 0
	end
end

function Banner:Current()
	return self._now
end

function Banner:_next()
	local best
	for index = #self._queue, 1, -1 do
		local entry = self._queue[index]
		if os.clock() - entry.born > (entry.stale or 4) then
			table.remove(self._queue, index)
		elseif not best or entry.priority >= self._queue[best].priority then
			best = index
		end
	end
	return if best then table.remove(self._queue, best) else nil
end

-- ---------------------------------------------------------------- drawing

function Banner:_measure(entry)
	for _, line in entry.lines do
		local text = line.fit or line.text
		if measured[text] == nil then
			task.spawn(function()
				local params = Instance.new("GetTextBoundsParams")
				params.Text = text
				params.Font = Kit.Display
				params.Size = SIZE
				params.Width = 4000
				local ok, bounds = pcall(TextService.GetTextBoundsAsync, TextService, params)
				if ok and typeof(bounds) == "Vector2" and bounds.X > 4 then
					measured[text] = bounds.X
					if self._now == entry then
						self:_place(entry)
					end
				end
			end)
		end
	end
end

function Banner:_place(entry)
	local size = Hud.Canvas()
	local k = Hud.TypeScale()
	local _, _, _, insetBottom = Hud.Insets()
	local width = math.min(size.Y * 9 / 16 * 0.93, size.X * 0.88)
	local sand = if entry.colour then math.min(230, size.Y * 0.3) else 0
	-- During the replay the picture owns the middle of the screen, so captions keep to the bottom third.
	local low = entry.place == "Low"
	local room = size.Y * (if low then 0.3 elseif entry.colour then 0.3 else 0.46)
	local placed, height = Banner.Lockup(entry.lines, width, room)
	local noteHeight = 44 * k
	local top
	if low then
		top = size.Y - insetBottom - height - 24 - (if entry.note and entry.note ~= "" then 26 * k else 0)
	else
		top = size.Y * (if entry.colour then 0.2 else 0.22) + (if sand > 0 then sand + 26 else 0)
	end
	self.Block.Position = UDim2.fromOffset((size.X - width) / 2, top)
	self.Block.Size = UDim2.fromOffset(width, height)
	for index, slit in self.Lines do
		local spot = placed[index]
		slit.Instance.Visible = spot ~= nil
		if spot then
			slit.scale.Scale = spot.scale
			slit.Instance.Position = UDim2.fromOffset(0, spot.y)
			-- Distortion is in unscaled pixels, so big lines need less of it to look equally disturbed.
			slit.even = 1 / spot.scale
		end
	end
	self.String.Instance.Position = UDim2.fromOffset(0, height + 6)
	self.String.Instance.Size = UDim2.fromOffset(width, 26)
	self.Note.Position = UDim2.fromOffset(0, height + 32)
	self.Note.Size = UDim2.fromOffset(width, noteHeight)
	self.Note.TextSize = 15 * k
	self.Plate.Size = UDim2.fromOffset(sand, sand)
	self.Plate.Position = UDim2.fromOffset(0, -sand - 26)
end

function Banner:_show(entry)
	self._now = entry
	entry.age, entry.leaving = 0, nil
	self.Block.Visible = true
	self:_place(entry)
	self:_measure(entry)
	for index, slit in self.Lines do
		local line = entry.lines[index]
		if line then
			slit:SetText(line.text)
			slit:SetColor(line.color or Palette.Bone)
			slit:SetTransparency(1)
			for _, label in slit._labels do
				label.TextStrokeColor3 = if entry.lit then Palette.Bone else Palette.Void
			end
			slit:Kick(130 * slit.even)
		end
	end
	self.Note.Text = entry.note or ""
	-- With the lights on, type is ink on a wall instead of light in the dark.
	self.Note.TextColor3 = if entry.lit then Palette.Ink else Palette.Bone
	self.Note.TextStrokeColor3 = if entry.lit then Palette.Bone else Palette.Void
	self.String:SetColor(Hud.Dim(entry.accent or Palette.Bone, 0.7))
	self._ring = 1
	self._tear.Value, self._tear.Velocity, self._tear.Target = 0, 0, 0
	self.Plate.Visible = entry.colour ~= nil
	if entry.colour then
		self:_pour(entry.colour)
	end
	if S.Audio and S.Audio.UI then
		S.Audio:UI("Banner")
	end
end

-- Grains start thrown across the plate and are shaken towards the still lines of the winner's figure.
function Banner:_pour(colour: number)
	local mode = (Palette.Players[colour] or Palette.Players[1]).mode
	local points = Chladni.Points(mode[1], mode[2], SAND)
	local color = Palette.Get(colour)
	for index, grain in self._sand do
		local point = points[(index - 1) % #points + 1]
		grain.to = Vector2.new(0.5 + point.X * 0.48, 0.5 + point.Y * 0.48)
		grain.from = Vector2.new(math.random() * 1.5 - 0.25, math.random() * 1.5 - 0.25)
		grain.lag = math.random() * 0.35
		grain.seed = math.random() * 90
		grain.dot.BackgroundColor3 = color
		grain.dot.BackgroundTransparency = 0
	end
	self._settle.Value, self._settle.Velocity, self._settle.Target = 0, 0, 1
	self._poured = false
end

function Banner:_stepSand(dt, clock)
	if self._poured then
		return
	end
	local settle = self._settle:Step(dt)
	for _, grain in self._sand do
		local t = math.clamp((settle - grain.lag) / (1 - grain.lag), 0, 1)
		local hop = (1 - t) * 0.06
		local at = grain.from:Lerp(grain.to, t)
		grain.dot.Position = UDim2.fromScale(
			at.X + math.noise(grain.seed, clock * 14) * hop,
			at.Y + math.noise(clock * 14, grain.seed) * hop
		)
	end
	self._poured = settle > 0.998
end

function Banner:_setAlpha(alpha: number)
	for _, slit in self.Lines do
		if slit.Instance.Visible then
			slit:SetTransparency(1 - alpha)
			for _, label in slit._labels do
				label.TextStrokeTransparency = 1 - alpha * 0.6
			end
		end
	end
	self.Note.TextTransparency = 1 - alpha
	if self.Plate.Visible and self._now and self._now.leaving then
		for _, grain in self._sand do
			grain.dot.BackgroundTransparency = 1 - alpha
		end
	end
	self._alpha = alpha
end

function Banner:Step(dt)
	local clock = os.clock()
	self:_stepToast(dt)
	self:_watchForWaking()
	if not self._now then
		local entry = self:_next()
		if not entry then
			return
		end
		self:_show(entry)
	end
	local entry = self._now
	entry.age += dt
	if entry.count then
		entry.count(entry, dt)
	end
	if entry.leaving == nil and entry.age > entry.hold then
		entry.leaving = 0
	end
	local alpha
	if entry.leaving then
		entry.leaving += dt
		alpha = 1 - math.clamp(entry.leaving / LEAVE, 0, 1)
		self._tear.Target = if Kit.ReducedFlash then 12 else 90
	else
		alpha = math.clamp(entry.age / ENTER, 0, 1)
	end
	local tear = self._tear:Step(dt)
	for index, slit in self.Lines do
		local rest = 1.6
		if index == 2 and entry.count then
			rest = if entry.frozen then 0.3 else 5
		end
		slit.Amp = (rest + tear) * slit.even
	end
	if alpha ~= self._alpha then
		self:_setAlpha(alpha)
	end

	self._ring *= math.exp(-dt * 2.4)
	local ring = self._ring * alpha
	self.String:Draw(function(x)
		return math.sin(x * math.pi) * math.sin(x * math.pi * 9) * math.sin(clock * 38) * ring
	end)
	self.String:SetColor(Hud.Dim(entry.accent or Palette.Bone, alpha * 0.7))
	if entry.colour then
		self:_stepSand(dt, clock)
	end
	if entry.leaving and entry.leaving >= LEAVE then
		self._now = nil
		self._alpha = nil
		self.Block.Visible = false
	end
end

-- ---------------------------------------------------------------- toast: one line, on the left

function Banner:_layoutToast()
	local k = Hud.TypeScale()
	local left, top = Hud.Insets()
	local _, _, _, bottom = Hud.Insets()
	local size = Hud.Canvas()
	-- In a round the bottom belongs to the trace and the top left is empty. In the menus it is the other way round,
	-- and the line blanks out whatever it crosses, like a strip of tape.
	local phase = S.State.Round.phase
	local playing = S.State.Me.state ~= "Lobby" and (phase == "Drop" or LIVE[phase] == true) or S.State.Me.state == "Tutorial"
	self.Toast.BackgroundTransparency = if playing then 1 else 0
	self.Toast.Position = UDim2.fromOffset(left + 40, if playing then top + math.max(76, 66 / Kit.Scale) else size.Y - bottom - 40 * k)
	self.Toast.Size = UDim2.fromOffset(math.min(820 * k, size.X - left - 80), 30 * k)
	self.ToastTitle.TextSize = 21 * k
	self.ToastBody.TextSize = 14 * k
	self.ToastTitle.Size = UDim2.new(1, 0, 1, -4)
	self._toastK = k
end

function Banner:_stepToast(dt)
	local now = self._toastNow
	if not now then
		now = table.remove(self._toasts, 1)
		if not now then
			return
		end
		self._toastNow = now
		now.age = 0
		self:_layoutToast()
		self.Toast.Visible = true
		self.ToastTitle.Text = clean(now.title)
		self.ToastBody.Text = now.body or ""
		local offset = Banner.Estimate(self.ToastTitle.Text) * self.ToastTitle.TextSize / SIZE + 18 * self._toastK
		self.ToastBody.Position = UDim2.fromOffset(offset, 3)
		self.ToastBody.Size = UDim2.new(1, -offset, 1, -4)
		self.ToastTitle.TextColor3 = if now.kind == "Error" then Palette.Hazard else Palette.Bone
		self._toastLine.Value, self._toastLine.Target = 0, 1
	end
	now.age += dt
	local life = 4.2
	if now.age > life then
		self._toastLine.Target = 0
	end
	local drawn = math.clamp(self._toastLine:Step(dt), 0, 1)
	self.ToastLine.Size = UDim2.new(drawn, 0, 0, 1)
	local alpha = if now.age > life then drawn else math.clamp(now.age / 0.2, 0, 1)
	self.ToastTitle.TextTransparency = 1 - alpha
	self.ToastBody.TextTransparency = 1 - alpha
	if now.age > life and drawn < 0.01 then
		self._toastNow = nil
		self.Toast.Visible = false
	end
end

-- ---------------------------------------------------------------- what is worth announcing

local function line(text, color, cap, fit)
	return { text = text, color = color, cap = cap, fit = fit }
end

function Banner:_wake(heard: boolean)
	if self._awake then
		return
	end
	self._awake = true
	if S.State.Me.state == "Tutorial" then
		return
	end
	self:Push({
		key = "Awake",
		lines = { line("IT IS", Palette.Listener), line("AWAKE", Palette.Listener) },
		accent = Palette.Listener,
		note = if heard then "It hears better than you do." else "Somewhere you could not hear.",
		hold = 2.3,
		priority = 3,
	})
end

-- The first scream may be out of earshot. The clock still gives it away.
function Banner:_watchForWaking()
	if self._awake or not self._wakesAt or not LIVE[S.State.Round.phase] then
		return
	end
	if S.State.Now() > self._wakesAt then
		self:_wake(false)
	end
end

function Banner:_eliminated(elim)
	local state = S.State
	if not LIVE[state.Round.phase] or state.Me.state == "Tutorial" then
		return
	end
	self._dead[elim.id] = true
	local over = elim.alive ~= nil and elim.alive <= 1
	if elim.id == state.Me.id then
		local by = elim.by and state.RosterEntry(elim.by)
		local name, color, note
		if elim.cause == "Listener" then
			name, color = "THE LISTENER", Palette.Listener
			note = if by and by.id ~= elim.id then `{by.name} led it to you.` else "It heard you."
		elseif elim.cause == "Circle" then
			name, color, note = "THE CIRCLE", Palette.Bone, "You were told to return."
		elseif by then
			name, color = clean(by.name), Palette.Get(by.colour)
			note = "You were easy to find."
		else
			return
		end
		local total = state.Round.total or 0
		if elim.alive and total > 0 then
			note ..= ` {ordinal(elim.alive + 1)} of {total}.`
		end
		self:Clear()
		self:Push({
			key = "Dead",
			lines = { line("ELIMINATED BY", Palette.Bone, 60), line(name, color, 150) },
			accent = color,
			note = note,
			hold = if over then 1.1 else 2.8, -- the winner is waiting
			priority = 5,
		})
	elseif elim.alive == 2 and not over then
		self:Push({
			key = "Two",
			lines = { line("TWO"), line("LEFT") },
			note = if state.Me.state == "Alive" then "You, and somebody who can hear you." else "Neither of them is you.",
			hold = 1.8,
			priority = 2,
		})
	end
	if over then
		-- With nobody left standing, whoever fell last outlived the rest. The server scores it the same way.
		self:_announceWinner(if elim.alive == 0 then state.RosterEntry(elim.id) else self:_survivor())
	end
end

-- The roster arrives a moment after the elimination, so our own list of the dead is checked too.
function Banner:_survivor()
	local found
	for _, entry in S.State.Round.roster do
		if entry.alive and not self._dead[entry.id] then
			if found then
				return nil
			end
			found = entry
		end
	end
	return found
end

function Banner:_announceWinner(winner)
	if self._winner then
		return
	end
	if not winner then
		self._winner = {
			key = "Winner",
			lines = { line("NOBODY"), line("LEFT") },
			note = "The building wins.",
			hold = 2.6,
			priority = 4,
			stale = 20,
		}
		self:Push(self._winner)
		return
	end
	local color = Palette.Get(winner.colour)
	self._winner = {
		key = "Winner",
		lines = { line(clean(winner.name), color, 130), line("HEARD IT ALL", Palette.Bone, 70) },
		colour = winner.colour,
		accent = color,
		note = if winner.id == S.State.Me.id then "Last one standing. You, somehow." else "Last one standing.",
		hold = 2.3, -- the first clip rolls about two and a half seconds after the last elimination
		priority = 4,
		stale = 20,
	}
	self:Push(self._winner)
end

function Banner:_roundChanged(round, previous)
	local phase = round.phase
	if phase == previous then
		return
	end
	if S.State.Me.state == "Tutorial" then
		self._awake = true
		return
	end
	if phase == "Drop" then
		self:Clear()
		self._awake, self._wakesAt, self._winner = false, nil, nil
		table.clear(self._dead)
		local rule = Modifiers.Resolve(round.modifier)
		self:Push({
			key = "Drop",
			lines = { line("FIND"), line("EACH OTHER") },
			note = `{rule.name}. {rule.blurb}`,
			hold = 3,
			stale = 3,
		})
	elseif phase == "Hunt" then
		local rule = Modifiers.Resolve(round.modifier)
		self._wakesAt = round.endsAt - Config.Phase.Hunt + Config.Listener.SleepTime * rule.listenerSleep + 1.5
		self._awake = S.State.Now() > self._wakesAt -- joined late: old news
		if self._now and self._now.key == "Drop" then
			self:Clear()
		end
	elseif phase == "Silence" and LIVE[previous] then
		self:Push({
			key = "Silence",
			lines = { line("FINAL"), line("SILENCE") },
			note = "The circle is closing. They can hear your heart.",
			hold = 2.5,
			priority = 3,
		})
	elseif phase == "Overtime" then
		self:Push({ key = "Overtime", lines = { line("OVER"), line("TIME") }, note = "No floor left. Somebody has to go.", hold = 2.2, priority = 3 })
	elseif phase == "Replay" then
		self:_announceWinner(self:_survivor())
	elseif phase == "Results" or phase == "Lobby" or phase == "Waiting" then
		self:Clear()
	end
end

-- ---------------------------------------------------------------- replay captions

local function nameIn(clip, id): (string, Color3)
	for _, actor in clip.actors or {} do
		if actor.id == id then
			return clean(actor.name), Palette.Get(actor.colour)
		end
	end
	if id == 255 then
		return "THE LISTENER", Palette.Listener
	end
	return "SOMEBODY", Palette.Bone
end

-- Gap between the two bodies (skin to skin, as the server measures it) at a moment of the clip.
function Banner.GapAt(clip, t: number): number?
	local before, after
	for _, frame in clip.frames or {} do
		if frame.t <= t then
			before = frame
		else
			after = frame
			break
		end
	end
	before = before or after
	if not before then
		return nil
	end
	after = after or before
	local alpha = if after.t > before.t then math.clamp((t - before.t) / (after.t - before.t), 0, 1) else 0
	local function where(frame, id)
		for _, body in frame.e do
			if body.id == id then
				return body.pos
			end
		end
		return nil
	end
	local function gap(frame)
		local a, b = where(frame, clip.a), where(frame, clip.b)
		return if a and b then math.max(0, (a - b).Magnitude - Config.Body.Radius * 2) else nil
	end
	local first, last = gap(before), gap(after)
	if not first or not last then
		return first or last
	end
	return first + (last - first) * alpha
end

function Banner:_clip(clip)
	-- A winner cut off by the first clip gets the rest of the time after it.
	if self._now and self._now.key ~= "Winner" then
		self._cutShort = self._cutShort or self:_waiting("Winner")
	elseif self._now then
		self._cutShort = self._now.age < 1.6
	end
	self:Clear()
	if clip.kind == "NearMiss" then
		local name, color = nameIn(clip, clip.a)
		local final = ("%.1f"):format(clip.distance or 0)
		self:Push({
			key = "Clip",
			clip = clip,
			lines = {
				line(name, Palette.Ink, 26),
				line(final, Palette.Ink, 124, if #final > 3 then "00.0" else "0.0"),
				line("STUDS FROM DEATH", Palette.Ink, 60),
			},
			accent = color,
			place = "Low",
			lit = true,
			hold = 60, -- the end of the clip takes it down
			priority = 6,
			count = function(entry, dt)
				if entry.frozen then
					return
				end
				-- The number runs with the picture until the closest moment, then stops dead.
				entry.at = if S.Replay and type(S.Replay.Time) == "number" then S.Replay.Time else (entry.at or 0) + dt
				local gap = Banner.GapAt(clip, math.min(entry.at, clip.focus or math.huge))
				if gap then
					self:_setNumber(entry, math.max(gap, clip.distance or 0))
				end
			end,
		})
	else
		local killer, color = nameIn(clip, clip.b or clip.a)
		self:Push({
			key = "Clip",
			clip = clip,
			lines = if clip.b then { line("FINAL", Palette.Ink), line("KILL", Palette.Ink) } else { line("LAST", Palette.Ink), line("ONE OUT", Palette.Ink) },
			accent = color,
			note = self:_finalNote(clip, killer),
			place = "Low",
			lit = true,
			hold = 2.2,
			priority = 6,
		})
	end
end

function Banner:_finalNote(clip, killer): string
	local victim = nameIn(clip, clip.a)
	return if clip.b and clip.b ~= clip.a then `{killer} found {victim}.` else ""
end

function Banner:_setNumber(entry, value: number)
	local text = ("%.1f"):format(value)
	if entry.number ~= text then
		entry.number = text
		self.Lines[2]:SetText(text)
	end
end

function Banner:_focus(clip)
	local entry = self._now
	if not entry or entry.clip ~= clip or clip.kind ~= "NearMiss" then
		return
	end
	entry.frozen = true
	self:_setNumber(entry, clip.distance or 0)
	self.Lines[2]._kick = 0 -- it shook all the way in; now it has to be read
	self._ring = 1
end

-- ----------------------------------------------------------------

function Banner:Init(services)
	S = services
	self._queue, self._toasts, self._dead = {}, {}, {}
	self._ring = 0
	self._tear = Kit.Spring(0, 1.5, 1)
	self._settle = Kit.Spring(0, 0.75, 1)
	self._toastLine = Kit.Spring(0, 2, 1)
	self._poured = true
	self._awake = true
end

function Banner:Start()
	local gui, root = Kit.Screen("Banner", 30)
	self.Gui = gui
	self.Block = Kit.New("Frame", { Name = "Block", Visible = false, Parent = root })
	self.Lines = {}
	for index = 1, LINES do
		local slit = Kit.Slit(self.Block, { Text = "", TextSize = SIZE, Width = 1100, Slices = 20, Amp = 1.6 })
		slit.scale = Instance.new("UIScale")
		slit.scale.Parent = slit.Instance
		slit.even = 1
		-- A headline nobody can see should not move sixty strips every frame.
		local update = slit._update
		slit._update = function(this, dt, clock)
			if self._now and this.Instance.Visible then
				update(this, dt, clock)
			end
		end
		self.Lines[index] = slit
	end
	self.String = Kit.Trace(self.Block, { Points = 46, Thickness = 1.5 })
	self.Note = Hud.Label({ TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, Parent = self.Block })
	self.Plate = Kit.New("Frame", { Name = "Plate", Visible = false, Parent = self.Block })
	self._sand = {}
	for index = 1, SAND do
		self._sand[index] = {
			dot = Kit.Line({ Size = UDim2.fromOffset(3, 3), AnchorPoint = Vector2.new(0.5, 0.5), Parent = self.Plate }),
		}
	end

	self.Toast = Kit.New("Frame", { Name = "Toast", BackgroundColor3 = Palette.Void, Visible = false, Parent = root })
	self.ToastTitle = Hud.Label({ FontFace = Kit.Display, Parent = self.Toast })
	self.ToastBody = Hud.Label({ TextColor3 = Palette.Ash, TextTruncate = Enum.TextTruncate.AtEnd, Parent = self.Toast })
	self.ToastLine = Kit.Line({ AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), BackgroundColor3 = Palette.Ash, Parent = self.Toast })
	self:_layoutToast()

	local state = S.State
	state.RoundChanged:Connect(function(round, previous)
		self:_roundChanged(round, previous)
	end)
	state.Eliminated:Connect(function(elim)
		self:_eliminated(elim)
	end)
	state.NoiseHeard:Connect(function(event)
		if event.k == Config.Noise.Scream and LIVE[state.Round.phase] then
			self:_wake(true)
		end
	end)
	state.MeChanged:Connect(function(me)
		if me.state == "Tutorial" then -- menu advice is stale the moment you walk in
			table.clear(self._toasts)
			if self._toastNow then
				self._toastNow.age = math.max(self._toastNow.age, 4.2)
			end
		end
	end)
	state.Toast:Connect(function(toast)
		if #self._toasts < 5 then
			table.insert(self._toasts, { kind = toast.kind, title = toast.title, body = toast.body })
		end
	end)
	if S.Replay then
		if S.Replay.ClipStarted then
			S.Replay.ClipStarted:Connect(function(clip)
				self:_clip(clip)
			end)
		end
		if S.Replay.ClipEnded then
			S.Replay.ClipEnded:Connect(function(clip)
				if self._now and self._now.clip == clip then
					self:Clear()
				end
				if self._cutShort and self._winner and S.State.Round.phase == "Replay" then
					self._cutShort = false
					self._winner.leaving = nil
					self:Push(self._winner)
				end
			end)
		end
		local focus = S.Replay.Focus
		if type(focus) == "table" and focus.Connect then
			focus:Connect(function(clip)
				self:_focus(clip)
			end)
		end
	end
	Kit.Resized:Connect(function()
		self:_layoutToast()
		if self._now then
			self:_place(self._now)
		end
	end)
end

return Banner
