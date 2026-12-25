--!nonstrict
-- Turns keys, sticks and touches into actions, and decides who is allowed to act right now.
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local HapticService = game:GetService("HapticService")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Signal = require(Shared.Signal)
local Controls = require(script.Parent.Parent.Body.Controls)

local Input = {
	Pressed = Signal.new(), -- (action) it was accepted
	Denied = Signal.new(), -- (action) not ready, or nothing to use
	Tapped = Signal.new(), -- (Vector2? screen position, nil for the middle of the screen) with a free pointer
	DeviceChanged = Signal.new(), -- (device)
	Device = "Keyboard",
	Enabled = true,
	MenuOpen = false, -- menus set this; it frees the mouse and stops the body
	WantCrouch = false,
	WantSprint = false,
}

local S
local SINK, PASS = Enum.ContextActionResult.Sink, Enum.ContextActionResult.Pass
local LIVE = { Hunt = true, Silence = true, Overtime = true }
local MOUSE_RATE = Vector2.new(0.0042, 0.0034) -- radians per pixel
local STICK_RATE = Vector2.new(3.3, 2.3) -- radians per second
local TOUCH_RATE = 3 -- radians for a swipe as tall as the screen
local TAP_TIME, TAP_TRAVEL = 0.35, 12

local crouchHeld, crouchToggled, sprintHeld, sprintToggled = false, false, false, false
local sprintUsed = false -- the sprint toggle has moved the body since it was pressed
local idle = 0
local lookStick = Vector2.zero
local pixels, zoom = Vector2.zero, 0
local touches, touchCount = {}, 0
local dragging = false
local mouseAt = Vector2.zero
local readyAt = {} -- local gates, so holding a key does not flood the server while its answer is on the way

local function flat(position: Vector3): Vector2
	return Vector2.new(position.X, position.Y)
end

local function deviceOf(inputType: Enum.UserInputType): string?
	if inputType == Enum.UserInputType.Touch then
		return "Touch"
	elseif inputType.Name:sub(1, 7) == "Gamepad" then
		return "Gamepad"
	elseif inputType == Enum.UserInputType.Keyboard or inputType.Name:sub(1, 5) == "Mouse" then
		return "Keyboard"
	end
	return nil
end

function Input:Init(services)
	S = services
end

function Input:_refresh()
	Input.WantCrouch = crouchHeld or crouchToggled
	Input.WantSprint = (sprintHeld or sprintToggled) and not Input.WantCrouch
end

function Input:_release()
	crouchHeld, sprintHeld, sprintToggled = false, false, false
	dragging = false
	self:_refresh()
end

-- A round in progress and a body of your own.
function Input.Live(): boolean
	return S.State.Me.state == "Alive" and LIVE[S.State.Round.phase] == true
end

function Input:SetEnabled(on: boolean)
	self.Enabled = on
	if not on then
		self:_release()
	end
end

-- X right, Z back. Zero while a menu has the player's attention.
function Input:MoveVector(): Vector3
	if not self.Enabled or self.MenuOpen or GuiService.MenuIsOpen then
		return Vector3.zero
	end
	return Controls.Move()
end

-- Radians to turn since the last call: X to the right, Y downwards.
function Input:TakeLook(dt: number): Vector2
	local look = pixels
	pixels = Vector2.zero
	if not self.Enabled or self.MenuOpen then
		return Vector2.zero
	end
	local sensitivity = math.clamp(tonumber(S.State.Settings.sensitivity) or 1, 0.1, 5)
	if self.Device == "Touch" then
		local camera = workspace.CurrentCamera
		look *= TOUCH_RATE / math.max(camera and camera.ViewportSize.Y or 720, 200)
	else
		look *= MOUSE_RATE
	end
	if lookStick.Magnitude > 0.14 then
		-- A curved response: small tilts aim, full tilts turn.
		local power = lookStick.Magnitude ^ 1.7 / lookStick.Magnitude
		look += Vector2.new(lookStick.X, -lookStick.Y) * power * STICK_RATE * dt
	end
	return look * sensitivity
end

-- Pixels dragged and zoom steps since the last call, for cameras that pan.
function Input:TakeDrag(): (Vector2, number)
	local drag, steps = pixels, zoom
	pixels, zoom = Vector2.zero, 0
	return drag, steps
end

function Input:LookStick(): Vector2
	return if lookStick.Magnitude > 0.14 and self.Enabled and not self.MenuOpen then lookStick else Vector2.zero
end

function Input:Rumble(strength: number, seconds: number)
	if self.Device ~= "Gamepad" then
		return
	end
	task.spawn(function()
		local pad, motor = Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Small
		pcall(function()
			if HapticService:IsVibrationSupported(pad) then
				HapticService:SetMotor(pad, motor, strength)
				task.wait(seconds)
				HapticService:SetMotor(pad, motor, 0)
			end
		end)
	end)
end

local function gate(action: string, seconds: number): boolean
	local now = S.State.Now()
	if now < (readyAt[action] or 0) then
		return false
	end
	readyAt[action] = now + seconds
	return true
end

-- Checks what the server will check, so a refused press gives feedback at once.
local function allowed(action: string): boolean
	local me, now = S.State.Self, S.State.Now()
	if action == "Strike" then
		return now >= (me.strikeReadyAt or 0) and gate(action, Config.Strike.Cooldown)
	elseif action == "Clap" then
		return now >= (me.clapReadyAt or 0) and gate(action, 0.5)
	elseif action == "Throw" then
		return (me.bottles or 0) > 0 and gate(action, Config.Bottle.Cooldown)
	elseif action == "Item" then
		return me.item ~= nil and gate(action, 0.4)
	end
	return false
end

function Input:_perform(action: string): boolean
	local state = S.State.Me.state
	if state == "Lobby" then
		if action ~= "Clap" or not gate("LobbyClap", 0.45) then
			return false
		end
		Net.Fire("Act", "Clap")
		return true
	elseif state == "Tutorial" then
		return S.Tutorial:Act(action)
	elseif not Input.Live() or not S.Character.Active then
		return false
	end
	if not allowed(action) then
		self.Denied:Fire(action)
		self:Rumble(0.12, 0.05)
		return false
	end
	if action == "Strike" then
		Net.Fire("Act", "Strike", S.Camera.Yaw)
		self:Rumble(0.6, 0.12)
	elseif action == "Throw" then
		Net.Fire("Act", "Throw", S.Camera.Aim)
		self:Rumble(0.25, 0.08)
	elseif action == "Clap" then
		Net.Fire("Act", "Clap")
		self:Rumble(0.45, 0.1)
	else
		Net.Fire("Act", "UseItem")
		self:Rumble(0.3, 0.1)
	end
	S.Character:Act(action)
	return true
end

-- Every route to an action ends here: keys, triggers and the touch buttons.
function Input:Press(action: string)
	if not self.Enabled then
		return
	end
	if action == "CrouchToggle" then
		crouchToggled = not crouchToggled
		sprintToggled = false
	elseif action == "SprintToggle" then
		sprintToggled = not sprintToggled
		sprintUsed = false
		crouchToggled = false
	elseif not self:_perform(action) then
		return
	end
	self:_refresh()
	self.Pressed:Fire(action)
end

-- True when the press belongs to the game and not to a menu.
function Input:_mine(input: InputObject): boolean
	if not self.Enabled or UserInputService:GetFocusedTextBox() then
		return false
	end
	if deviceOf(input.UserInputType) == "Gamepad" and GuiService.SelectedObject then
		return false
	end
	local state = S.State.Me.state
	return state == "Lobby" or ((state == "Alive" or state == "Tutorial") and not self.MenuOpen)
end

function Input:_bind(name: string, action: string, ...)
	ContextActionService:BindActionAtPriority("SoundHunter" .. name, function(_, state, input)
		if state ~= Enum.UserInputState.Begin or not self:_mine(input) then
			return PASS
		end
		if S.State.Me.state == "Lobby" and action ~= "Clap" then
			return PASS
		end
		self:Press(action)
		return SINK
	end, false, Enum.ContextActionPriority.High.Value, ...)
end

function Input:_pointer(input: InputObject)
	local mode = S.Camera.Mode
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		if mode == "Ghost" then
			self.Tapped:Fire(flat(input.Position))
		elseif self:_mine(input) and S.State.Me.state ~= "Lobby" then
			self:Press("Strike")
		end
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		if mode == "Ghost" then
			dragging = true
		elseif self:_mine(input) and S.State.Me.state ~= "Lobby" then
			self:Press("Throw")
		end
	elseif input.UserInputType == Enum.UserInputType.Touch then
		local at = flat(input.Position)
		local camera = workspace.CurrentCamera
		-- The left side belongs to the thumbstick, even in the frames where it has not claimed the touch yet.
		if mode == "Follow" and camera and at.X < camera.ViewportSize.X * 0.4 then
			return
		end
		touches[input] = { at = at, travel = 0, time = os.clock() }
		touchCount += 1
	end
end

function Input:_moved(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseMovement then
		local at = flat(input.Position)
		if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
			pixels += flat(input.Delta)
		elseif dragging then
			pixels += at - mouseAt
		end
		mouseAt = at
	elseif input.UserInputType == Enum.UserInputType.MouseWheel then
		zoom += input.Position.Z
	elseif input.UserInputType == Enum.UserInputType.Touch then
		local touch = touches[input]
		if not touch then
			return
		end
		local at = flat(input.Position)
		local delta = at - touch.at
		if touchCount >= 2 then
			for other, entry in touches do
				if other ~= input then
					local change = (at - entry.at).Magnitude - (touch.at - entry.at).Magnitude
					zoom += change / 60
					break
				end
			end
			pixels += delta / touchCount
			touch.travel += TAP_TRAVEL -- a pinch never counts as a tap
		else
			pixels += delta
		end
		touch.at = at
		touch.travel += delta.Magnitude
	elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
		lookStick = flat(input.Position)
	end
end

function Input:_ended(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		dragging = false
	elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
		lookStick = Vector2.zero
	end
	local touch = touches[input]
	if touch then
		touches[input] = nil
		touchCount -= 1
		if touch.travel < TAP_TRAVEL and os.clock() - touch.time < TAP_TIME then
			self.Tapped:Fire(touch.at)
		end
	end
end

function Input:Start()
	Controls.Start()
	local key = Enum.KeyCode
	self:_bind("Clap", "Clap", key.Space, key.ButtonA)
	self:_bind("Item", "Item", key.E, key.ButtonX)
	self:_bind("Crouch", "CrouchToggle", key.C, key.ButtonB)
	self:_bind("Strike", "Strike", key.ButtonR2)
	self:_bind("Throw", "Throw", key.ButtonL2)
	self:_bind("SprintPad", "SprintToggle", key.ButtonL3)

	local priority = Enum.ContextActionPriority.High.Value
	ContextActionService:BindActionAtPriority("SoundHunterHolds", function(_, state, input)
		local down = state == Enum.UserInputState.Begin and self:_mine(input)
		if input.KeyCode == key.LeftShift then
			sprintHeld = down
			if down then
				crouchToggled = false
			end
		else
			crouchHeld = down
		end
		self:_refresh()
		return PASS
	end, false, priority, key.LeftShift, key.LeftControl)

	ContextActionService:BindActionAtPriority("SoundHunterGhostPad", function(_, state)
		if state == Enum.UserInputState.Begin and S.Camera.Mode == "Ghost" and not GuiService.SelectedObject and not self.MenuOpen then
			self.Tapped:Fire(nil)
			return SINK
		end
		return PASS
	end, false, priority + 1, key.ButtonA)

	UserInputService.InputBegan:Connect(function(input, processed)
		if not processed then
			self:_pointer(input)
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		self:_moved(input)
	end)
	UserInputService.InputEnded:Connect(function(input)
		self:_ended(input)
	end)
	UserInputService.WindowFocusReleased:Connect(function()
		self:_release()
	end)
	UserInputService.LastInputTypeChanged:Connect(function(inputType)
		self:_device(inputType)
	end)
	self:_device(UserInputService:GetLastInputType())
	if self.Device == "Keyboard" and UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		self:_device(Enum.UserInputType.Touch)
	end

	S.State.MeChanged:Connect(function(_, message)
		if message then
			crouchToggled = false
			table.clear(readyAt)
			self:_release()
		end
	end)
end

function Input:_device(inputType: Enum.UserInputType)
	local device = deviceOf(inputType)
	if device and device ~= self.Device then
		self.Device = device
		pixels = Vector2.zero
		self.DeviceChanged:Fire(device)
	end
end

function Input:Step(dt)
	if self.MenuOpen and (sprintHeld or crouchHeld or sprintToggled) then
		self:_release()
	end
	if sprintToggled then
		-- The toggle lasts for one run: stopping ends it.
		if self:MoveVector().Magnitude > 0 then
			sprintUsed = true
			idle = 0
		elseif sprintUsed then
			idle += dt
			if idle > 0.25 then
				sprintToggled = false
				self:_refresh()
			end
		end
	end

	local state = S.State.Me.state
	local lock = self.Enabled
		and not self.MenuOpen
		and self.Device ~= "Touch"
		and (state == "Alive" or state == "Tutorial")
		and S.Camera.Mode == "Follow"
		and not GuiService.MenuIsOpen
		and not UserInputService:GetFocusedTextBox()
	local behavior = if lock then Enum.MouseBehavior.LockCenter else Enum.MouseBehavior.Default
	if UserInputService.MouseBehavior ~= behavior then
		UserInputService.MouseBehavior = behavior
		pixels = Vector2.zero
	end
	if UserInputService.MouseIconEnabled == lock then
		UserInputService.MouseIconEnabled = not lock
	end
end

return Input
