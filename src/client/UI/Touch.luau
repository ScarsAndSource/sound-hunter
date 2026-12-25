--!nonstrict
--[[
	Thumb controls. Strike sits under the thumb and the rest orbit it, so every reach is the same small swing.
	A press sends a ring outwards, the way the sound it makes will.
]]
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)
local Kit = require(script.Parent.Kit)
local Hud = require(script.Parent.Hud)

local S
local Touch = { Shown = false }

local LIVE = { Drop = true, Hunt = true, Silence = true, Overtime = true }
local RIPPLES = 2

-- Physical pixels from the safe bottom-right corner on a 375 px tall phone. `gap` is where the ring is left open:
-- each control has its own, so a thumb learns them by shape.
local LAYOUT = {
	{ name = "Strike", action = "Strike", glyph = "Strike", radius = 40, reach = 0, turn = 0, gap = 0.125, weight = 2.5 },
	{ name = "Clap", action = "Clap", glyph = "Clap", radius = 30, reach = 102, turn = 92, gap = 0, weight = 2 },
	{ name = "Item", action = "Item", glyph = nil, radius = 30, reach = 102, turn = 134, gap = 0.5, weight = 2 },
	{ name = "Crouch", action = "CrouchToggle", glyph = "Crouch", radius = 28, reach = 102, turn = 176, gap = 0.75, weight = 2 },
	{ name = "Throw", action = "Throw", glyph = "Bottle", radius = 24, reach = 174, turn = 113, gap = 0.62, weight = 1.5 },
	{ name = "Sprint", action = "SprintToggle", glyph = "Sprint", radius = 24, reach = 174, turn = 157, gap = 0.88, weight = 1.5 },
}
local ORIGIN = Vector2.new(68, 74) -- Strike's centre, measured in from the corner

-- Grows a little on tablets, where a thumb has further to travel but more glass to aim at.
local function growth(): number
	return math.clamp(math.min(Kit.Viewport.X, Kit.Viewport.Y) / 375, 1, 1.45)
end

-- Centre of a control, in physical pixels in from the right and bottom safe edges.
function Touch.Place(entry): Vector2
	local angle = math.rad(entry.turn)
	return (ORIGIN + Vector2.new(-math.cos(angle), math.sin(angle)) * entry.reach) * growth()
end

function Touch.Layout()
	return LAYOUT
end

-- How much of the bottom edge the cluster covers, in canvas units. The HUD trace ends before it.
function Touch.LowWidth(): number
	local widest = 0
	for _, entry in LAYOUT do
		local at = Touch.Place(entry)
		if at.Y - entry.radius * growth() < 95 * growth() then
			widest = math.max(widest, at.X + entry.radius * growth())
		end
	end
	return widest / Kit.Scale
end

local function build(parent, entry)
	local button = Kit.New("TextButton", {
		Name = entry.name,
		Text = "",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Active = true,
		Selectable = false, -- a gamepad has its own buttons
		Parent = parent,
	})
	local face = Kit.New("Frame", { Name = "Face", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), Parent = button })
	local control = {
		entry = entry,
		button = button,
		face = face,
		ring = Kit.Arc(face, { Thickness = entry.weight, Radius = 0.47, From = entry.gap + 0.05, To = entry.gap + 0.95 }),
		sweep = Kit.Arc(face, { Thickness = entry.weight + 2, Radius = 0.47, From = 0, To = 0 }),
		glyph = Kit.Glyph(face, { Name = entry.glyph, Thickness = 2, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) }),
		press = Kit.Spring(1, 7, 0.38),
		shake = Kit.Spring(0, 11, 0.12),
		glow = Kit.Spring(0.6, 5, 1),
		ripples = {},
		nextRipple = 1,
		readyAt = 0,
		total = 1,
		swept = 0,
		label = entry.glyph,
	}
	for index = 1, RIPPLES do
		-- Control points are fractions of the frame, so growing the frame grows the ring without redrawing it.
		local frame = Kit.New("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Visible = false, Parent = button })
		control.ripples[index] = { frame = frame, arc = Kit.Arc(frame, { Thickness = 2, Radius = 0.5 }), age = 1 }
	end
	return control
end

function Touch:_press(control)
	if not self.Shown then
		return
	end
	local entry = control.entry
	S.Input:Press(entry.action)
	if (control.waiting or control.empty) and not control.toggle then
		-- Refused: the ring rattles instead of ringing.
		control.shake:Kick(if Kit.ReducedFlash then 90 else 260)
		return
	end
	control.press.Value = 0.84
	control.press.Velocity = 0
	local ripple = control.ripples[control.nextRipple]
	control.nextRipple = control.nextRipple % RIPPLES + 1
	ripple.age = 0
end

function Touch:_cooldown(control, readyAt, dt)
	local now = S.State.Now()
	readyAt = readyAt or 0
	if readyAt ~= control.readyAt then
		control.readyAt = readyAt
		control.total = math.max(0.1, readyAt - now)
		control.waiting = readyAt > now
	end
	local fraction = 1 - math.clamp((readyAt - now) / control.total, 0, 1)
	if control.waiting and fraction >= 1 then
		control.waiting = false
		control.press:Kick(3)
	end
	self:_sweep(control, if control.waiting then fraction else 0)
end

function Touch:_sweep(control, value)
	if math.abs(value - control.swept) > 0.008 or (value == 0 and control.swept ~= 0) then
		control.swept = value
		control.sweep:Set(0, value)
	end
end

function Touch:_layout()
	local size = Hud.Canvas()
	local _, _, right, bottom = Hud.Insets()
	local unit = growth() / Kit.Scale
	for _, control in self.Controls do
		local at = Touch.Place(control.entry) / Kit.Scale
		local across = math.max(control.entry.radius * 2 * unit, 44 / Kit.Scale)
		control.size = across
		control.button.Position = UDim2.fromOffset(size.X - right - at.X, size.Y - bottom - at.Y)
		control.button.Size = UDim2.fromOffset(across, across)
		control.glyph.Instance.Size = UDim2.fromOffset(across * 0.46, across * 0.46)
	end
	for index, stroke in self._bottles do
		stroke.Size = UDim2.fromOffset(2.5 * unit, 8 * unit)
		stroke.Position = UDim2.new(0.5, (index - 2) * 6 * unit, 0.5, self._throw.size * 0.5 + 4 * unit)
	end
end

-- The tutorial points at one control at a time. nil clears it.
function Touch:Hint(name: string?)
	self._hint = name
end

function Touch:Init(services)
	S = services
	self._slide = Kit.Spring(1, 2.2, 0.9)
	self._pulse = 0
end

function Touch:Start()
	local gui, root = Kit.Screen("Touch", 12)
	self.Gui = gui
	self.Root = root
	self.Cluster = Kit.New("Frame", { Name = "Cluster", Size = UDim2.fromScale(1, 1), Parent = root })
	self.Controls = {}
	for _, entry in LAYOUT do
		local control = build(self.Cluster, entry)
		control.toggle = entry.action == "CrouchToggle" or entry.action == "SprintToggle"
		self.Controls[entry.name] = control
		-- InputBegan per button: Activated waits for release and gives up when a second finger lands elsewhere.
		control.button.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				self:_press(control)
			end
		end)
	end
	self._throw = self.Controls.Throw
	self._bottles = {}
	for index = 1, Config.Bottle.Max do
		self._bottles[index] = Kit.Line({ AnchorPoint = Vector2.new(0.5, 0), Parent = self._throw.button })
	end
	self:_layout()
	Kit.Resized:Connect(function()
		self:_layout()
	end)
	gui.Enabled = false
end

function Touch:Step(dt)
	local me = S.State.Me.state
	local playing = me == "Tutorial" or (me == "Alive" and LIVE[S.State.Round.phase] == true)
	local wanted = playing and S.Input ~= nil and S.Input.Device == "Touch"
	if wanted and not self.Shown then
		self:_layout()
	end
	self.Shown = wanted
	self._slide.Target = if wanted then 0 else 1
	local slide = self._slide:Step(dt)
	self.Gui.Enabled = wanted or slide < 0.98
	if not self.Gui.Enabled then
		return
	end
	self.Cluster.Position = UDim2.fromOffset(slide * 300 / Kit.Scale, 0)

	local mine = S.State.Self
	local controls = self.Controls
	self:_cooldown(controls.Strike, mine.strikeReadyAt, dt)
	self:_cooldown(controls.Clap, mine.clapReadyAt, dt)

	-- On a phone this button is the item slot, so it also carries the Soft Boots clock.
	local worn = math.clamp(((mine.itemUntil or 0) - S.State.Now()) / Config.Item.SoftBootsTime, 0, 1)
	local item = mine.item or (if worn > 0 then "Boots" else nil)
	if controls.Item.label ~= item then
		controls.Item.label = item
		controls.Item.glyph:SetName(item)
		if item then
			controls.Item.press:Kick(5)
		end
	end
	controls.Item.empty = mine.item == nil
	self:_sweep(controls.Item, worn)
	controls.Throw.empty = (mine.bottles or 0) <= 0
	for index, stroke in self._bottles do
		stroke.BackgroundTransparency = if index <= (mine.bottles or 0) then 0 else 0.8
	end
	controls.Crouch.on = S.Input.WantCrouch == true
	controls.Sprint.on = S.Input.WantSprint == true

	self._pulse = (self._pulse + dt / 1.1) % 1
	for _, control in controls do
		local hinted = self._hint == control.entry.name
		control.glow.Target = if control.on or hinted then 1 elseif control.waiting or control.empty then 0.3 else 0.72
		local glow = control.glow:Step(dt)
		local color = Hud.Dim(Palette.Bone, glow)
		if control.drawnGlow == nil or math.abs(control.drawnGlow - glow) > 0.01 or control.drawnLabel ~= control.label then
			control.drawnGlow = glow
			control.drawnLabel = control.label
			control.glyph:SetColor(color)
			control.ring.Path.Color3 = Hud.Dim(Palette.Bone, if control.on or hinted then 1 else glow * 0.6)
		end
		control.ring.Path.Thickness = control.entry.weight + (if control.on then 2 else 0)
		control.sweep.Path.Color3 = Palette.Bone

		local scale = control.press:Step(dt)
		local shake = control.shake:Step(dt)
		control.face.Size = UDim2.fromScale(scale, scale)
		control.face.Position = UDim2.new(0.5, shake / Kit.Scale, 0.5, 0)

		if hinted and self._pulse < dt / 1.1 then
			control.ripples[control.nextRipple].age = 0
			control.nextRipple = control.nextRipple % RIPPLES + 1
		end
		for _, ripple in control.ripples do
			local showing = ripple.age < 1
			ripple.frame.Visible = showing
			if showing then
				ripple.age += dt / 0.55
				local out = 1 - (1 - math.min(1, ripple.age)) ^ 3
				ripple.frame.Size = UDim2.fromScale(0.94 + 0.85 * out, 0.94 + 0.85 * out)
				ripple.arc.Path.Color3 = Hud.Dim(Palette.Bone, (1 - out) * (if Kit.ReducedFlash then 0.5 else 1))
			end
		end
	end
end

return Touch
