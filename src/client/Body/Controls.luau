--!nonstrict
-- One move vector for keyboard, thumbstick and touch. Prefers the default PlayerModule, and reads the devices itself
-- when that module is missing or has changed shape.
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Controls = {}

local DEADZONE = 0.2
local stick = Vector2.zero
local module
local started = false

local KEYS = {
	{ Enum.KeyCode.W, 0, -1 },
	{ Enum.KeyCode.Up, 0, -1 },
	{ Enum.KeyCode.S, 0, 1 },
	{ Enum.KeyCode.Down, 0, 1 },
	{ Enum.KeyCode.A, -1, 0 },
	{ Enum.KeyCode.Left, -1, 0 },
	{ Enum.KeyCode.D, 1, 0 },
	{ Enum.KeyCode.Right, 1, 0 },
}

function Controls.Start()
	if started then
		return
	end
	started = true
	UserInputService.InputChanged:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Thumbstick1 then
			stick = Vector2.new(input.Position.X, input.Position.Y)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Thumbstick1 then
			stick = Vector2.zero
		end
	end)
	task.spawn(function()
		local scripts = Players.LocalPlayer:WaitForChild("PlayerScripts", 10)
		local source = scripts and scripts:WaitForChild("PlayerModule", 10)
		if not source then
			return
		end
		local ok, controls = pcall(function()
			return require(source):GetControls()
		end)
		if ok and controls and type(controls.GetMoveVector) == "function" then
			module = controls
		end
	end)
end

local function own(): Vector3
	local x, z = 0, 0
	if not UserInputService:GetFocusedTextBox() then
		for _, key in KEYS do
			if UserInputService:IsKeyDown(key[1]) then
				x += key[2]
				z += key[3]
			end
		end
	end
	if stick.Magnitude > DEADZONE then
		x += stick.X
		z -= stick.Y
	end
	return Vector3.new(math.clamp(x, -1, 1), 0, math.clamp(z, -1, 1))
end

-- X is right, Z is backwards, as in the default control module.
function Controls.Move(): Vector3
	if module then
		local ok, vector = pcall(module.GetMoveVector, module)
		if ok and typeof(vector) == "Vector3" then
			return if vector.Magnitude > DEADZONE then vector else Vector3.zero
		end
		module = nil
	end
	return own()
end

return Controls
