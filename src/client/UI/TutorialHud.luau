--!nonstrict
-- The tutorial speaks one line at a time: what to do, what to press, and a string that hums louder as you get there.
local ContextActionService = game:GetService("ContextActionService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)
local Kit = require(script.Parent.Kit)
local Hud = require(script.Parent.Hud)

local S
local TutorialHud = { Shown = false }

local STEPS = 4
local SIZE = 100 -- the headline is set at this size and scaled to fit
local EM_WIDTH = 0.36 -- average letter width of the headline face, as a part of TextSize
local GLYPH_FOR = { Strike = "Strike", Clap = "Clap", Throw = "Bottle", Crouch = "Crouch", Sprint = "Sprint" }

-- Which control each step is about, and what it is called on each device. Touch points at the button itself.
local CONTROLS = {
	Walk = { Keyboard = "W A S D", Gamepad = "LEFT STICK", Touch = "LEFT THUMB" },
	Crouch = { Keyboard = "C", Gamepad = "B" },
	Clap = { Keyboard = "SPACE", Gamepad = "A" },
	Throw = { Keyboard = "RIGHT MOUSE", Gamepad = "LT" },
	Strike = { Keyboard = "LEFT MOUSE", Gamepad = "RT" },
	Sprint = { Keyboard = "SHIFT", Gamepad = "L3" },
}

-- Words in the instruction decide the control, so the tutorial can be reworded or reordered without touching this file.
local HINTS = {
	{ "throw", "Throw" }, { "bottle", "Throw" }, { "clap", "Clap" }, { "crouch", "Crouch" }, { "sneak", "Crouch" },
	{ "strike", "Strike" }, { "hit", "Strike" }, { "sprint", "Sprint" }, { "run", "Sprint" }, { "walk", "Walk" }, { "move", "Walk" },
}

function TutorialHud.ControlFor(text: string): string?
	local low = text:lower()
	for _, hint in HINTS do
		if low:find("%f[%a]" .. hint[1]) then
			return hint[2]
		end
	end
	return nil
end

function TutorialHud:_device(): string
	return S.Input and S.Input.Device or "Keyboard"
end

function TutorialHud:_layout()
	local size = Hud.Canvas()
	local k = Hud.TypeScale()
	local _, top, right = Hud.Insets()
	-- On a phone the thumb cluster takes the right side, so the line stops short of it.
	local width = math.min(620 * k, size.X * (if self:_device() == "Touch" then 0.56 else 0.7))
	self.Block.Size = UDim2.fromOffset(width, 150 * k)
	self._blockAt = Vector2.new(math.min((size.X - width) / 2, size.X * 0.2), size.Y * 0.17)
	local scale = math.min(0.84 * math.min(k, 1.25), width / math.max(1, utf8.len(self._text) or #self._text) / (SIZE * EM_WIDTH))
	self._scale.Scale = scale
	self.Line.even = 1 / scale
	local height = SIZE * scale
	self.String.Instance.Size = UDim2.fromOffset(width, 34 * k)
	self.String.Instance.Position = UDim2.fromOffset(0, height + 2)
	self.Key.TextSize = 18 * k
	self.Key.Position = UDim2.fromOffset(0, height + 38 * k)
	self.Key.Size = UDim2.fromOffset(width, 24 * k)
	self.Plate.Size = UDim2.fromOffset(40 * k, 40 * k)
	self.Plate.Position = UDim2.fromOffset(20 * k, height + 58 * k)
	self.Glyph.Instance.Size = UDim2.fromOffset(20 * k, 20 * k)
	local tall = math.max(46, 45 / Kit.Scale)
	self.Skip.Instance.Size = UDim2.fromOffset(170 * k, tall)
	self.Skip.Instance.Position = UDim2.fromOffset(size.X - right - 40, top + 24)
	self.Skip.Label.TextSize = 22 * k
end

function TutorialHud:_control()
	local control = self._text ~= "" and TutorialHud.ControlFor(self._text) or nil
	local device = self:_device()
	local names = control and CONTROLS[control]
	local name = names and names[device]
	self.Key.Text = name or ""
	self.Skip:SetText(if device == "Touch" then "SKIP" elseif device == "Gamepad" then "Y  SKIP" else "BACKSPACE  SKIP")
	-- Touch has no key to name, so the plate shows the mark that is on the button and the button itself pulses.
	local glyph = if device == "Touch" and control and not name then GLYPH_FOR[control] else nil
	self.Plate.Visible = glyph ~= nil
	self.Glyph:SetName(glyph)
	if S.Touch and S.Touch.Hint then
		S.Touch:Hint(if self.Shown and glyph then control else nil)
	end
end

function TutorialHud:_say(step: number, text: string?)
	self._step = step
	self._text = text or ""
	self.Line:SetText(self._text:upper())
	self.Line:Kick(120)
	self._ring = 1
	self._fill.Target = math.clamp((step - 1) / STEPS, 0, 1)
	self._since = 0
	self:_control()
	self:_layout()
end

function TutorialHud:_skip()
	S.Tutorial:Skip()
end

function TutorialHud:Init(services)
	S = services
	self._text, self._step, self._ring, self._since = "", 1, 0, 0
	self._fill = Kit.Spring(0, 1.6, 0.8)
	self._show = Kit.Spring(0, 2, 1)
end

function TutorialHud:Start()
	local gui, root = Kit.Screen("TutorialHud", 13)
	self.Gui = gui
	self.Block = Kit.New("Frame", { Name = "Instruction", Parent = root })
	self.Line = Kit.Slit(self.Block, { Text = "", TextSize = SIZE, Width = 2600, Slices = 18, Amp = 1.2 })
	self._scale = Instance.new("UIScale")
	self._scale.Parent = self.Line.Instance
	self.Line.even = 1
	local update = self.Line._update
	self.Line._update = function(this, dt, clock)
		if self.Shown then
			update(this, dt, clock)
		end
	end
	self.String = Kit.Trace(self.Block, { Points = 50, Thickness = 1.5 })
	self.Key = Hud.Label({ FontFace = Kit.MonoBold, TextColor3 = Palette.Ash, Parent = self.Block })
	self.Plate = Kit.New("Frame", { Name = "Key", AnchorPoint = Vector2.new(0.5, 0.5), Visible = false, Parent = self.Block })
	Kit.Arc(self.Plate, { Thickness = 1.5, Color = Palette.Ash, From = 0.06, To = 0.94 })
	self.Glyph = Kit.Glyph(self.Plate, { Thickness = 2, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) })
	self.Skip = Kit.WordButton(root, { Name = "Skip", Text = "SKIP", TextSize = 22, Align = Enum.TextXAlignment.Right, AnchorPoint = Vector2.new(1, 0), Color = Palette.Ash, Accent = Palette.Bone })
	self.Skip.Pressed:Connect(function()
		self:_skip()
	end)
	-- The mouse is locked to the camera here, so the word also needs a key.
	ContextActionService:BindAction("SoundHunterSkip", function(_, state)
		if state == Enum.UserInputState.Begin and self.Shown then
			self:_skip()
			return Enum.ContextActionResult.Sink
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.Backspace, Enum.KeyCode.ButtonY)
	self:_layout()

	if S.Tutorial then
		S.Tutorial.StepChanged:Connect(function(step, text)
			self:_say(step, text)
		end)
		S.Tutorial.Finished:Connect(function()
			self._fill.Target = 1
			self._ring = 1.4
		end)
	end
	if S.Input and S.Input.DeviceChanged then
		S.Input.DeviceChanged:Connect(function()
			self:_control()
			self:_layout()
		end)
	end
	Kit.Resized:Connect(function()
		self:_layout()
	end)
	gui.Enabled = false
end

function TutorialHud:Step(dt)
	local wanted = S.State.Me.state == "Tutorial"
	if wanted ~= self.Shown then
		self.Shown = wanted
		if wanted then
			self._fill.Value, self._fill.Velocity = 0, 0
		end
		self:_control()
	end
	self._show.Target = if wanted then 1 else 0
	local show = self._show:Step(dt)
	self.Gui.Enabled = show > 0.01
	if not self.Gui.Enabled then
		return
	end
	local clock = os.clock()
	self.Block.Position = UDim2.fromOffset(self._blockAt.X, self._blockAt.Y - (1 - show) * Hud.Canvas().Y * 0.6)
	self.Line.Amp = 1.2 * self.Line.even

	-- Progress inside a step is shown when the tutorial can measure it.
	local progress = S.Tutorial and S.Tutorial.Progress
	if type(progress) == "number" and wanted then
		self._fill.Target = math.clamp((self._step - 1 + math.clamp(progress, 0, 1)) / STEPS, self._fill.Target, 1)
	end
	local fill = math.clamp(self._fill:Step(dt), 0, 1)
	self._ring *= math.exp(-dt * 2)
	local ring = self._ring * (if Kit.ReducedFlash then 0.4 else 1)
	self.String:Draw(function(x)
		-- The charged part hums; the rest is a dead string. The edge between them is what moves.
		local charged = math.clamp((fill - x) * 14, 0, 1)
		local hum = math.sin(x * 62 - clock * 19) * (0.3 + 0.2 * math.noise(x * 9, clock * 3)) * charged
		return math.clamp(hum + math.sin(x * math.pi * 7) * math.sin(clock * 40) * ring * 0.7 * math.sin(x * math.pi), -1, 1)
	end)
end

return TutorialHud
