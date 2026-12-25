--!nonstrict
--[[
	The loud moments, scratched across the dark. Every line of a banner has the same width, and the block fits inside a 9:16
	crop of the screen because that is where clips end up. With the lights on they sit on a black slip instead.
	One at a time; the rest wait or go stale.
]]
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Chladni = require(Shared.Chladni)
local Config = require(Shared.Config)
local Modifiers = require(Shared.Modifiers)
local Palette = require(Shared.Palette)
local Alphabet = require(script.Parent.Alphabet)
local Kit = require(script.Parent.Kit)
local Theme = require(script.Parent.Theme)
local Hud = require(script.Parent.Hud)

local S
local Banner = {}

local LINES = 3
local SIZE = 100 -- lines are set at this size and scaled to the column
local CAP_TOP, CAP_HEIGHT = 0.255, 0.55 -- where capitals sit inside a line, as parts of TextSize
local GAP = 22
local SAND = 150
local ENTER, LEAVE = 0.14, 0.34
local LIVE = { Hunt = true, Silence = true, Overtime = true }

-- Width of a line in pixels when it is set at SIZE.
function Banner.Width(text: string): number
	return Alphabet.Measure(text) * SIZE * CAP_HEIGHT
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

function Banner:_place(entry)
	local size = Hud.Canvas()
	local k = Hud.TypeScale()
	local _, _, _, insetBottom = Hud.Insets()
	local width = math.min(size.Y * 9 / 16 * 0.93, size.X * 0.88)
	local sand = if entry.colour then math.min(230, size.Y * 0.3) else 0
	-- During the replay the picture owns the middle of the screen, so captions keep to the bottom third.
	local low = entry.place == "Low"
	if low then
		width *= 0.74 -- a caption, not a poster: the people are what the replay is about
	end
	local room = size.Y * (if low then 0.21 elseif entry.colour then 0.3 else 0.46)
	local placed, height = Banner.Lockup(entry.lines, width, room)
	local noteHeight = 48 * k
	local top
	if low then
		top = size.Y - insetBottom - height - 54 - (if entry.note and entry.note ~= "" then 30 * k else 0)
	else
		top = size.Y * (if entry.colour then 0.2 else 0.22) + (if sand > 0 then sand + 26 else 0)
	end
	self.Block.Position = UDim2.fromOffset((size.X - width) / 2, top)
	self.Block.Size = UDim2.fromOffset(width, height)
	for index, word in self.Lines do
		local spot = placed[index]
		word.Instance.Visible = spot ~= nil
		if spot then
			word:SetCap(spot.scale * SIZE * CAP_HEIGHT)
			word.Instance.Position = UDim2.fromOffset(0, spot.y + spot.scale * SIZE * CAP_TOP)
		end
	end
	local margin = 26
	local noted = if entry.note and entry.note ~= "" then 58 * k else 34
	self.Slip.Position = UDim2.fromOffset(-margin, -margin)
	self.Slip.Size = UDim2.fromOffset(width + margin * 2, height + margin + noted)
	self.String.Instance.Position = UDim2.fromOffset(0, height + 6)
	self.String.Instance.Size = UDim2.fromOffset(width, 26)
	self.Note.Position = UDim2.fromOffset(0, height + 32)
	self.Note.Size = UDim2.fromOffset(width, noteHeight)
	self.Note.TextSize = Theme.Type.Body[1] * k
	self.Plate.Size = UDim2.fromOffset(sand, sand)
	self.Plate.Position = UDim2.fromOffset(0, -sand - 26)
end

function Banner:_show(entry)
	self._now = entry
	entry.age, entry.leaving = 0, nil
	self.Block.Visible = true
	for index, word in self.Lines do
		local line = entry.lines[index]
		if line then
			word:SetText(line.text)
		end
	end
	self:_place(entry)
	for index, word in self.Lines do
		if entry.lines[index] then
			word:Wipe(0)
			word:Write(0.34, (index - 1) * 0.14)
			word:Kick(60)
		end
	end
	self.Note.Text = entry.note or ""
	self._paper = nil
	self:_ink(entry)
	self._ring = 1
	self.Plate.Visible = entry.colour ~= nil
	if entry.colour then
		self:_pour(entry.colour)
	end
	if S.Audio and S.Audio.UI then
		S.Audio:UI("Banner")
	end
end

-- Straight on the dark; on a black slip once the lights are on, because nothing pale reads against a lit floor.
function Banner:_ink(entry)
	local paper = entry.lit == true or (S.World ~= nil and S.World.LightsOn == true)
	if paper == self._paper then
		return
	end
	self._paper = paper
	self.Slip.Visible = paper
	for index, word in self.Lines do
		local line = entry.lines[index]
		if line then
			word:SetColor(if paper then Theme.Color.PaperText else line.color or Palette.Bone, if paper then Theme.Color.Paper else Palette.Void)
		end
	end
	self.Note.TextColor3 = if paper then Theme.Color.PaperText else Palette.Bone
	self.Note.TextStrokeColor3 = if paper then Theme.Color.Paper else Palette.Void
	if entry.colour then
		for _, grain in self._sand do
			grain.dot.BackgroundColor3 = if paper then Palette.Get(entry.colour):Lerp(Palette.Bone, 0.35) else Palette.Get(entry.colour)
		end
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
	if self._now and self._now.leaving then
		for _, word in self.Lines do
			if word.Instance.Visible then
				word:Wipe(1 - alpha)
			end
		end
	end
	self.Slip.BackgroundTransparency = 1 - alpha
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
	else
		alpha = math.clamp(entry.age / ENTER, 0, 1)
	end
	self:_ink(entry)
	-- The number is still being worked out until it stops.
	self.Lines[2].Amp = if entry.count and not entry.frozen then 1.6 else 0
	if alpha ~= self._alpha then
		self:_setAlpha(alpha)
	end

	self._ring *= math.exp(-dt * 2.4)
	local ring = self._ring * alpha
	self.String:Draw(function(x)
		return math.sin(x * math.pi) * math.sin(x * math.pi * 9) * math.sin(clock * 38) * ring
	end)
	local accent = entry.accent or Palette.Bone
	self.String:SetColor(if self._paper then Theme.Color.Paper:Lerp(accent:Lerp(Palette.Bone, 0.35), alpha) else Hud.Dim(accent, alpha * 0.8))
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
	-- The name of the game stands in the bottom left corner of the menu, so the line starts to the right of it, and above the hint about clapping.
	local from = if playing then left + 40 else math.max(left + 40, size.X * 0.42)
	self.Toast.Position = UDim2.fromOffset(from, if playing then top + math.max(76, 66 / Kit.Scale) else size.Y - bottom - 84 * k)
	self.Toast.Size = UDim2.fromOffset(math.min(820 * k, size.X - from - 40), 34 * k)
	self.ToastTitle.TextSize = 26 * k
	self.ToastBody.TextSize = Theme.Type.Small[1] * k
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
		local offset = (utf8.len(self.ToastTitle.Text) or 1) * self.ToastTitle.TextSize * 0.4 + 14 * self._toastK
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
		note = if heard then "When it clicks, it is looking. When it stops, it has heard." else "Somewhere you could not hear.",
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
			hold = (if over then 1.1 else 2.8) + (if elim.cause == "Listener" then 0.9 else 0), -- the winner is waiting, but the bite covers the start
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
				line(name, Palette.Bone, 26),
				line(final, Palette.Bone, 124, if #final > 3 then "00.0" else "0.0"),
				line("STUDS FROM DEATH", Palette.Bone, 60),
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
			lines = if clip.b then { line("FINAL", Palette.Bone), line("KILL", Palette.Bone) } else { line("LAST", Palette.Bone), line("ONE OUT", Palette.Bone) },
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
	self.Slip = Kit.New("Frame", { Name = "Slip", BackgroundColor3 = Theme.Color.Paper, Visible = false, ZIndex = 0, Parent = self.Block })
	for index = 1, LINES do
		self.Lines[index] = Kit.Lettering(self.Block, { Text = "", Ground = Palette.Void, Weight = 0.115 })
	end
	self.String = Kit.Trace(self.Block, { Points = 46, Thickness = 2.5 })
	self.Note = Hud.Label({ TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, Parent = self.Block })
	self.Plate = Kit.New("Frame", { Name = "Plate", Visible = false, Parent = self.Block })
	self._sand = {}
	for index = 1, SAND do
		self._sand[index] = {
			dot = Kit.Line({ Size = UDim2.fromOffset(3, 3), AnchorPoint = Vector2.new(0.5, 0.5), Parent = self.Plate }),
		}
	end

	self.Toast = Kit.New("Frame", { Name = "Toast", BackgroundColor3 = Palette.Void, Visible = false, Parent = root })
	self.ToastTitle = Hud.Label({ Parent = self.Toast })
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
