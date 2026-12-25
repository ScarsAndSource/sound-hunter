--!nonstrict
--[[
	What a living player sees: a line that your own noise shakes, a tally of the living at the top, a ring for the
	thing you carry, and a clock. Path2D has no transparency, so lines fade by darkening towards the board.
]]
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Items = require(Shared.Items)
local Modifiers = require(Shared.Modifiers)
local Palette = require(Shared.Palette)
local Kit = require(script.Parent.Kit)
local Theme = require(script.Parent.Theme)

local S
local Hud = { Shown = false }

local BLACK = Palette.Void
local TALLY = 14 -- how far below the top edge the tally starts
local LOUDEST = 130 -- studs at the far end of the trace
local LIVE = { Drop = true, Hunt = true, Silence = true, Overtime = true }
local TIMED = { Hunt = true, Silence = true, Overtime = true }
local STRINGS = 12
local GRAINS = 30
local EDGE = 9 -- vertical strings on each side of the screen when you are outside the circle
local COMPASS = 10

-- ---------------------------------------------------------------- shared by the other HUD screens

function Hud.Canvas(): Vector2
	return Kit.Viewport / Kit.Scale
end

-- Phones shrink the canvas to about half, so small type is enlarged to stay legible.
function Hud.TypeScale(): number
	return math.clamp(0.78 / Kit.Scale, 1, 1.6)
end

-- Small type sometimes lies over a lit wall. A thin black edge keeps it readable and is invisible on the dark.
function Hud.Label(props)
	local label = Kit.Text(props)
	label.TextStrokeColor3 = BLACK
	label:GetPropertyChangedSignal("TextTransparency"):Connect(function()
		label.TextStrokeTransparency = 0.35 + 0.65 * label.TextTransparency
	end)
	label.TextStrokeTransparency = 0.35 + 0.65 * label.TextTransparency
	return label
end

function Hud.Dim(color: Color3, amount: number): Color3
	return BLACK:Lerp(color, math.clamp(amount, 0, 1))
end

local probes
-- Notch and rounded-corner margins in canvas units: left, top, right, bottom.
function Hud.Insets(): (number, number, number, number)
	if not probes then
		return 0, 0, 0, 0
	end
	local full, safe = probes[1], probes[2]
	local a, b = full.AbsolutePosition, safe.AbsolutePosition
	local sizeA, sizeB = full.AbsoluteSize, safe.AbsoluteSize
	if sizeA.X < 2 or sizeB.X < 2 then
		return 0, 0, 0, 0
	end
	local left, top = math.max(0, b.X - a.X), math.max(0, b.Y - a.Y)
	local right = math.max(0, sizeA.X - sizeB.X - left)
	local bottom = math.max(0, sizeA.Y - sizeB.Y - top)
	return left / Kit.Scale, top / Kit.Scale, right / Kit.Scale, bottom / Kit.Scale
end

local function buildProbes()
	local gui = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
	probes = {}
	for index, insets in { Enum.ScreenInsets.None, Enum.ScreenInsets.DeviceSafeInsets } do
		local screen = Instance.new("ScreenGui")
		screen.Name = "Probe" .. index
		screen.ResetOnSpawn = false
		screen.ScreenInsets = insets
		probes[index] = Kit.New("Frame", { Size = UDim2.fromScale(1, 1), Parent = screen })
		screen.Parent = gui
	end
end

-- A patch the eraser has been over, so that writing stays readable when a lit wall runs behind it.
local function smudge(parent: Instance, name: string, strength: number): Frame
	local patch = Kit.New("Frame", { Name = name, BackgroundTransparency = 0, BackgroundColor3 = BLACK, ZIndex = 0, Parent = parent })
	Kit.New("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.22, strength),
			NumberSequenceKeypoint.new(0.78, strength),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Parent = patch,
	})
	return patch
end

-- ---------------------------------------------------------------- the maths, kept separate so it can be tested

-- How far along half the trace a radius reaches. Square root, so a crouched step is still visible.
function Hud.Reach(radius: number): number
	return math.sqrt(math.clamp(radius / LOUDEST, 0, 1))
end

-- What the next footfall would cost, in studs.
function Hud.Carry(stance: number, surface: string?, rule, silent: boolean?): number
	if silent or stance <= 0 then
		return 0
	end
	rule = rule or Modifiers.Default
	if rule.crouchOnly then
		stance = 1
	end
	local floor = rule.floor or surface
	return (Config.Move.StepRadius[stance] or 0) * (Config.Surface[floor] or 1) * (rule.stepRadius or 1)
end

-- Direction of a point relative to where the camera faces, in turns clockwise from straight ahead (-0.5 to 0.5).
function Hud.Bearing(from: Vector3, yaw: number, point: Vector3): number
	local dx, dz = point.X - from.X, point.Z - from.Z
	local ahead = -dx * math.sin(yaw) - dz * math.cos(yaw)
	local side = dx * math.cos(yaw) - dz * math.sin(yaw)
	return math.atan2(side, ahead) / (2 * math.pi)
end

local function escape(text: string): string
	return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function inked(entry, me): string
	if not entry then
		return "somebody"
	end
	local name = if entry.id == me then "you" else escape(entry.name)
	return ('<font color="#%s">%s</font>'):format(Palette.Get(entry.colour):ToHex(), name)
end

function Hud.FeedText(elim, find, me): string
	local victim = inked(find(elim.id), me)
	local by = elim.by and find(elim.by)
	if elim.cause == "Listener" then
		return if by and by.id ~= elim.id then `{inked(by, me)} led it to {victim}` else `the Listener heard {victim}`
	elseif elim.cause == "Circle" then
		return `{victim} stayed outside`
	elseif elim.cause == "Left" then
		return `{victim} left`
	end
	return if by then `{inked(by, me)} struck {victim}` else `{victim} is gone`
end

-- ---------------------------------------------------------------- the tally: one stroke per actor

local function buildString(parent)
	-- The pivot is twice the stroke's length and centred on its top end, so rotating it swings the stroke from there.
	local pivot = Kit.New("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Parent = parent })
	local body = Kit.Line({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0.5), Parent = pivot })
	local shard = Kit.Line({ AnchorPoint = Vector2.new(0.5, 0.5), Visible = false, Parent = parent })
	return {
		pivot = pivot,
		body = body,
		shard = shard,
		swing = Kit.Spring(0, 3.4, 0.09),
		length = Kit.Spring(0, 3, 0.7),
		x = Kit.Spring(0, 3, 1),
		id = nil,
		alive = false,
		falling = nil,
	}
end

function Hud:_snap(entry)
	if not entry.alive then
		return
	end
	entry.alive = false
	entry.falling = 0
	entry.spin = (math.random() - 0.5) * 620
	entry.drift = (math.random() - 0.5) * 60
	entry.fallLength = entry.length.Value * 0.78
	entry.length.Value = entry.length.Value * 0.22
	entry.length.Velocity = 0
	entry.swing:Kick(700 * (if math.random() > 0.5 then 1 else -1))
	-- Every neighbour feels it through the edge they all hang from.
	for _, other in self._strings do
		if other ~= entry and other.alive then
			other.swing:Kick((math.random() - 0.5) * 160)
		end
	end
end

function Hud:_syncRoster()
	local round = S.State.Round
	local count = math.min(#round.roster, STRINGS)
	for index, entry in self._strings do
		local actor = if index <= count then round.roster[index] else nil
		if not actor then
			entry.id = nil
			entry.alive = false
			entry.length.Target = 0
			continue
		end
		if entry.id ~= actor.id then
			entry.id = actor.id
			entry.alive = false
			entry.length.Value = 0
			entry.falling = nil
		end
		entry.colour = actor.colour
		entry.mine = actor.id == S.State.Me.id
		entry.x.Target = (index - (count + 1) / 2) * 16 * self._k
		entry.lean = (Kit.Hash(index * 4.7) - 0.5) * 13 -- nobody makes a tally with a ruler
		if entry.fresh == nil then
			entry.x.Value = entry.x.Target
			entry.fresh = false
		end
		if actor.alive and not entry.alive then
			entry.alive = true
		elseif not actor.alive and entry.alive then
			self:_snap(entry)
		end
	end
end

function Hud:_stepStrings(dt)
	local k = self._k
	local width = Hud.Canvas().X
	for _, entry in self._strings do
		local full = (if entry.mine then 36 else 27) * k
		entry.length.Target = if not entry.id then 0 elseif entry.alive then full else 5 * k
		local length = math.max(0, entry.length:Step(dt))
		local x = width / 2 + entry.x:Step(dt)
		local angle = entry.swing:Step(dt)
		entry.pivot.Visible = length > 0.5
		if entry.pivot.Visible then
			local color = Palette.Echo(entry.colour, 0.25)
			entry.pivot.Size = UDim2.fromOffset(4, length * 2)
			entry.pivot.Position = UDim2.fromOffset(x, TALLY * k)
			entry.pivot.Rotation = math.clamp(angle + entry.lean, -48, 48)
			entry.body.Size = UDim2.fromOffset((if entry.mine then 5 else 3.5) * k, length)
			entry.body.BackgroundColor3 = color
			entry.body.BackgroundTransparency = if entry.alive then 0 else 0.55
		end
		if entry.falling then
			entry.falling += dt
			local t = entry.falling
			entry.shard.Visible = t < 1.1
			if t >= 1.1 then
				entry.falling = nil
			else
				entry.shard.Size = UDim2.fromOffset(3.5 * k, entry.fallLength)
				entry.shard.Position = UDim2.fromOffset(x + entry.drift * t, (TALLY + 5) * k + entry.fallLength / 2 + 420 * t * t)
				entry.shard.Rotation = entry.spin * t
				entry.shard.BackgroundColor3 = Palette.Echo(entry.colour, 0.25)
				entry.shard.BackgroundTransparency = math.clamp(t / 1.1, 0, 1) ^ 2
			end
		else
			entry.shard.Visible = false
		end
	end
end

-- ---------------------------------------------------------------- timer and elimination line

function Hud:_stepTimer(dt)
	local round = S.State.Round
	local phase = round.phase
	local timed = TIMED[phase] and S.State.Me.state == "Alive"
	self.Timer.Visible = timed == true
	local k = self._k
	if timed then
		local remaining = math.max(0, round.endsAt - S.State.Now())
		local late = phase ~= "Hunt"
		local text = Kit.Clock(remaining, late)
		if text ~= self._clock then
			self._clock = text
			self.Timer.Text = text
		end
		self._size.Target = if late then (if remaining < 10 then 1.15 else 0.9) else 0.66
		if late then
			local every = Config.Silence.HeartbeatEvery
			local progress = if phase == "Silence" then 1 - math.clamp(remaining / Config.Phase.Silence, 0, 1) else 1
			self._heart += dt / (every[1] + (every[2] - every[1]) * progress)
			if self._heart >= 1 then
				self._heart = 0
				self._size:Kick(if Kit.ReducedFlash then 1 else 2.6)
				for _, entry in self._strings do
					if entry.alive then
						entry.swing:Kick((math.random() - 0.5) * 90)
					end
				end
			end
		else
			self._heart = 0
		end
	end
	self.TimerScale.Scale = math.max(0.2, self._size:Step(dt))
	-- The feed hangs under the clock, however large the clock has become.
	self.Feed.Position = UDim2.new(0.5, 0, 0, 56 * k + 50 * k * self._size.Value + 2)
	if self._feedUntil then
		local left = self._feedUntil - os.clock()
		self.Feed.TextTransparency = 1 - math.clamp(left / 0.7, 0, 1)
		if left <= 0 then
			self._feedUntil = nil
		end
	end
end

function Hud:_eliminated(elim)
	for _, entry in self._strings do
		if entry.id == elim.id then
			self:_snap(entry)
		elseif entry.id and entry.id == elim.by then
			entry.swing:Kick(520)
		end
	end
	self.Feed.Text = Hud.FeedText(elim, S.State.RosterEntry, S.State.Me.id)
	self._feedUntil = os.clock() + 4.5
	if elim.id == S.State.Me.id and self.Shown then
		self._dying = 0
		self._energy = 0
		self:_flatten()
	end
end

-- ---------------------------------------------------------------- the trace

function Hud:_flatten()
	local function flat()
		return 0
	end
	self.Left:Draw(flat)
	self.Right:Draw(flat)
	self._flat = true
end

function Hud:_pluck(event)
	local reach = Hud.Reach(event.r)
	-- A quiet step must not cut a loud noise short: the loud one is still what gives you away.
	if reach >= self._reach * 0.8 or self._energy < 0.4 then
		self._reach = reach
		self._front.Target = reach
		if self._energy < 0.15 then
			self._front.Value = 0
			self._front.Velocity = 0
		end
		self._carried = tostring(math.floor(event.r + 0.5))
		self.ReadLeft.Text = self._carried
		self.ReadRight.Text = self._carried
		self._energy = 1
		self._front:Kick(6)
	else
		self._energy = math.max(self._energy, 0.55)
	end
	-- Mimic makes your noise wear another colour. The trace is the only place that tells you it worked.
	local mine = S.State.Me.colour
	self._tint = if event.c and event.c ~= mine and Palette.Players[event.c] then Palette.Get(event.c) else nil
end

function Hud:_proximity(): number
	local value = S.Listener and S.Listener.Proximity
	return if type(value) == "number" then math.clamp(value, 0, 1) else 0
end

function Hud:_predict(): number
	local character = S.Character
	if not character or not character.Active then
		return 0
	end
	local stance = character.Stance or 0
	if stance == 0 then
		local input = S.Input or {}
		stance = if input.WantCrouch then 1 elseif input.WantSprint then 3 else 2
	end
	local surface
	if S.World and S.World.Data and character.Position then
		self._mapKit = self._mapKit or require(Shared:WaitForChild("MapKit"))
		surface = self._mapKit.SurfaceAt(S.World.Data, character.Position - Vector3.new(0, Config.Body.RootHeight, 0))
	end
	local rule = if S.State.Me.state == "Tutorial" then Modifiers.Default else Modifiers.Resolve(S.State.Round.modifier)
	return Hud.Carry(stance, surface, rule, (S.State.Self.itemUntil or 0) > S.State.Now())
end

function Hud:_stepTrace(dt, clock)
	self._energy *= math.exp(-dt * 1.55)
	if self._energy < 0.015 then
		self._energy = 0
	end
	local front = math.clamp(self._front:Step(dt), 0, 1)
	local near = self._near:Step(dt)
	self._near.Target = self:_proximity()

	self._predictIn -= dt
	if self._predictIn <= 0 then
		self._predictIn = 0.1
		self._mark.Target = Hud.Reach(self:_predict())
	end
	local half = self._half
	local mark = math.clamp(self._mark:Step(dt), 0, 1)
	local k = self._k
	for side, tick in self.Marks do
		tick.Visible = mark > 0.02
		tick.Position = UDim2.new(0, (if side == 1 then -1 else 1) * mark * half, 0, 5 * k)
	end

	local energy = self._energy
	local loud = 0.22 + 0.78 * self._reach
	local base = self._tint or Palette.Bone
	local color = Hud.Dim(base, 0.42 + 0.58 * math.max(energy, near)):Lerp(Palette.Listener, math.min(1, near * 1.25))
	self.Left:SetColor(color)
	self.Right:SetColor(color)

	if energy > 0 or near > 0.01 then
		self._flat = false
		local cycles = 48 - 22 * self._reach
		local calm = if Kit.ReducedFlash then 0.45 else 1
		local function sample(d, side)
			local y = 0
			if energy > 0 and d < front then
				local skirt = 1 - (d / math.max(front, 0.01)) ^ 2
				local wave = math.sin(d * cycles - clock * 31) + 0.45 * math.noise(d * 23, clock * 11, side * 7.1)
				y = wave * skirt * energy * loud * 0.7
			end
			if near > 0.01 then
				-- It pulls the line down from the middle, and the line shakes on its own.
				y += math.noise(d * 13, clock * 17, side * 3.7) * near * near * 0.75 * calm - near * near * 0.3 * (1 - d) ^ 3
			end
			return math.clamp(y, -1, 1)
		end
		self.Left:Draw(function(x)
			return sample(1 - x, 1)
		end)
		self.Right:Draw(function(x)
			return sample(x, 2)
		end)
	elseif not self._flat then
		self:_flatten()
	end

	local fade = 1 - math.clamp(energy * 1.6 - 0.1, 0, 1)
	for side, label in { self.ReadLeft, self.ReadRight } do
		label.TextTransparency = fade
		label.Position = UDim2.new(0, (if side == 1 then -1 else 1) * front * half, 0, -10 * k)
	end
end

-- ---------------------------------------------------------------- cooldown rings at the ends of the trace

local function buildCooldown(parent, name)
	local holder = Kit.New("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Parent = parent })
	local glyph = Kit.Glyph(holder, {
		Name = name,
		Size = 23,
		Thickness = 2,
		Color = Palette.Ash,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
	})
	local arc = Kit.Arc(holder, { Thickness = 2.5, Color = Palette.Bone, Radius = 0.5, From = 0, To = 0 })
	return { holder = holder, glyph = glyph, arc = arc, readyAt = 0, total = 1, pop = Kit.Spring(1, 6, 0.35), drawn = 0 }
end

function Hud:_stepCooldown(entry, readyAt, dt)
	local now = S.State.Now()
	if readyAt ~= entry.readyAt then
		entry.readyAt = readyAt
		entry.total = math.max(0.1, readyAt - now)
		entry.waiting = readyAt > now
	end
	local fraction = 1 - math.clamp((readyAt - now) / entry.total, 0, 1)
	if entry.waiting and fraction >= 1 then
		entry.waiting = false
		entry.pop:Kick(9)
	end
	local shown = if entry.waiting then fraction else 0
	if math.abs(shown - entry.drawn) > 0.008 or (shown == 0 and entry.drawn ~= 0) then
		entry.drawn = shown
		entry.arc:Set(0, shown)
	end
	entry.glyph:SetColor(Hud.Dim(Palette.Bone, if entry.waiting then 0.3 else 0.8))
	local size = 36 * self._k * entry.pop:Step(dt)
	entry.holder.Size = UDim2.fromOffset(size, size)
end

-- ---------------------------------------------------------------- item plate

-- Evenly spaced points along a glyph's strokes, so the sand can settle into its shape.
local function strokePoints(glyph, count)
	local runs, total = {}, 0
	for _, path in glyph._paths do
		local points = path:GetControlPoints()
		for index = 2, #points do
			local a, b = points[index - 1].Position, points[index].Position
			local from, to = Vector2.new(a.X.Scale, a.Y.Scale), Vector2.new(b.X.Scale, b.Y.Scale)
			local length = (to - from).Magnitude
			table.insert(runs, { from = from, to = to, length = length })
			total += length
		end
	end
	local result = {}
	local index, passed = 1, 0
	for n = 1, count do
		local at = (n - 0.5) / count * total
		while runs[index] and passed + runs[index].length < at do
			passed += runs[index].length
			index += 1
		end
		local run = runs[index]
		result[n] = if run then run.from:Lerp(run.to, (at - passed) / math.max(run.length, 1e-3)) else Vector2.new(0.5, 0.5)
	end
	return result
end

function Hud:_buildItem(parent)
	local plate = Kit.New("Frame", { Name = "Plate", AnchorPoint = Vector2.new(0.5, 0.5), Parent = parent })
	-- A ring somebody drew round an empty space, for whatever you find.
	self._ringed = Kit.Arc(plate, { Thickness = 2, Color = Hud.Dim(Palette.Ash, 0.6), From = 0, To = 1 })
	self._time = Kit.Arc(plate, { Thickness = 4, Color = Palette.Bone, From = 0, To = 0 })
	self._itemGlyph = Kit.Glyph(plate, { Size = 34, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) })
	self._grains = {}
	for index = 1, GRAINS do
		self._grains[index] = {
			dot = Kit.Line({ Size = UDim2.fromOffset(2, 2), AnchorPoint = Vector2.new(0.5, 0.5), Visible = false, Parent = plate }),
			angle = 0,
			far = 0,
			target = Vector2.new(0.5, 0.5),
		}
	end
	self._gather = Kit.Spring(1, 1.5, 0.9)
	self._bottles = {}
	for index = 1, Config.Bottle.Max do
		local holder = Kit.New("Frame", { AnchorPoint = Vector2.new(0.5, 1), Parent = parent })
		self._bottles[index] = {
			holder = holder,
			body = Kit.Line({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.5, 1), Parent = holder }),
			neck = Kit.Line({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0), Parent = holder }),
			fill = Kit.Spring(0, 4, 0.5),
		}
	end
	self.ItemKey = Hud.Label({ TextXAlignment = Enum.TextXAlignment.Center, Parent = parent })
	self.ItemName = Hud.Label({ TextTransparency = 1, Parent = parent })
	self.ItemBlurb = Hud.Label({ TextColor3 = Palette.Ash, TextTransparency = 1, Parent = parent })
	self.Plate = plate
end

function Hud:_showItem(item)
	if item == self._item then
		return
	end
	local gained = item ~= nil
	self._item = item
	if gained then
		self._itemGlyph:SetName(item)
		local points = strokePoints(self._itemGlyph, GRAINS)
		for index, grain in self._grains do
			grain.target = points[index]
			grain.angle = math.random() * 2 * math.pi
			grain.far = 1.1 + math.random() * 1.3
			grain.dot.Visible = true
		end
		self._gather.Value = 0
		self._gather.Velocity = 0
		self._gather.Target = 1
		local info = Items[item]
		self.ItemName.Text = if info then info.name:upper() else ""
		self.ItemBlurb.Text = if info then info.blurb else ""
		self._nameUntil = os.clock() + 3.6
	else
		self._itemGlyph:SetName(nil)
		self._nameUntil = nil
		for _, grain in self._grains do
			grain.dot.Visible = false
		end
	end
end

function Hud:_stepItem(dt)
	local me = S.State.Self
	local now = S.State.Now()
	local worn = math.clamp(((me.itemUntil or 0) - now) / Config.Item.SoftBootsTime, 0, 1)
	-- Boots leave the slot when worn but keep the plate until they run out.
	self:_showItem(me.item or (if worn > 0 then "Boots" else nil))
	if math.abs(worn - self._worn) > 0.004 or (worn == 0 and self._worn ~= 0) then
		self._worn = worn
		self._time:Set(0, worn)
	end

	local touch = self._device == "Touch"
	self.Plate.Visible = not touch
	if self._item then
		local settled = self._gather:Step(dt)
		local glow = math.clamp((settled - 0.7) / 0.3, 0, 1)
		self._itemGlyph:SetColor(Hud.Dim(Palette.Bone, glow))
		if glow < 1 or not self._sandDone then
			self._sandDone = glow >= 1
			local plate = self._plateSize
			for _, grain in self._grains do
				-- Grains spiral in, then vanish into the drawn line.
				local angle = grain.angle + settled * 2.4
				local away = Vector2.new(math.cos(angle), math.sin(angle)) * grain.far * (1 - settled)
				local at = (grain.target - Vector2.new(0.5, 0.5)) * (self._itemGlyph.Instance.Size.X.Offset / plate) * settled + away
				grain.dot.Position = UDim2.fromScale(0.5 + at.X, 0.5 + at.Y)
				grain.dot.BackgroundTransparency = glow
			end
		end
	end

	for index, bottle in self._bottles do
		bottle.holder.Visible = not touch
		bottle.fill.Target = if index <= (me.bottles or 0) then 1 else 0
		local fill = math.clamp(bottle.fill:Step(dt), 0, 1.3)
		bottle.holder.Size = UDim2.fromOffset(6 * self._k, 22 * self._k)
		bottle.body.Size = UDim2.fromOffset(5 * self._k, math.max(2, 14 * fill * self._k))
		bottle.neck.Size = UDim2.fromOffset(2 * self._k, 8 * self._k)
		bottle.neck.Visible = fill > 0.6
		bottle.body.BackgroundTransparency = if fill > 0.3 then 0.1 else 0.7
	end
	self.ItemKey.Visible = not touch and self._item ~= nil and me.item ~= nil

	local hidden = 1
	if self._nameUntil then
		hidden = 1 - math.clamp((self._nameUntil - os.clock()) / 0.6, 0, 1)
	end
	self.ItemSmudge.BackgroundTransparency = hidden
	self.ItemName.TextTransparency = hidden
	self.ItemBlurb.TextTransparency = hidden
end

-- ---------------------------------------------------------------- outside the circle

function Hud:_buildEdge(parent)
	self._edge = {}
	for side = -1, 1, 2 do
		for index = 1, EDGE do
			local path = Instance.new("Path2D")
			path.Thickness = 2
			path.Visible = false
			path.Parent = parent
			table.insert(self._edge, { path = path, side = side, at = (index - 0.6) / EDGE, seed = index * 3.7 + side, tall = 0.45 + math.random() * 0.55 })
		end
	end
	self.Return = Kit.New("Frame", { Name = "Return", AnchorPoint = Vector2.new(0.5, 1), Visible = false, Parent = parent })
	self.ReturnWord = Hud.Label({ Text = "RETURN", Size = UDim2.new(0.6, 0, 1, 0), Parent = self.Return })
	self.ReturnTime = Hud.Label({
		TextXAlignment = Enum.TextXAlignment.Right,
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		Parent = self.Return,
	})
end

function Hud:_stepEdge(dt, clock)
	local outside = S.State.Self.outside or 0
	local out = outside > 0 and S.State.Me.state == "Alive"
	local spent = if out then outside + (os.clock() - self._outsideAt) else 0
	local danger = math.clamp(spent / Config.Silence.OutsideGrace, 0, 1)
	self._rise.Target = if out then 0.3 + 0.7 * danger else 0
	local rise = math.max(0, self._rise:Step(dt))
	self.Return.Visible = out
	if out then
		local text = ("%.1f"):format(math.max(0, Config.Silence.OutsideGrace - spent))
		if text ~= self._returnText then
			self._returnText = text
			self.ReturnTime.Text = text
		end
	end
	local showing = rise > 0.01
	if not showing and not self._edgeShown then
		return
	end
	self._edgeShown = showing
	local size = Hud.Canvas()
	local shake = (if Kit.ReducedFlash then 2 else 7) * (0.3 + danger)
	for _, line in self._edge do
		line.path.Visible = showing
		if not showing then
			continue
		end
		-- Packed at the edge, sparse towards the middle, and the pack moves inwards as time runs out.
		local inset = line.at ^ 1.8 * size.X * (0.07 + 0.17 * danger) * math.min(1, rise * 2)
		local x = if line.side < 0 then inset else size.X - inset
		local height = size.Y * math.min(1, rise * (0.55 + line.tall))
		local control = table.create(8)
		for index = 1, 8 do
			local t = (index - 1) / 7
			local bow = math.sin(t * math.pi) * math.sin(clock * (37 + line.seed) + line.seed) * shake
				+ math.noise(t * 5, clock * 9, line.seed) * shake * 0.8 * t
			control[index] = Path2DControlPoint.new(UDim2.fromOffset(x + bow, size.Y - height * t))
		end
		line.path:SetControlPoints(control)
		line.path.Color3 = Hud.Dim(Palette.Bone, (0.35 + 0.65 * danger) * (1 - line.at * 0.45))
	end
end

-- ---------------------------------------------------------------- sound compass

-- Shape carries the meaning; colour only repeats it. Unit square, like the kit's glyphs.
local N = Config.Noise
local SHAPES = {
	[N.Step] = { { 0.34, 0.2, 0.34, 0.5 }, { 0.66, 0.5, 0.66, 0.8 } },
	[N.Clap] = { { 0.2, 0.2, 0.44, 0.5, 0.2, 0.8 }, { 0.8, 0.2, 0.56, 0.5, 0.8, 0.8 } },
	[N.Bottle] = { { 0.5, 0.1, 0.4, 0.5, 0.15, 0.6 }, { 0.6, 0.45, 0.85, 0.75 }, { 0.45, 0.65, 0.5, 0.9 } },
	[N.Strike] = { { 0.15, 0.85, 0.85, 0.15 }, { 0.45, 0.85, 0.85, 0.45 } },
	[N.Elim] = { { 0.15, 0.15, 0.85, 0.85 }, { 0.85, 0.15, 0.15, 0.85 } },
	[N.Flare] = { { 0.5, 0.05, 0.5, 0.95 }, { 0.05, 0.5, 0.95, 0.5 } },
	[N.ListenerStep] = { { 0.5, 0.1, 0.9, 0.85, 0.1, 0.85, 0.5, 0.1 } },
	[N.Scream] = { { 0.02, 0.5, 0.2, 0.1, 0.4, 0.9, 0.6, 0.1, 0.8, 0.9, 0.98, 0.5 }, { 0.1, 0.98, 0.9, 0.98 } },
	[N.Hazard] = { { 0.5, 0.08, 0.92, 0.5, 0.5, 0.92, 0.08, 0.5, 0.5, 0.08 } },
	[N.Hum] = { { 0.1, 0.6, 0.35, 0.4, 0.65, 0.6, 0.9, 0.4 } },
	[N.Heartbeat] = { { 0.02, 0.55, 0.3, 0.55, 0.44, 0.12, 0.58, 0.9, 0.7, 0.55, 0.98, 0.55 } },
	[N.Snore] = { { 0.2, 0.2, 0.8, 0.2, 0.2, 0.8, 0.8, 0.8 } },
}

function Hud:_buildCompass(parent)
	self.Compass = Kit.New("Frame", { Name = "Compass", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Parent = parent })
	self._bearings = {}
	for index = 1, COMPASS do
		local mark = Kit.New("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Visible = false, Parent = self.Compass })
		local paths = {}
		for n = 1, 3 do
			local path = Instance.new("Path2D")
			path.Thickness = 2
			path.Parent = mark
			paths[n] = path
		end
		self._bearings[index] = { arc = Kit.Arc(self.Compass, { From = 0, To = 0 }), mark = mark, paths = paths, life = 0 }
	end
end

function Hud:_hear(event)
	if event.w or not S.State.Settings.soundCompass or not self.Shown or not event.p then
		return
	end
	local here = S.Character and S.Character.Position
	if not here then
		return
	end
	local loud = 1 - math.clamp((event.p - here).Magnitude / math.max(event.r or 1, 1), 0, 1)
	-- The same source refreshes its arc instead of stacking a new one on every footstep.
	local slot
	for _, entry in self._bearings do
		if entry.life > 0 and entry.kind == event.k and entry.colour == event.c and (entry.point - event.p).Magnitude < 14 then
			slot = entry
			break
		end
	end
	if not slot then
		slot = self._bearings[1]
		for _, entry in self._bearings do
			if entry.life < slot.life then
				slot = entry
			end
		end
	end
	if slot.kind ~= event.k then
		slot.kind = event.k
		local shape = SHAPES[event.k] or SHAPES[N.Hum]
		for index, path in slot.paths do
			local stroke = shape[index]
			path.Visible = stroke ~= nil
			if stroke then
				local control = {}
				for at = 1, #stroke, 2 do
					table.insert(control, Path2DControlPoint.new(UDim2.fromScale(stroke[at], stroke[at + 1])))
				end
				path:SetControlPoints(control)
			end
		end
	end
	slot.colour = event.c
	slot.point = event.p
	slot.loud = loud
	slot.life = 1
end

function Hud:_stepCompass(dt)
	local on = S.State.Settings.soundCompass == true
	self.Compass.Visible = on
	if not on then
		return
	end
	local here = S.Character and S.Character.Position
	local yaw = S.Camera and S.Camera.Yaw or 0
	for _, entry in self._bearings do
		if entry.life <= 0 then
			continue
		end
		entry.life -= dt / 1.7
		local visible = entry.life > 0 and here ~= nil
		entry.mark.Visible = visible
		if not visible then
			entry.arc:Set(0, 0)
			continue
		end
		local turn = Hud.Bearing(here, yaw, entry.point)
		local width = 0.025 + 0.045 * entry.loud
		local color = Hud.Dim(Palette.Get(entry.colour), math.min(1, entry.life * 1.6) * (0.55 + 0.45 * entry.loud))
		entry.arc.Path.Thickness = 2 + 6 * entry.loud
		entry.arc.Path.Color3 = color
		entry.arc:Set(turn - width, turn + width, 0.5)
		local angle = turn * 2 * math.pi
		entry.mark.Position = UDim2.fromScale(0.5 + math.sin(angle) * 0.44, 0.5 - math.cos(angle) * 0.44)
		for _, path in entry.paths do
			path.Color3 = color
		end
	end
end

-- ---------------------------------------------------------------- layout and life

function Hud:_layout()
	local size = Hud.Canvas()
	local k = Hud.TypeScale()
	local _, _, right, bottom = Hud.Insets()
	self._k = k
	local touch = self._device == "Touch"

	self.Timer.Position = UDim2.new(0.5, 0, 0, 54 * k)
	self.Timer.Size = UDim2.fromOffset(300 * k, 50 * k)
	self.Timer.TextSize = 48 * k
	self.Feed.Size = UDim2.fromOffset(math.min(560 * k, size.X * 0.6), 24 * k)
	self.Feed.TextSize = Theme.Type.Small[1] * k

	local half = math.min(330, size.X * 0.23)
	if touch then
		-- Ends before the thumb cluster on the right, and stays symmetrical.
		local cluster = S.Touch and S.Touch.LowWidth and S.Touch.LowWidth() or 380
		half = math.clamp(size.X / 2 - right - cluster - 16, 110, 330)
	end
	self._half = half
	local y = size.Y - bottom - 58 * k
	self.TraceAt.Position = UDim2.fromOffset(size.X / 2, y)
	self.TraceSmudge.AnchorPoint = Vector2.new(0.5, 0.5)
	self.TraceSmudge.Position = UDim2.fromOffset(size.X / 2, y)
	self.TraceSmudge.Size = UDim2.fromOffset((half + 90 * k) * 2, 62 * k)
	self.Left.Instance.Size = UDim2.fromOffset(half, 104 * k)
	self.Right.Instance.Size = UDim2.fromOffset(half, 104 * k)
	for _, label in { self.ReadLeft, self.ReadRight } do
		label.TextSize = Theme.Type.Small[1] * k
		label.Size = UDim2.fromOffset(60 * k, 20 * k)
	end
	for _, tick in self.Marks do
		tick.Size = UDim2.fromOffset(2 * k, 10 * k)
	end
	self.ClapRing.holder.Visible = not touch
	self.StrikeRing.holder.Visible = not touch
	self.ClapRing.holder.Position = UDim2.fromOffset(-half - 38 * k, 0)
	self.StrikeRing.holder.Position = UDim2.fromOffset(half + 38 * k, 0)

	self._plateSize = 70 * k
	local plateX, plateY = size.X - right - 74 * k, size.Y - bottom - 84 * k
	self.Plate.Size = UDim2.fromOffset(self._plateSize, self._plateSize)
	self.Plate.Position = UDim2.fromOffset(plateX, plateY)
	self._itemGlyph.Instance.Size = UDim2.fromOffset(34 * k, 34 * k)
	for index, bottle in self._bottles do
		bottle.holder.Position = UDim2.fromOffset(plateX - (52 + index * 11) * k, plateY + 14 * k)
	end
	self.ItemKey.AnchorPoint = Vector2.new(0.5, 0)
	self.ItemKey.Position = UDim2.fromOffset(plateX, plateY + 42 * k)
	self.ItemKey.Size = UDim2.fromOffset(40 * k, 24 * k)
	self.ItemKey.TextSize = Theme.Type.Body[1] * k
	-- Beside the plate on a desk; above the trace on a phone, where a thumb covers the corner.
	local align = if touch then Enum.TextXAlignment.Center else Enum.TextXAlignment.Right
	local anchor = if touch then Vector2.new(0.5, 1) else Vector2.new(1, 1)
	local at = if touch then Vector2.new(size.X / 2, y - 62 * k) else Vector2.new(plateX + 35 * k, plateY - 50 * k)
	self.ItemName.AnchorPoint, self.ItemBlurb.AnchorPoint = anchor, anchor
	self.ItemName.TextXAlignment, self.ItemBlurb.TextXAlignment = align, align
	self.ItemName.TextSize, self.ItemBlurb.TextSize = 30 * k, Theme.Type.Small[1] * k
	self.ItemName.Size = UDim2.fromOffset(420 * k, 32 * k)
	self.ItemBlurb.Size = UDim2.fromOffset(420 * k, 22 * k)
	self.ItemName.Position = UDim2.fromOffset(at.X, at.Y - 22 * k)
	self.ItemBlurb.Position = UDim2.fromOffset(at.X, at.Y)
	self.ItemSmudge.AnchorPoint = anchor
	self.ItemSmudge.Position = UDim2.fromOffset(at.X + (if touch then 0 else 80 * k), at.Y + 8 * k)
	self.ItemSmudge.Size = UDim2.fromOffset(500 * k, 70 * k)

	self.Return.Size = UDim2.fromOffset(168 * k, 40 * k)
	self.Return.Position = UDim2.fromOffset(size.X / 2, y - 108 * k)
	self.ReturnWord.TextSize = 42 * k
	self.ReturnTime.TextSize = 40 * k

	local across = math.min(size.X, size.Y) * 0.62
	self.Compass.Size = UDim2.fromOffset(across, across)
	for _, entry in self._bearings do
		entry.mark.Size = UDim2.fromOffset(24 * k, 24 * k)
	end
	self:_syncRoster()
end

function Hud:Init(services)
	S = services
	self._k = 1
	self._half = 300
	self._energy, self._reach = 0, 0
	self._front = Kit.Spring(0, 3.2, 0.85)
	self._near = Kit.Spring(0, 1.4, 1)
	self._mark = Kit.Spring(0, 3, 0.6)
	self._rise = Kit.Spring(0, 1.6, 1)
	self._size = Kit.Spring(0.66, 3.5, 0.5)
	self._show = Kit.Spring(0, 2, 0.9)
	self._hunted = Kit.Spring(0, 0.8, 1)
	self._heart, self._predictIn, self._worn, self._outsideAt = 0, 0, 0, 0
	self._device = "Keyboard"
end

function Hud:Start()
	buildProbes()
	local gui, root = Kit.Screen("Hud", 10)
	self.Gui = gui
	self.Edge = Kit.New("Frame", { Name = "Edge", Size = UDim2.fromScale(1, 1), Parent = root })
	self.Top = Kit.New("Frame", { Name = "Top", Size = UDim2.fromScale(1, 1), Parent = root })
	self.Low = Kit.New("Frame", { Name = "Low", Size = UDim2.fromScale(1, 1), Parent = root })

	self._strings = {}
	for index = 1, STRINGS do
		self._strings[index] = buildString(self.Top)
	end
	self.Timer = Hud.Label({ Name = "Timer", AnchorPoint = Vector2.new(0.5, 0), TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Top, Parent = self.Top })
	self.TimerScale = Instance.new("UIScale")
	self.TimerScale.Parent = self.Timer
	self.Feed = Hud.Label({ Name = "Feed", RichText = true, AnchorPoint = Vector2.new(0.5, 0), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 1, Parent = self.Top })

	self.TraceSmudge = smudge(self.Low, "TraceSmudge", 0.4)
	self.ItemSmudge = smudge(self.Low, "ItemSmudge", 0.18)
	self.TraceAt = Kit.New("Frame", { Name = "TraceAt", Parent = self.Low })
	self.Left = Kit.Trace(self.TraceAt, { Points = 50, Thickness = 2.5, AnchorPoint = Vector2.new(1, 0.5) })
	self.Right = Kit.Trace(self.TraceAt, { Points = 50, Thickness = 2.5, AnchorPoint = Vector2.new(0, 0.5) })
	self.Marks = {
		Kit.Line({ AnchorPoint = Vector2.new(0.5, 0), BackgroundColor3 = Palette.Ash, Parent = self.TraceAt }),
		Kit.Line({ AnchorPoint = Vector2.new(0.5, 0), BackgroundColor3 = Palette.Ash, Parent = self.TraceAt }),
	}
	local function readout()
		return Hud.Label({ AnchorPoint = Vector2.new(0.5, 1), TextXAlignment = Enum.TextXAlignment.Center, TextTransparency = 1, Parent = self.TraceAt })
	end
	self.ReadLeft, self.ReadRight = readout(), readout()
	self.ClapRing = buildCooldown(self.TraceAt, "Clap")
	self.StrikeRing = buildCooldown(self.TraceAt, "Strike")
	self:_buildItem(self.Low)
	self:_buildEdge(self.Edge)
	self:_buildCompass(self.Low)
	self:_flatten()

	local state = S.State
	state.RoundChanged:Connect(function()
		self:_syncRoster()
	end)
	state.MeChanged:Connect(function()
		self:_syncRoster()
	end)
	state.SelfChanged:Connect(function(mine)
		-- Restart the local count only when the server's own count moved, not when a bottle was picked up.
		if mine.outside ~= self._outsideSeen then
			self._outsideSeen = mine.outside
			self._outsideAt = os.clock()
		end
	end)
	state.Eliminated:Connect(function(elim)
		self:_eliminated(elim)
	end)
	state.NoiseHeard:Connect(function(event)
		if event.w then
			self:_pluck(event)
		else
			self:_hear(event)
		end
	end)
	state.SettingsChanged:Connect(function(settings)
		Kit.Reduce(settings)
	end)
	Kit.Reduce(state.Settings)

	local function device()
		self._device = S.Input and S.Input.Device or "Keyboard"
		self.ItemKey.Text = if self._device == "Gamepad" then "X" elseif self._device == "Touch" then "" else "E"
		self:_layout()
	end
	if S.Input and S.Input.DeviceChanged then
		S.Input.DeviceChanged:Connect(device)
	end
	device()
	Kit.Resized:Connect(function()
		self:_layout()
	end)
	probes[2]:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		self:_layout()
	end)
	gui.Enabled = false
end

function Hud:_wanted(): boolean
	local me = S.State.Me.state
	return me == "Tutorial" or (me == "Alive" and LIVE[S.State.Round.phase] == true)
end

function Hud:Step(dt)
	local wanted = self:_wanted()
	if self._dying then
		self._dying += dt
		if self._dying > 1.1 then
			self._dying = nil
			self._show.Value, self._show.Velocity = 0, 0
		end
	end
	if wanted and not self.Shown and not self._dying then
		self._energy, self._reach = 0, 0
		self._feedUntil = nil
		self.Feed.TextTransparency = 1
		self:_flatten()
		self:_syncRoster()
	end
	self.Shown = wanted
	self._show.Target = if wanted then 1 else 0
	local show = self._show:Step(dt)
	local visible = wanted or self._dying ~= nil or show > 0.01
	self.Gui.Enabled = visible
	if not visible then
		return
	end

	local clock = os.clock()
	-- When it is close there is only the dark. The clock and the furniture come back once it has gone.
	local near, me = self:_proximity(), S.State.Me.state
	local looming = S.Listener and S.Listener.Looming == true
	if me ~= "Alive" or S.State.Settings.gentle or S.State.Round.phase ~= "Hunt" or near < 0.3 and not looming then
		self._hunted.Target = 0
	elseif near > 0.55 or looming then
		self._hunted.Target = 1
	end
	local away = math.max(1 - show, math.clamp(self._hunted:Step(dt), 0, 1))
	local size = Hud.Canvas()
	if self._dying then
		-- The line goes dead, then its two halves come off the wall one after the other.
		local t = math.max(0, self._dying - 0.22)
		local late = math.max(0, t - 0.13)
		self.Left.Instance.Position = UDim2.fromOffset(0, 1500 * t * t)
		self.Right.Instance.Position = UDim2.fromOffset(0, 1500 * late * late)
		self.Low.Position = UDim2.fromOffset(0, 700 * late * late)
	else
		self.Left.Instance.Position = UDim2.new()
		self.Right.Instance.Position = UDim2.new()
		self.Low.Position = UDim2.fromOffset(0, away * size.Y * 0.3)
	end
	self.Top.Position = UDim2.fromOffset(0, -away * 150 * self._k)

	local tutorial = S.State.Me.state == "Tutorial"
	for _, entry in self._strings do
		entry.pivot.Visible = not tutorial
	end
	if not tutorial then
		self:_stepStrings(dt)
	end
	self:_stepTimer(dt)
	if not self._dying then
		self:_stepTrace(dt, clock)
	end
	self:_stepCooldown(self.ClapRing, S.State.Self.clapReadyAt or 0, dt)
	self:_stepCooldown(self.StrikeRing, S.State.Self.strikeReadyAt or 0, dt)
	self:_stepItem(dt)
	self:_stepEdge(dt, clock)
	self:_stepCompass(dt)
end

return Hud
