--!nonstrict
--[[
	Fear, as a layer over the picture and under the interface. The edges of your sight close in as the Listener comes nearer
	and give a little on every beat of your heart; when it goes quiet, so does your heart, and the dark leans in; a scream
	leaves an after-image; and when it takes you, it takes the screen. The side of the screen it was last heard on goes red,
	so you always know which way it is, and when it stands over you the screen tells you what to do about it.
	It only repeats what you can already hear, so it gives nothing away.
]]
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)
local Kit = require(script.Parent.Kit)

local S
local Dread = { Biting = false }

local LIVE = { Drop = true, Hunt = true, Silence = true, Overtime = true }
local TEETH = 22
local HINTS = 3 -- how often it mentions the bottle
local CLOSING = { Hands = 0.34, Drag = 0.4, Swallow = 0.55 } -- the others take their time
local CLOSE, HELD, GONE = 0.2, 0.42, 0.35 -- seconds the mouth takes to shut, stays shut, and lets go

function Dread:Init(services)
	S = services
	self._shown = Kit.Spring(0, 2, 1)
	self._beat, self._pulse, self._flare = 0, 0, 0
end

local function edge(parent, name, anchor, size, rotation, color)
	local frame = Kit.New("Frame", {
		Name = name,
		AnchorPoint = anchor,
		Position = UDim2.fromScale(anchor.X, anchor.Y),
		Size = size,
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.new(1, 1, 1),
		Parent = parent,
	})
	local gradient = Kit.New("UIGradient", {
		Rotation = rotation,
		Color = ColorSequence.new(color or Color3.new()),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.45, 0.55), NumberSequenceKeypoint.new(1, 1) }),
		Parent = frame,
	})
	return { frame = frame, gradient = gradient, size = size }
end

function Dread:Start()
	local gui, root = Kit.Screen("Dread", 5)
	self.Gui = gui
	self.Edges = {
		edge(root, "Left", Vector2.new(0, 0), UDim2.fromScale(0.34, 1), 0),
		edge(root, "Right", Vector2.new(1, 0), UDim2.fromScale(0.34, 1), 180),
		edge(root, "Top", Vector2.new(0, 0), UDim2.fromScale(1, 0.3), 90),
		edge(root, "Bottom", Vector2.new(0, 1), UDim2.fromScale(1, 0.3), 270),
	}
	-- Which way it is. Right, behind, left, ahead: quarters of a turn, clockwise from the front.
	self.Cues = {
		{ edge = edge(root, "CueAhead", Vector2.new(0, 0), UDim2.fromScale(1, 0.16), 90, Palette.Listener), turn = 0 },
		{ edge = edge(root, "CueRight", Vector2.new(1, 0), UDim2.fromScale(0.14, 1), 180, Palette.Listener), turn = 0.25 },
		{ edge = edge(root, "CueBehind", Vector2.new(0, 1), UDim2.fromScale(1, 0.2), 270, Palette.Listener), turn = 0.5 },
		{ edge = edge(root, "CueLeft", Vector2.new(0, 0), UDim2.fromScale(0.14, 1), 0, Palette.Listener), turn = 0.75 },
	}
	for _, cue in self.Cues do
		cue.level = 0
		cue.edge.frame.BackgroundTransparency = 1
		-- Strongest in the middle of its side, gone by the corners: a glow, not a bar.
		local across = cue.turn % 0.5 == 0
		cue.ends = {}
		for index, far in { 0, 1 } do
			local shade = Kit.New("Frame", {
				Name = "End",
				AnchorPoint = if across then Vector2.new(far, 0) else Vector2.new(0, far),
				Position = if across then UDim2.fromScale(far, 0) else UDim2.fromScale(0, far),
				Size = if across then UDim2.fromScale(0.5, 1) else UDim2.fromScale(1, 0.5),
				BackgroundTransparency = 1,
				BackgroundColor3 = Color3.new(),
				Parent = cue.edge.frame,
			})
			Kit.New("UIGradient", {
				Rotation = (if across then 0 else 90) + far * 180,
				Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.3, 0.12), NumberSequenceKeypoint.new(1, 1) }),
				Parent = shade,
			})
			cue.ends[index] = shade
		end
	end
	self.Order = Kit.Lettering(root, { Name = "Order", Text = "DO NOT MOVE", Cap = 46, Color = Palette.Listener, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.86) })
	self.Order.Instance.Visible = false
	-- From inside a cupboard: the slats of what is left of its door. The middle stays open.
	self.Slats = {}
	for index, y in { 0.02, 0.15, 0.28, 0.72, 0.85, 0.98 } do
		self.Slats[index] = Kit.New("Frame", { Name = "Slat", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, y), Size = UDim2.fromScale(1.02, 0.062), Rotation = (index % 3 - 1) * 0.35, BackgroundColor3 = Color3.new(), BackgroundTransparency = 1, Parent = root })
		Kit.New("Frame", { Name = "Lip", AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = Palette.Soot, BackgroundTransparency = 1, Parent = self.Slats[index] })
	end
	self.Word = Kit.Text({ Name = "Word", TextXAlignment = Enum.TextXAlignment.Center, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.785), Size = UDim2.fromOffset(640, 40), TextSize = 26, TextTransparency = 1, Parent = root })
	self._in = Kit.Spring(0, 2.4, 1)
	self._told, self._hints, self._hinting = 0, 0, false
	self.Flare = Kit.New("Frame", { Name = "Flare", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Palette.Listener, Parent = root })

	-- The horn from the inside: a black iris whose rim is the last thing you see.
	local biteGui, bite = Kit.Screen("Bite", 40) -- over everything, the announcement of it included
	self.BiteGui = biteGui
	self.Black = Kit.New("Frame", { Name = "Black", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(), Parent = bite })
	self.Mouth = Kit.New("Frame", { Name = "Mouth", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Parent = bite })
	self.Rim = Kit.Arc(self.Mouth, { Thickness = 5, Color = Palette.Listener, Radius = 0.5 })
	self.Teeth = {}
	for index = 1, TEETH do
		local path = Instance.new("Path2D")
		path.Thickness = 3
		path.Color3 = Palette.Listener
		path.Parent = self.Mouth
		self.Teeth[index] = path
	end
	gui.Enabled, biteGui.Enabled = false, false

	S.State.NoiseHeard:Connect(function(event)
		if event.k == Config.Noise.Scream then
			self._flare = 1
		elseif event.k == Config.Noise.Elim then
			self._pulse = 1
		end
	end)
	S.State.Eliminated:Connect(function(elim)
		if elim.id == S.State.Me.id and elim.cause == "Listener" then
			self:Bite(self:_how())
		end
	end)
	S.State.RoundChanged:Connect(function(round, previous)
		if round.phase ~= previous and not LIVE[round.phase] then
			self:_release()
		end
	end)
end

-- How it found you decides how it ends.
function Dread:_how(): string
	local monster, character = S.Listener or {}, S.Character or {}
	if self._loomed then
		return "Swallow" -- you moved
	end
	local at, here = monster.LastHeard, character.Position
	if at and here then
		local look = workspace.CurrentCamera.CFrame.LookVector
		if Vector3.new(at.X - here.X, 0, at.Z - here.Z):Dot(Vector3.new(look.X, 0, look.Z)) < 0 then
			return "Hands" -- it was behind you
		end
	end
	return if character.Stance == Config.Stance.Sprint then "Drag" else "Mouth"
end

function Dread:Bite(kind: string?)
	self.Biting = true
	self.Kind = kind or "Mouth"
	self._bite = 0
	self.BiteGui.Enabled = true
	if S.Audio and S.Audio.Play then
		S.Audio:Play("scream", { volume = 0.9, pitch = 1.25 })
	end
	self.Rim.Path.Visible = self.Kind == "Mouth" or self.Kind == "Swallow"
	self.Black.Size, self.Black.Position = UDim2.fromScale(1, 1), UDim2.new()
	self:_draw(0)
end

function Dread:_draw(shut: number)
	if self.Kind == "Hands" then
		self:_hands(shut)
	elseif self.Kind == "Drag" then
		self:_drag(shut)
	elseif self.Kind == "Swallow" then
		self:_swallow(shut)
	else
		self:_mouth(shut)
	end
end

local function stroke(path, points)
	local control = {}
	for index, point in points do
		control[index] = Path2DControlPoint.new(UDim2.fromScale(point.X, point.Y))
	end
	path.Visible = #points > 0
	path:SetControlPoints(control)
end

-- Fingers, round both sides of your face. Five and five, too long, with one joint more than there should be.
function Dread:_hands(shut: number)
	self.Mouth.Size = UDim2.fromScale(1, 1)
	for index, path in self.Teeth do
		if index > 20 then
			path.Visible = false
			continue
		end
		local finger, side = (index - 1) // 2, if index % 2 == 0 then 1 else -1
		if finger >= 10 then
			path.Visible = false
			continue
		end
		local row = finger % 5
		local double = finger >= 5 -- the second stroke gives each finger a thickness
		local y = 0.24 + row * 0.12 + (if double then 0.022 else 0)
		local reach = math.max(0, shut * 1.15 - row * 0.04) * (0.4 + 0.12 * math.sin(row * 1.4 + 0.6))
		local curl = 0.05 * shut + 0.02 * Kit.Hash(row * 3.1)
		local x = if side < 0 then 0 else 1
		stroke(path, {
			Vector2.new(x, y - 0.05),
			Vector2.new(x - side * reach * 0.42, y - 0.075),
			Vector2.new(x - side * reach * 0.75, y - 0.03),
			Vector2.new(x - side * reach * (if double then 0.96 else 1), y + curl),
		})
	end
end

-- You were running. The floor goes one way and you go the other.
function Dread:_drag(shut: number)
	self.Mouth.Size = UDim2.fromScale(1, 1)
	for index, path in self.Teeth do
		if index > 8 then
			path.Visible = false
			continue
		end
		local x = 0.18 + (index - 1) * 0.09 + 0.03 * Kit.Hash(index)
		local top = 0.95 - shut * (0.7 + 0.25 * Kit.Hash(index * 2.3))
		stroke(path, { Vector2.new(x, 1), Vector2.new(x + 0.02 * (Kit.Hash(index * 5.7) - 0.5), (1 + top) / 2), Vector2.new(x + 0.05 * (Kit.Hash(index * 9.1) - 0.5), top) })
	end
	self.Black.Size, self.Black.Position = UDim2.fromScale(1, 0.15 + 0.95 * shut), UDim2.fromScale(0, 0.95 - 0.95 * shut)
end

-- You moved. No teeth and no hurry: it only has to lower its head.
function Dread:_swallow(shut: number)
	local size = Kit.Viewport / Kit.Scale
	local across = math.max(size.X, size.Y) * (0.04 + 1.5 * shut)
	self.Mouth.Size = UDim2.fromOffset(across, across)
	for index, path in self.Teeth do
		local angle = index / #self.Teeth * 2 * math.pi
		local out = Vector2.new(math.cos(angle), math.sin(angle))
		stroke(path, if index % 2 == 0 then { Vector2.new(0.5, 0.5) + out * 0.5, Vector2.new(0.5, 0.5) + out * (0.24 - 0.1 * shut) } else {})
	end
end

function Dread:_release()
	self.Biting = false
	self._bite = nil
	self.BiteGui.Enabled = false
end

-- `shut`: 0 wide open, 1 closed on you.
function Dread:_mouth(shut: number)
	local size = Kit.Viewport / Kit.Scale
	local across = math.max(size.X, size.Y) * (1.5 - 1.42 * shut)
	self.Mouth.Size = UDim2.fromOffset(across, across)
	for index, path in self.Teeth do
		local angle = (index + Kit.Hash(index) * 0.5) / TEETH * 2 * math.pi
		local length = 0.09 + 0.2 * Kit.Hash(index * 3.3) + 0.12 * shut
		local out, along = Vector2.new(math.cos(angle), math.sin(angle)), Vector2.new(-math.sin(angle), math.cos(angle))
		local base, tip = out * 0.5, out * (0.5 - length) + along * (Kit.Hash(index * 7.1) - 0.5) * 0.05
		local points = {}
		for n, point in { base - along * 0.03, tip, base + along * 0.03 } do
			points[n] = Path2DControlPoint.new(UDim2.fromScale(0.5 + point.X, 0.5 + point.Y))
		end
		path.Visible = true
		path:SetControlPoints(points)
	end
end

function Dread:_stepBite(dt)
	if not self._bite then
		return
	end
	self._bite += dt
	local t = self._bite
	local close = CLOSING[self.Kind] or CLOSE
	if t >= close + HELD + GONE then
		self:_release()
		return
	end
	local calm = Kit.ReducedFlash or S.State.Settings ~= nil and S.State.Settings.gentle == true
	self.Mouth.Visible = not calm and t < close + 0.05
	if self.Mouth.Visible then
		self:_draw(math.min(1, t / close) ^ 2)
	end
	self.Black.BackgroundTransparency = if t < close
		then 1 - 0.9 * (t / close) ^ (if calm then 1 elseif self.Kind == "Drag" then 0.5 else 3)
		else math.clamp((t - close - HELD) / GONE, 0, 1)
	if t >= close then
		self.Black.Size, self.Black.Position = UDim2.fromScale(1, 1), UDim2.new()
	end
end

function Dread:_shelter(dt: number)
	local house = S.House or {}
	local inside, hidden = house.Inside ~= nil, house.Hidden == true
	self._in.Target = if inside then 1 else 0
	local shown = math.clamp(self._in:Step(dt), 0, 1)
	for _, slat in self.Slats do
		slat.BackgroundTransparency = 1 - 0.94 * shown
		slat.Lip.BackgroundTransparency = 1 - shown
	end
	-- Said each time it changes, then left alone.
	local word = if not inside then nil elseif hidden then "Hidden, for as long as you do not move." else "Stand still to hide."
	if word ~= self._word then
		self._word, self._told = word, 0
		if word then
			self.Word.Text = word
		end
	end
	-- It would rather chase a noise than wait for one. Said while you still have a bottle to try it with, and not every time.
	local looming = S.Listener ~= nil and S.Listener.Looming == true
	if looming and not self._hinting and self._hints < HINTS and (S.State.Self and S.State.Self.bottles or 0) > 0 then
		self._hints += 1
		self._hinting = true
		self.Word.Text = "Or throw a bottle. Far away."
		self._word, self._told = nil, 0
	elseif not looming and self._hinting then
		self._hinting = false
	end
	self._told += dt
	self.Word.TextSize = if Kit.Compact then 38 else 26
	self.Word.TextTransparency = if self._hinting
		then 1 - math.clamp((self._told - 0.8) / 0.4, 0, 1) -- first the order, then the way out
		elseif word and not looming then math.clamp((self._told - 2.6) / 0.8, 0, 1)
		else 1
end

function Dread:_cue(dt: number, near: number)
	local monster, character = S.Listener or {}, S.Character
	local at, here = monster.LastHeard, character and character.Position
	local fresh = math.clamp(1.6 - (monster.Quiet or math.huge) * 0.5, 0, 1) -- it fades like the sound did
	local turn
	if at and here and fresh > 0 then
		local look = workspace.CurrentCamera.CFrame.LookVector
		local offset = at - here
		turn = (math.atan2(offset.X, -offset.Z) - math.atan2(look.X, -look.Z)) / (2 * math.pi) % 1
	end
	local strength = fresh * math.clamp(near * 1.5 - 0.08, 0, 1) * (if S.State.Settings and S.State.Settings.gentle then 1.2 else 1)
	for _, cue in self.Cues do
		local wanted = 0
		if turn then
			local apart = math.abs((turn - cue.turn + 0.5) % 1 - 0.5)
			wanted = math.clamp(1 - apart / 0.2, 0, 1) * strength
		end
		cue.level += (wanted - cue.level) * (1 - math.exp(-dt * (if wanted > cue.level then 14 else 3)))
		cue.edge.frame.BackgroundTransparency = 1 - math.min(0.5, cue.level * 0.5)
		for _, shade in cue.ends do
			shade.BackgroundTransparency = 1 - math.min(1, cue.level * 2)
		end
	end
	local looming = monster.Looming == true
	if looming ~= self._looming then
		self._looming = looming
		self.Order.Instance.Visible = looming
		if looming then
			self.Order:Write(0.25)
		end
	end
	self._loomed = looming or (self._loomed and (monster.Quiet or 0) < 0.5)
end

function Dread:Step(dt)
	self:_stepBite(dt)
	local me = S.State.Me.state
	local wanted = me == "Tutorial" or (me == "Alive" and LIVE[S.State.Round.phase] == true)
	self._shown.Target = if wanted then 1 else 0
	local shown = math.clamp(self._shown:Step(dt), 0, 1)
	self.Gui.Enabled = shown > 0.01
	if not self.Gui.Enabled then
		return
	end
	local near = S.Listener and S.Listener.Proximity
	near = if type(near) == "number" then math.clamp(near, 0, 1) else 0
	local hush = S.Audio and S.Audio.Hush or 0
	self._beat += dt * (0.9 + near * 1.7) * (1 - hush)
	if self._beat >= 1 then
		self._beat %= 1
		self._pulse = math.max(self._pulse, near)
	end
	self._pulse *= math.exp(-dt * 5)
	self._flare *= math.exp(-dt * 6)
	-- The dark comes in to about half way. Further, and it would be hiding things you have a right to see.
	local reach = 0.72 + 0.62 * near + 0.16 * self._pulse + 0.06 * hush
	for index, entry in self.Edges do
		local size = entry.size
		entry.frame.Size = if index <= 2 then UDim2.fromScale(size.X.Scale * reach, 1) else UDim2.fromScale(1, size.Y.Scale * reach)
		entry.frame.BackgroundTransparency = 1 - shown * (0.62 + 0.36 * near)
	end
	self:_cue(dt, near)
	self:_shelter(dt)
	self.Flare.BackgroundTransparency = 1 - self._flare * (if Kit.ReducedFlash then 0.05 else 0.24)
end

return Dread
