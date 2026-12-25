--!nonstrict
-- The player's own body. It exists only on this client: the server just hears where it claims to be.
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Modifiers = require(Shared.Modifiers)
local Net = require(Shared.Net)
local Palette = require(Shared.Palette)
local Signal = require(Shared.Signal)
local Body = script.Parent.Parent.Body
local Motion = require(Body.Motion)
local Crumble = require(Body.Crumble)
local Quality = require(script.Parent.Parent.World.Quality)

local Character = {
	Active = false,
	Rig = nil,
	Humanoid = nil,
	Position = Vector3.new(0, Config.Body.RootHeight, 0), -- root centre; keeps its last value after death
	Yaw = 0,
	Stance = Config.Stance.Still,
	Speed = 0,
	Frozen = false, -- the tutorial holds the body still with this
	Spawned = Signal.new(), -- ()
	Despawned = Signal.new(), -- (died: boolean)
}

local S
local ROOT_HEIGHT = Config.Body.RootHeight
local STILL = Config.Stance.Still
local ACCELERATION, BRAKING = 62, 95
local FALL_LIMIT = 9 -- studs below the last safe floor before the body counts as lost
local SEND_EVERY = 1 / Config.Move.SendRate
local MOVING_PHASES = { Hunt = true, Silence = true, Overtime = true }
local OFF_STATES = { "Jumping", "FallingDown", "Ragdoll", "Climbing", "Swimming", "Flying", "Seated", "PlatformStanding" }

local root, outline
local speed, direction = 0, Vector3.zero
local moveStance = Config.Stance.Walk
local aimUntil = 0
local safe = Vector3.zero -- the last place with a floor under it
local lost = 0
local sinceSend, stillPackets = 0, 0
local sentPosition, sentYaw, sentStance
local crouchOnly = false
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include

local heard = 0 -- how recently, and how loudly, you made a noise

function Character:Init(services)
	S = services
end

local function floorBelow(position: Vector3, depth: number): RaycastResult?
	local folder = S.World.Folder
	if not folder then
		return nil
	end
	rayParams.FilterDescendantsInstances = { folder }
	return workspace:Raycast(position, Vector3.new(0, -depth, 0), rayParams)
end

local function buildHumanoid(model: Model): Humanoid
	local humanoid = model:FindFirstChildOfClass("Humanoid") or Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.AutomaticScalingEnabled = false
	humanoid.HipHeight = ROOT_HEIGHT - root.Size.Y / 2
	humanoid.UseJumpPower = true
	humanoid.JumpPower = 0
	humanoid.AutoJumpEnabled = false
	humanoid.AutoRotate = false
	humanoid.MaxSlopeAngle = 45
	humanoid.WalkSpeed = 0
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	for _, name in OFF_STATES do
		humanoid:SetStateEnabled(Enum.HumanoidStateType[name], false)
	end
	humanoid.Parent = model
	return humanoid
end

function Character:Spawn(position: Vector3, yaw: number?, colour: number?)
	if self.Active then
		self:Despawn()
	end
	local rig = S.Phantoms.NewRig(colour or S.State.Me.colour, { humanoid = true })
	root = rig.Root
	root.Anchored = true -- released once there is a floor to stand on
	root.CFrame = CFrame.new(position) * CFrame.Angles(0, yaw or 0, 0)
	rig.Model.Name = "Body"
	-- Round limbs hide their own lines from some sides, so your outline follows the camera like everybody else's.
	outline = S.Phantoms.Outline(rig)
	outline.FillTransparency = 0.55 -- the blazer and the sigil show through
	rig.Model.PrimaryPart = root
	self.Rig = rig
	self.Humanoid = buildHumanoid(rig.Model)
	self.Position, self.Yaw = position, yaw or 0
	self.Stance, self.Speed = STILL, 0
	self.Frozen = false
	self.Active = true
	speed, direction, lost, aimUntil = 0, Vector3.zero, 0, 0
	safe = position
	sinceSend, stillPackets = 0, 0
	sentPosition, sentYaw, sentStance = nil, nil, nil
	rig.Model.Parent = workspace
	-- The default controls, and the touch thumbstick, only wake up for the player's Character.
	Players.LocalPlayer.Character = rig.Model
	self.Spawned:Fire()
end

function Character:Despawn(died: boolean?)
	if not self.Active then
		return
	end
	self.Active = false
	local rig = self.Rig
	if died then
		self:_crumble(rig)
	end
	self.Rig, self.Humanoid = nil, nil
	self.Stance, self.Speed = STILL, 0
	root = nil
	if Players.LocalPlayer.Character == rig.Model then
		Players.LocalPlayer.Character = nil
	end
	rig:Destroy()
	self.Despawned:Fire(died == true)
end

function Character:_crumble(rig)
	local parts = {}
	for _, part in rig.Model:GetDescendants() do
		if part:IsA("BasePart") and part ~= root and part.Transparency < 0.95 then
			table.insert(parts, part)
		end
	end
	Crumble.Burst(parts, Palette.Echo(S.State.Me.colour), self.Position.Y - ROOT_HEIGHT, if Quality.Level == 1 then 70 else 180, workspace)
end

function Character:Teleport(position: Vector3, yaw: number?)
	self.Position = position
	if yaw then
		self.Yaw = yaw
	end
	safe, lost, speed = position, 0, 0
	if root then
		root.CFrame = CFrame.new(position) * CFrame.Angles(0, self.Yaw, 0)
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end
end

-- Plays the gesture at once; the noise itself comes back from the server.
function Character:Act(action: string)
	if not self.Active then
		return
	end
	if action == "Strike" or action == "Throw" then
		aimUntil = os.clock() + 0.45
		self.Rig:Act(action)
	elseif action == "Clap" then
		self.Rig:Act("Clap")
	end
	S.Camera:Punch(action)
end

-- May this body walk right now?
function Character:_free(): boolean
	if self.Frozen then
		return false
	end
	local state = S.State.Me.state
	return state == "Tutorial" or (state == "Alive" and MOVING_PHASES[S.State.Round.phase] == true)
end

function Character:Start()
	S.State.NoiseHeard:Connect(function(event)
		if event.w then
			heard = math.max(heard, math.clamp(event.r / 40, 0.45, 1))
		end
	end)
	S.State.Corrected:Connect(function(position)
		if self.Active and typeof(position) == "Vector3" then
			self:Teleport(position)
		end
	end)

	S.State.MeChanged:Connect(function(me, message)
		if not message then
			return
		end
		if me.state == "Alive" then
			if message.pos then
				self:Spawn(message.pos, message.yaw, me.colour)
			end
		elseif me.state == "Ghost" then
			self:Despawn(true)
		elseif me.state == "Lobby" then
			self:Despawn()
		end
	end)

	S.State.RoundChanged:Connect(function(round, previous)
		crouchOnly = Modifiers.Resolve(round.modifier).crouchOnly == true
		if round.phase ~= previous and (round.phase == "Replay" or round.phase == "Results") and S.State.Me.state ~= "Tutorial" then
			self:Despawn() -- the replay shows everybody, including you
		end
	end)

	-- The stock footstep script would play its own running loop on this body.
	task.spawn(function()
		local scripts = Players.LocalPlayer:WaitForChild("PlayerScripts", 10)
		local sounds = scripts and scripts:WaitForChild("RbxCharacterSounds", 10)
		if sounds and sounds:IsA("LocalScript") then
			sounds.Enabled = false
		end
	end)
end

function Character:_recover(dt: number)
	-- Landing anywhere solid counts as safe, however long the drop was: the gym gallery is a 16 stud fall.
	if math.abs(root.AssemblyLinearVelocity.Y) < 4 and floorBelow(self.Position, ROOT_HEIGHT + 0.8) then
		safe, lost = self.Position, 0
		return
	end
	-- Still falling with nothing underneath: give the server a moment to correct us, then go back to solid ground.
	if self.Position.Y < safe.Y - FALL_LIMIT and not floorBelow(self.Position, 60) then
		lost += dt
		if lost > 0.35 then
			self:Teleport(safe + Vector3.new(0, 0.1, 0))
		end
	else
		lost = 0
	end
end

function Character:_send(dt: number)
	if not (S.State.Me.state == "Alive" and MOVING_PHASES[S.State.Round.phase]) then
		return
	end
	sinceSend += dt
	if sinceSend < SEND_EVERY then
		return
	end
	local changed = not sentPosition
		or (self.Position - sentPosition).Magnitude > 0.05
		or math.abs(Motion.Wrap(self.Yaw - sentYaw)) > 0.06
		or self.Stance ~= sentStance
	if changed then
		stillPackets = 4 -- the remote is unreliable, so the final position is repeated
	elseif stillPackets > 0 then
		stillPackets -= 1
	elseif sinceSend < 1 then
		return
	end
	sinceSend = if sinceSend > SEND_EVERY * 2 then 0 else sinceSend - SEND_EVERY
	sentPosition, sentYaw, sentStance = self.Position, self.Yaw, self.Stance
	Net.Fire("Move", self.Position, self.Yaw, self.Stance)
end

function Character:Step(dt)
	Crumble.Step(dt)
	if not self.Active or not root then
		return
	end
	if not root.Parent then
		self:Despawn() -- something destroyed the model; the next Place message brings it back
		return
	end
	self.Position = root.Position

	local free = self:_free() and floorBelow(safe + Vector3.new(0, 0.5, 0), 14) ~= nil
	if root.Anchored == free then
		root.Anchored = not free
		root.AssemblyLinearVelocity = Vector3.zero
	end

	local wish = if free then Motion.WorldDirection(S.Input:MoveVector(), S.Camera.Yaw) else Vector3.zero
	local moving = wish.Magnitude > 0
	if moving then
		moveStance = Motion.Stance(true, S.Input.WantCrouch, S.Input.WantSprint, crouchOnly)
		direction = if speed < 1 then wish else direction:Lerp(wish, Motion.Blend(16, dt))
		direction = if direction.Magnitude > 0.05 then direction.Unit else wish
	end
	local target = if moving then Config.Move.Speed[moveStance] else 0
	speed = if free then Motion.Approach(speed, target, (if target > speed then ACCELERATION else BRAKING) * dt) else 0

	local humanoid = self.Humanoid
	humanoid.WalkSpeed = speed
	-- Runs after the default controls in the same frame, so this is the move that counts.
	humanoid:Move(if speed > 0.4 then direction else Vector3.zero)

	local velocity = root.AssemblyLinearVelocity
	local measured = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	self.Speed = if free then math.min(measured, speed + 2) else 0
	self.Stance = if speed > 0.6 then moveStance else STILL

	if os.clock() < aimUntil then
		self.Yaw = Motion.Turn(self.Yaw, S.Camera.Yaw, 20 * dt)
	elseif moving then
		self.Yaw = Motion.Turn(self.Yaw, Motion.YawOf(direction), 12 * dt)
	end
	root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, self.Yaw, 0)
	if free then
		root.AssemblyAngularVelocity = Vector3.zero
		self:_recover(dt)
	end

	-- A crouched body looks crouched even while it waits.
	local pose = if self.Stance == STILL and S.Input.WantCrouch and free then Config.Stance.Crouch else self.Stance
	local monster = S.Listener
	self.Rig.Fear = if not monster or self.Stance ~= STILL then 0 elseif monster.Looming then 1 else math.clamp((monster.Proximity - 0.6) * 2.2, 0, 0.8)
	self.Rig:Animate(self.Speed, pose, dt)
	-- You are drawn by your own noise like everybody else, and never quite lose sight of your hands.
	heard = math.max(0, heard - dt * 1.5)
	self.Rig:SetGlow(0.45 + 0.4 * heard)
	outline.OutlineTransparency = 1 - (0.5 + 0.4 * heard) * (1 - (S.Camera.Hidden or 0))
	outline.Enabled = not (S.House and S.House.Inside)
	self:_send(dt)
end

return Character
