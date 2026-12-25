--!nonstrict
-- A slider that is a string between two posts. Its tension is the value: slack and sagging when low, tight and
-- high-pitched when full. Drag it (it bends under your finger), let go and it rings.
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)
local Kit = require(script.Parent.Parent.Kit)
local Fx = require(script.Parent.Fx)

local String = {}

-- options: Position, Width, Height, Min, Max, Value, Step, Format(value), Changed(value), Released(value)
function String.new(parent: Instance, options)
	local width, height = options.Width, options.Height
	local low, high = options.Min, options.Max
	local readout = options.Readout or 90
	local run = width - readout
	local button = Kit.New("TextButton", {
		Name = options.Name or "String",
		Text = "",
		Position = options.Position,
		Size = UDim2.fromOffset(width, height),
	})
	for _, x in { 0, run } do
		Kit.Line({
			Position = UDim2.new(0, x, 0.5, -8),
			Size = UDim2.fromOffset(2, 16),
			BackgroundColor3 = Palette.Ash,
			Parent = button,
		})
	end
	local trace = Kit.Trace(button, { Size = UDim2.new(0, run, 1, 0), Thickness = 2, Points = 40 })
	local bead = Kit.Line({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(3, options.Bead or 20),
		Parent = button,
	})
	local label = Kit.Text({
		FontFace = Kit.MonoBold,
		TextSize = options.TextSize or 18,
		TextXAlignment = Enum.TextXAlignment.Right,
		Position = UDim2.fromOffset(run, 0),
		Size = UDim2.new(0, readout, 1, 0),
		Parent = button,
	})
	local self = { Instance = button, Value = options.Value }
	local energy, pluck, stop = 0, 0, nil
	local drag

	local function fraction()
		return math.clamp((self.Value - low) / (high - low), 0, 1)
	end
	local function draw(clock: number)
		local tension = fraction()
		local sag = (1 - tension) * 0.62
		local beat = math.sin(clock * (16 + tension * 44)) * energy
		local lobes = 2 + math.floor(tension * 5)
		local function shape(x)
			local y = -sag * 4 * x * (1 - x)
			if pluck ~= 0 then
				y += pluck * (if x < tension then x / math.max(tension, 0.02) else (1 - x) / math.max(1 - tension, 0.02))
			end
			return y + math.sin(x * math.pi) * math.sin(x * math.pi * lobes) * beat
		end
		trace:Draw(shape)
		bead.Position = UDim2.new(0, tension * run, 0.5, -shape(tension) * height * 0.5)
	end
	local function wake()
		if stop then
			return
		end
		stop = Kit.OnStep(button, function(dt, clock)
			energy *= math.exp(-dt * 3.2)
			if energy < 0.01 and not drag then
				energy = 0
				stop()
				stop = nil
			end
			draw(clock)
		end)
	end
	local function show()
		label.Text = options.Format(self.Value)
	end
	function self:Set(value: number, quiet: boolean?)
		local step = options.Step or 0.05
		value = math.clamp(math.floor(value / step + 0.5) * step, low, high)
		if value ~= self.Value then
			self.Value = value
			show()
			if not quiet then
				options.Changed(value)
			end
		end
	end

	local release = 0
	function self:Nudge(direction: number)
		self:Set(self.Value + direction * (high - low) / 10)
		energy = 0.5
		wake()
		-- Holding the stick is one change, not ten.
		release += 1
		local mine = release
		task.delay(0.4, function()
			if release == mine and button.Parent then
				options.Released(self.Value)
			end
		end)
	end
	Fx.Focus(button, function(direction)
		self:Nudge(direction)
	end)
	button.SelectionGained:Connect(function()
		energy = 0.4
		trace:SetColor(Palette.Signal)
		wake()
	end)
	button.SelectionLost:Connect(function()
		trace:SetColor(Palette.Bone)
	end)

	local function follow(input)
		local x = (input.Position.X - button.AbsolutePosition.X) / Kit.Scale
		local y = (input.Position.Y - button.AbsolutePosition.Y) / Kit.Scale
		self:Set(low + math.clamp(x / run, 0, 1) * (high - low))
		pluck = math.clamp((height * 0.5 - y) / (height * 0.5), -0.9, 0.9)
		wake()
	end
	button.InputBegan:Connect(function(input)
		if Fx.IsPress(input) then
			drag = input
			trace:SetColor(Palette.Signal)
			follow(input)
		end
	end)
	local moved = UserInputService.InputChanged:Connect(function(input)
		if drag and Fx.SamePress(drag, input) then
			follow(input)
		end
	end)
	local ended = UserInputService.InputEnded:Connect(function(input)
		if drag and Fx.SamePress(drag, input) then
			drag = nil
			energy = math.max(0.35, math.abs(pluck))
			pluck = 0
			trace:SetColor(Palette.Bone)
			wake()
			options.Released(self.Value)
		end
	end)
	button.Destroying:Connect(function()
		moved:Disconnect()
		ended:Disconnect()
	end)
	show()
	draw(0)
	button.Parent = parent
	return self
end

return String
