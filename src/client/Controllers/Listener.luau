--!nonstrict
-- The Listener as a client knows it: a run of footfalls. It is drawn between the last two and not a stud further, and
-- hardly ever all of it: each sound lights the part that made it. You get the whole thing when it is on top of you.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)

local Listener = {
	Proximity = 0, -- 0 to 1: how close it last sounded. Drives the HUD, the drone and the heartbeat
	Position = nil, -- where it was last drawn, floor level, or nil while it is silent
	Visible = false,
	Silence = 0, -- 1 while it was near and making noise a moment ago, and now is not
	Whole = false, -- the last sound showed all of it
	Looming = false, -- it is standing over you
	Taken = 0, -- how many it has had this round. The horn is larger each time
	LastHeard = nil, -- where the last sound of it came from, and how long ago
	Quiet = math.huge,
}

local S
local KIND = Config.Noise
local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)
local FLAT = Vector3.new(1, 0, 1)
local LINGER = 1.8 -- seconds the figure burns on after its last sound
local REACH = Config.Listener.StepRadius * 1.15
local TAU = 2 * math.pi
local WHOLE_NEAR, WHOLE_RUNNING = 15, 24 -- studs within which nothing is held back
local ARM = 3.7 -- it leans over you from here. Any nearer and it would be drawn inside you
local PACE = { [Config.Stance.Crouch] = 4, [Config.Stance.Walk] = 10, [Config.Stance.Sprint] = 17 } -- how long a stride looks
-- Seconds of quiet, after each kind of sound, before the quiet means something.
local PATIENCE = { step = 1, tell = 1.75, Breath = 5, Above = 5 }
local STRUCK = 0.75 -- seconds lightning shows it for. Then it is simply dark
local GROWS, LARGEST = 0.13, 1.55
local PEERS = { Drag = true, Breath = true, Click = true } -- at a cupboard with you in it, all of these are it bending down to look
local HOLD = 5 -- the hush lets go again after this long
local RHYTHM = 0.25 -- how near it has to have been
-- Joints of the rig: 1 pelvis and coat tails, 2 chest, 3 neck, 4 horn, 5 6 left arm, 7 8 right arm, 9 10 left leg, 11 12 right leg.
local function joints(...)
	local set = {}
	for _, index in { ... } do
		set[index] = true
	end
	return set
end
local ENTIRE = { Loom = true, Stand = true, Above = true }
local FAR = 34 -- studs beyond which a step is only shins. Closer, the horn comes with it: you should know what that is
local SHINS = joints(10, 12)
local STEPS = { joints(4, 9, 10), joints(4, 10, 12), joints(4, 11, 12), joints(3, 4, 12) }
local GLIMPSES = {
	Click = joints(3, 4),
	Turn = joints(3, 4),
	Loom = joints(4), -- never used: it always shows all of itself then
	Drag = joints(7, 8),
	Breath = joints(4, 8),
	Scream = joints(2, 3, 4, 5, 7),
	Tune = joints(3, 4),
	Answer = joints(2, 3, 4, 5, 6, 7, 8),
	Stand = joints(4), -- these two, like Loom, are always all of it
	Above = joints(4),
}

local rig, highlight
local clock = 0
local from, to = nil, nil
local fromYaw, toYaw = 0, 0
local movedAt, moveTime = 0, 0.5
local heardAt = -100
local screamAt = -100
local stance = 0
local dread, dreadAt = 0, -100
local lastTell -- `f` of the last sound if it was a tell
local footfalls = 0
local shows = LINGER -- how long this picture of it lasts
local hang -- the height of the ceiling it is hanging from, or nil
local peering = false
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include
local stepped = 0 -- which foot comes down next

function Listener:Init(services)
	S = services
end

local function turn(a: number, b: number, t: number): number
	return a + ((b - a + math.pi) % TAU - math.pi) * t
end

local function hide()
	if Listener.Visible then
		Listener.Visible = false
		highlight.Enabled = false
		rig:Park()
	end
	from, to = nil, nil
	Listener.Position = nil
end

function Listener:Clear()
	hide()
	self.Proximity, self.Silence, dread = 0, 0, 0
	lastTell = nil
	self.Looming, self.LastHeard, self.Quiet = false, nil, math.huge
	heardAt, screamAt, dreadAt = -100, -100, -100
end

local function ear(): Vector3
	local character = S.Character
	if character and character.Active then
		return character.Position
	end
	return workspace.CurrentCamera.CFrame.Position
end

-- Which part of it a sound lights up. nil: all of it.
function Listener:Glimpse(event)
	local distance = (event.p - ear()).Magnitude
	if S.State.Round.phase == "Overtime" or distance < WHOLE_NEAR or ENTIRE[event.f or ""] or S.State.Settings.gentle then
		return nil
	elseif event.s == Config.Stance.Sprint and distance < WHOLE_RUNNING then
		return nil
	elseif event.k == KIND.Scream then
		return GLIMPSES.Scream
	end
	local part = GLIMPSES[event.f or ""]
	if part then
		return part
	end
	if distance > FAR then
		return SHINS
	end
	footfalls += 1
	return STEPS[footfalls % #STEPS + 1]
end

local function ceilingOver(position: Vector3): number?
	local folder = S.World.Folder
	if not folder then
		return nil
	end
	rayParams.FilterDescendantsInstances = { folder }
	local hit = workspace:Raycast(position + ROOT, Vector3.new(0, 20, 0), rayParams)
	return if hit then hit.Position.Y else nil
end

function Listener:Heard(event)
	local position = event.p
	if self.Visible and GLIMPSES[event.f or ""] and event.s ~= Config.Stance.Still and clock - heardAt < 1.2 then
		rig:Express(event.f) -- humming, or a hand along the wall, in the middle of a stride: the picture of the stride stays
		return
	end
	hang = if event.f == "Above" then ceilingOver(position) else nil
	rig.Hanging = hang ~= nil
	shows = if event.f == "Stand" then STRUCK else LINGER
	peering = PEERS[event.f or ""] == true and S.House ~= nil and S.House.Inside ~= nil and (position - ear()).Magnitude < 8
	local part = self:Glimpse(event)
	self.Whole = part == nil
	rig:Only(part)
	local gap = clock - heardAt
	local at = self.Position or to
	if to and gap < 1.7 and (position - to).Magnitude < 14 then
		from, fromYaw = at, turn(fromYaw, toYaw, math.clamp((clock - movedAt) / moveTime, 0, 1))
		-- One stride behind, so it glides instead of jumping: it takes as long as the stride before it did.
		moveTime = math.clamp(gap, 0.18, 0.75)
	else
		from, fromYaw = position, event.y or toYaw
		moveTime = 0.01
	end
	to, toYaw = position, event.y or toYaw
	movedAt, heardAt = clock, clock
	stance = event.s or Config.Stance.Walk
	local doing = if event.k == KIND.Scream then "Scream" elseif GLIMPSES[event.f or ""] then event.f else nil
	if doing == "Scream" then
		screamAt = clock
	end
	self:Strike(doing)
end

-- Every sound is one picture of it. A step catches it as the foot comes down, left and right in turn, and holds it there;
-- anything it does standing still, you see it do.
function Listener:Strike(doing: string?)
	rig:Express(if peering then "Peer" else doing)
	local pace = PACE[stance]
	rig.Held = pace ~= nil
	if pace and doing == nil then
		stepped = 1 - stepped
		rig:SetPhase(0.06 + stepped * 0.5)
		rig:Pose(CFrame.new(to + ROOT) * CFrame.Angles(0, toYaw, 0), stance, pace, 0)
	end
end

-- A clap came back from it. You asked to see everything.
function Listener:Caught(echo)
	if S.State.Me.state == "Ghost" or S.World.LightsOn then
		return
	end
	self.Whole = true
	hang, rig.Hanging, peering, shows = nil, false, false, LINGER
	rig:Only(nil)
	to, toYaw = echo.p - ROOT, echo.y or toYaw
	from, fromYaw = to, toYaw
	movedAt, heardAt, moveTime = clock, clock, 0.01
	stance = echo.s or Config.Stance.Walk
	self:Strike(nil)
end

function Listener:Start()
	rig = S.Phantoms.NewListenerRig({ motors = false, parent = S.Phantoms.Folder })
	highlight = S.Phantoms.Outline(rig)
	highlight.FillColor = Color3.new()
	highlight.Enabled = false
	rig:Park()
	self.Rig = rig

	S.State.NoiseHeard:Connect(function(event)
		local kind = event.k
		if kind ~= KIND.ListenerStep and kind ~= KIND.Scream and kind ~= KIND.Snore then
			return
		end
		local distance = (event.p - ear()).Magnitude
		local near = math.clamp(1 - distance / REACH, 0, 1)
		if kind == KIND.Scream then
			near = math.max(near, math.clamp(1 - distance / Config.Listener.ScreamRadius, 0.25, 1))
			if S.Camera then
				S.Camera:Shake(0.25 + 0.6 * near)
			end
		elseif kind == KIND.Snore then
			near *= 0.35
		end
		if S.State.Me.state ~= "Ghost" then
			dread = math.max(near, dread * math.exp(-(clock - dreadAt) * 0.45))
			dreadAt = clock
			self.LastHeard = event.p
			if event.f == "Loom" and distance < 9 then
				self.Looming = true
			elseif kind == KIND.ListenerStep and not GLIMPSES[event.f or ""] then
				self.Looming = false -- it has taken a step: it is over, one way or the other
			end
			lastTell = if kind == KIND.Snore then "Snore" elseif GLIMPSES[event.f or ""] then event.f else nil
			-- Asleep it is only a ring on the floor. You find out what it looks like when it gets up.
			-- Standing there in the lightning is the one thing gentle mode spares you.
			if kind ~= KIND.Snore and not S.World.LightsOn and not (event.f == "Stand" and S.State.Settings.gentle) then
				self:Heard(event)
			end
			if kind == KIND.ListenerStep and not lastTell and distance < 16 and S.Camera then
				S.Camera:Shake(0.16 * (1 - distance / 16))
			end
		end
	end)
	S.State.Eliminated:Connect(function(elim)
		if elim.cause == "Listener" then
			self.Taken += 1
			rig:Grow(math.min(LARGEST, 1 + GROWS * self.Taken))
		end
	end)
	S.State.RoundChanged:Connect(function(round, previous)
		if round.phase ~= previous and (round.phase == "Drop" or round.phase == "Lobby") then
			self.Taken = 0
			rig:Grow(1)
		end
		if round.phase ~= previous and round.phase ~= "Silence" and round.phase ~= "Overtime" then
			self:Clear()
		end
	end)
	S.State.MeChanged:Connect(function(me)
		if me.state == "Ghost" or me.state == "Lobby" then
			self:Clear()
		end
	end)
end

function Listener:Step(dt)
	clock += dt
	-- Dread fades slower than the thing itself. That is the point of it.
	local goal = dread * math.exp(-math.max(0, clock - dreadAt - 0.6) * 0.45)
	self.Proximity += (goal - self.Proximity) * (1 - math.exp(-dt * (if goal > self.Proximity then 9 else 2)))
	if self.Proximity < 0.002 then
		self.Proximity = 0
	end
	local since = clock - dreadAt
	self.Quiet = since
	if self.Looming and since > 3 then
		self.Looming = false
	end
	local patience = if lastTell then PATIENCE[lastTell] or PATIENCE.tell else PATIENCE.step
	self.Silence = if dread > RHYTHM and lastTell ~= "Snore" and since > patience and since < patience + HOLD then 1 else 0
	if not to then
		return
	end
	local quiet = clock - heardAt
	if quiet > shows then
		hide()
		return
	end
	local t = math.clamp((clock - movedAt) / moveTime, 0, 1)
	local position = from:Lerp(to, t)
	self.Position = position
	if not self.Visible then
		self.Visible = true
		highlight.Enabled = true
	end
	local screaming = math.max(0, 1 - (clock - screamAt) / 0.9)
	local shudder = if screaming > 0 then Vector3.new(math.sin(clock * 91), 0, math.cos(clock * 83)) * 0.12 * screaming else Vector3.zero
	-- You never see it move. Each step shows it for an instant, standing where the foot came down, and the next one shows it
	-- nearer. `Position` still glides underneath, because the camera and the dread want to know where it really is.
	local feet = to
	if self.Looming or peering then
		local gap = (to - ear()) * FLAT
		if gap.Magnitude > 0.3 and gap.Magnitude < ARM then
			feet += gap.Unit * (ARM - gap.Magnitude)
		end
	end
	local frame = CFrame.new(feet + ROOT + shudder) * CFrame.Angles(0, toYaw, 0)
	if hang then
		frame = CFrame.new(feet.X, hang - ROOT.Y, feet.Z) * CFrame.Angles(0, toYaw, 0) * CFrame.Angles(0, 0, math.pi)
	end
	rig:Pose(frame, stance, 0, dt)
	local fade = if shows == STRUCK then 1 else math.clamp(1 - (quiet - 0.1) / (LINGER - 0.1), 0, 1)
	local seen = math.max(fade ^ 1.8, screaming * (0.55 + 0.45 * math.abs(math.sin(clock * 47))))
	rig:SetGlow(seen)
	highlight.OutlineTransparency = 1 - seen
	-- Nearly black: a hole in whatever the wave lights up behind it, with what it is made of just showing.
	highlight.FillTransparency = 0.5 + 0.5 * (1 - fade) ^ 2
	highlight.OutlineColor = Palette.Listener
end

return Listener
