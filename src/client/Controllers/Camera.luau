--!nonstrict
-- The only place that decides which camera is running. Lobby and Ghost supply their own framing.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Signal = require(Shared.Signal)
local Client = script.Parent.Parent
local Kit = require(Client.UI.Kit)
local Motion = require(Client.Body.Motion)
local Aim = require(Client.Body.Aim)

local Camera = {
	Mode = "Lobby",
	Yaw = 0,
	Pitch = 0,
	Aim = Vector3.new(0, 0, -1), -- what to send with Throw
	Hidden = 0, -- how transparent your own body is: 0 to 1
	Target = Vector3.zero, -- the point in the world under the crosshair
	ModeChanged = Signal.new(), -- (mode, previous)
}

local S
local UP = Vector3.new(0, 1, 0)
local PITCH_MIN, PITCH_MAX = math.rad(-62), math.rad(48)
local PROBE = 0.35
local BASE_FOV = 70
local DEATH_HOLD = 1.2 -- the camera stays with the sand before the ghost view takes over
local DROP_HOLD = 0.55 -- lets the lobby's last blast play out

local pivot, headHeight = Vector3.zero, 1.9
local distance = 7
local fov = Kit.Spring(BASE_FOV, 1.6, 1)
local punchPitch, punchRoll, punchBack = Kit.Spring(0, 4.2, 0.55), Kit.Spring(0, 3.6, 0.5), Kit.Spring(0, 3.8, 0.7)
local trauma, clock = 0, 0
local queued, queuedAt = nil, 0
local blendFrom, blendClock, blendTime = nil, 0, 1
local aside = 0 -- how far over the shoulder it stands
local shelter, settling = nil, false -- the cupboard the camera is looking out of, and whether it is still turning round
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include

function Camera:Init(services)
	S = services
end

function Camera:SetMode(mode: string)
	queued = nil
	local previous = self.Mode
	if mode == previous then
		return
	end
	self.Mode = mode
	local camera = workspace.CurrentCamera
	if mode == "Ghost" and previous == "Follow" and camera then
		blendFrom, blendClock, blendTime = camera.CFrame, 0, 1.1
	else
		blendFrom = nil
	end
	if mode == "Follow" then
		self:Snap()
	end
	self.ModeChanged:Fire(mode, previous)
end

function Camera:_queue(mode: string, delay: number)
	if self.Mode ~= mode then
		queued, queuedAt = mode, os.clock() + delay
	end
end

-- Puts the follow camera straight behind the body, with no glide from wherever it was.
function Camera:Snap()
	S.Input:TakeDrag()
	pivot = S.Character.Position
	self.Yaw, self.Pitch = S.Character.Yaw, -0.12
	headHeight, distance, aside = 1.9, 7, 1.75
	fov.Value, fov.Target, fov.Velocity = BASE_FOV, BASE_FOV, 0
end

function Camera:Shake(amount: number)
	trauma = math.clamp(trauma + amount, 0, 1)
end

-- A short physical reaction to the player's own gesture.
function Camera:Punch(action: string)
	local scale = math.clamp(tonumber(S.State.Settings.cameraShake) or 1, 0, 1)
	if action == "Strike" then
		punchPitch:Kick(-0.55 * scale)
		punchRoll:Kick(0.5 * scale)
		punchBack:Kick(-9 * scale)
	elseif action == "Throw" then
		punchPitch:Kick(0.4 * scale)
		punchRoll:Kick(-0.25 * scale)
	elseif action == "Clap" then
		punchBack:Kick(7 * scale)
	end
end

function Camera:_choose()
	local me, round = S.State.Me, S.State.Round
	if me.state == "Tutorial" then
		self:SetMode("Follow")
		return
	elseif round.phase == "Replay" or round.phase == "Results" then
		return -- the Replay controller owns the view until everybody is back in the lobby
	end
	if me.state == "Alive" then
		if self.Mode == "Lobby" and round.phase == "Drop" then
			self:_queue("Follow", DROP_HOLD)
		else
			self:SetMode("Follow")
		end
	elseif me.state == "Ghost" then
		if self.Mode == "Follow" then
			self:_queue("Ghost", DEATH_HOLD)
		else
			self:SetMode("Ghost")
		end
	else
		self:SetMode("Lobby")
	end
end

function Camera:Start()
	S.State.MeChanged:Connect(function()
		self:_choose()
	end)
	S.State.RoundChanged:Connect(function(round, previous)
		if round.phase ~= previous then
			self:_choose()
		end
	end)
	S.Character.Spawned:Connect(function()
		self.Hidden = 0 -- a new body starts visible
		if self.Mode == "Follow" then
			self:Snap()
		end
	end)
end

local function sweep(from: Vector3, displacement: Vector3): (Vector3, boolean)
	local folder = S.World.Folder
	local length = displacement.Magnitude
	if not folder or length < 0.01 then
		return from + displacement, false
	end
	rayParams.FilterDescendantsInstances = { folder }
	local hit = workspace:Spherecast(from, PROBE, displacement, rayParams)
	-- A sphere that starts inside a wall reports nothing, so a thin ray backs it up.
	local thin = workspace:Raycast(from, displacement + displacement.Unit * PROBE, rayParams)
	local free = length
	if hit then
		free = math.min(free, hit.Distance)
	end
	if thin then
		free = math.min(free, math.max(thin.Distance - PROBE, 0))
	end
	return from + displacement.Unit * free, free < length - 0.01
end

function Camera:_aim(frame: CFrame)
	local origin = S.Character.Position + UP * 1.5 -- where the server lets go of the bottle
	local look = frame.LookVector
	local start = frame.Position + look * distance
	local folder = S.World.Folder
	local target = start + look * 60
	local hit
	if folder then
		rayParams.FilterDescendantsInstances = { folder }
		hit = workspace:Raycast(start, look * 60, rayParams)
	end
	if hit then
		target = hit.Position
	end
	self.Target = target
	local launch = Aim.Launch(origin, target, Config.Bottle.Speed, Config.Bottle.Gravity)
	-- The server applies gravity before each 20 Hz step, which costs half a step of lift.
	launch = (launch * Config.Bottle.Speed + UP * (Config.Bottle.Gravity / 40)).Unit
	if hit and launch.Y < 0.55 then
		self.Aim = Aim.Compensate(launch, Config.Bottle.Lift)
	else
		self.Aim = look -- out of reach: throw where you look and let it drop
	end
end

function Camera:_follow(dt: number): CFrame
	local character, input = S.Character, S.Input
	local look = input:TakeLook(dt)
	self.Yaw = Motion.Wrap(self.Yaw - look.X)
	self.Pitch = math.clamp(self.Pitch - look.Y, PITCH_MIN, PITCH_MAX)

	-- In a cupboard you see with your own eyes, and the first thing you do is turn round to face the way out.
	local inside = S.House and S.House.Inside
	if inside ~= shelter then
		shelter, settling = inside, inside ~= nil
	end
	if settling then
		if math.abs(look.X) > 0.01 or character.Stance ~= Config.Stance.Still then
			settling = character.Stance ~= Config.Stance.Still
		else
			self.Yaw = Motion.Turn(self.Yaw, inside.yaw, 5 * dt)
			self.Pitch += (0.04 - self.Pitch) * Motion.Blend(5, dt)
			settling = math.abs(Motion.Wrap(self.Yaw - inside.yaw)) > 0.03
		end
	end

	local crouched = input.WantCrouch and character.Active
	local sprinting = character.Stance == Config.Stance.Sprint
	local goal = character.Position
	if (goal - pivot).Magnitude > 12 then
		pivot = goal -- teleported
	end
	local flat, rise = Motion.Blend(26, dt), Motion.Blend(11, dt)
	pivot = Vector3.new(pivot.X + (goal.X - pivot.X) * flat, pivot.Y + (goal.Y - pivot.Y) * rise, pivot.Z + (goal.Z - pivot.Z) * flat)
	-- With something bent over you, you look up at it.
	local cowed = S.Listener ~= nil and S.Listener.Looming == true and character.Active
	headHeight += ((if not character.Active then 2.6 elseif crouched then 0.5 elseif cowed then 1.2 else 1.9) - headHeight) * Motion.Blend(if cowed then 3 else 9, dt)
	fov.Target = BASE_FOV + (if sprinting then 8 elseif crouched then -5 else 0)

	-- During the drop the camera starts face to face with you and swings round behind as the round opens.
	local swing, reach = 0, if crouched then 5.6 elseif sprinting then 8 else 7
	local round = S.State.Round
	if round.phase == "Drop" and S.State.Me.state == "Alive" then
		local left = math.clamp((round.endsAt - S.State.Now()) / Config.Phase.Drop, 0, 1)
		swing = left * left * (3 - 2 * left) * 2.7
		reach += left * 3 -- wide at first, so the turn past your shoulder does not cut through the title
	elseif not character.Active then
		reach = 8.5
	end

	local turn = CFrame.Angles(0, self.Yaw + swing, 0) * CFrame.Angles(self.Pitch, 0, 0)
	local head = pivot + UP * headHeight
	-- In at once when there is a wall, out again gently: walking past door frames must not jog the picture.
	local wide = if inside then 0 elseif character.Active then 1.75 else 0
	local room = (sweep(head, turn.RightVector * wide) - head).Magnitude
	aside = if room < aside then room else aside + (room - aside) * Motion.Blend(5, dt)
	local shoulder = head + turn.RightVector * aside
	reach += punchBack:Step(dt)
	if inside then
		reach = 0
	end
	local wanted, blocked = sweep(shoulder, -turn.LookVector * (if inside then 0.02 else math.max(reach, 1)))
	local free = (wanted - shoulder).Magnitude
	if blocked and free < distance then
		distance = free -- pull in at once, or the camera ends up inside the wall
	else
		distance += (free - distance) * Motion.Blend(6, dt)
	end

	-- Breathing: slower and smaller when crouched, so stillness feels like holding your breath.
	local breath = if sprinting or cowed then 0 elseif crouched then 0.35 else 1
	local lift = math.sin(clock * 1.7) * 0.035 * breath
	local frame = turn + shoulder - turn.LookVector * distance + UP * lift
	self:_aim(frame)
	-- Backed against a wall, your own body would fill the screen. It thins out as the wall comes nearer, never all at once.
	self:_hideBody(if inside then 1 else math.clamp((2.9 - distance) / 1.3, 0, 1) * 0.85)
	return frame * CFrame.Angles(math.sin(clock * 1.7 + 0.8) * 0.0016 * breath, 0, 0)
end

function Camera:_hideBody(amount: number)
	local state = math.floor(amount * 10 + 0.5) / 10
	if self.Hidden == state then
		return
	end
	self.Hidden = state
	local rig = S.Character.Rig
	if rig then
		for _, part in rig.Model:GetDescendants() do
			if part:IsA("BasePart") then
				part.LocalTransparencyModifier = state
			end
		end
	end
end

function Camera:Step(dt)
	clock += dt
	trauma = math.max(0, trauma - dt * 1.25)
	if queued and os.clock() >= queuedAt then
		self:SetMode(queued)
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local mode = self.Mode
	if mode == "Off" then
		return
	end
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end
	if mode == "Replay" then
		return
	end

	local frame, view, focus
	if mode == "Follow" then
		frame = self:_follow(dt)
		view = fov:Step(dt)
		focus = pivot
	elseif mode == "Ghost" then
		frame, view, focus = S.Ghost:View(dt)
	else
		frame, view, focus = S.Lobby:View(dt)
	end
	if blendFrom then
		blendClock += dt
		local alpha = math.clamp(blendClock / blendTime, 0, 1)
		alpha = alpha * alpha * (3 - 2 * alpha)
		frame = blendFrom:Lerp(frame, alpha)
		view = BASE_FOV + (view - BASE_FOV) * alpha
		if alpha >= 1 then
			blendFrom = nil
		end
	end

	-- Squared, so small knocks are barely felt and big ones really land.
	local power = trauma * trauma * math.clamp(tonumber(S.State.Settings.cameraShake) or 1, 0, 1)
	local pitch, roll = punchPitch:Step(dt), punchRoll:Step(dt)
	if power > 0.0005 or math.abs(pitch) + math.abs(roll) > 0.0005 then
		local at = clock * 21
		frame *= CFrame.new(math.noise(at, 1.5) * power * 0.7, math.noise(at, 7.5) * power * 0.7, 0)
			* CFrame.Angles(math.noise(at, 13.5) * power * 0.1 + pitch, math.noise(at, 19.5) * power * 0.1, math.noise(at, 25.5) * power * 0.14 + roll)
	end
	camera.CFrame = frame
	camera.FieldOfView = math.clamp(view, 20, 110)
	camera.Focus = CFrame.new(focus)
end

return Camera
