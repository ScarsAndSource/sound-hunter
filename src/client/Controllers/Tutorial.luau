--!nonstrict
--[[
	Thirty seconds in a corridor: walk, stop, throw, leave. The server only knows that you are away; every noise in here
	is made on this client and sent through the same signal as a real one, so the screen reacts as it will in a round.
	Nobody can fail it. Mistakes rewind a few seconds, and each lesson gives up waiting in the end.
]]
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local MapKit = require(Shared.MapKit)
local Net = require(Shared.Net)
local Palette = require(Shared.Palette)
local Signal = require(Shared.Signal)
local Body = script.Parent.Parent.Body
local Bottle = require(Body.Bottle)
local Motion = require(Body.Motion)

local Tutorial = {
	Running = false,
	Current = 0, -- step 1 to 4; `Step` is the per-frame method
	Progress = nil, -- 0 to 1 inside the current step
	StepChanged = Signal.new(), -- (step, text)
	Finished = Signal.new(), -- ()
}

local S
local NOISE, STANCE = Config.Noise, Config.Stance
local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)
local EAST = -math.pi / 2 -- the corridor runs along +X
local HEARS = 24 -- how close the monster must be to notice a step
local TOO_CLOSE = 5
local PATIENCE = 45 -- seconds before a lesson stops insisting

local TEXT = {
	Walk = "Walk. Your feet are the light.",
	Stop = "It heard. Get in the gap.",
	Still = "Now stand still.",
	StillAgain = "It heard that. Stand still.",
	Throw = "Throw it back the way you came.",
	ThrowAgain = "Too short. Throw it further back.",
	Close = "Too close. Throw from the gap.",
	Leave = "Crouch. Out through the gate.",
	Quieter = "Quieter. Crouch.",
	Done = "Good. The others are worse.",
}

local data, holder, folder, marks
local stage = ""
local stageClock, clock = 0, 0
local lastPosition, stride = nil, 0
local monster -- { at, goal, speed, stride, yaw }
local flights = {} -- bottles on their way: { at, time }
local mistakes, throws = 0, 0
local hintClock = 0
local done, leaving, leaveClock = false, false, 0
local offered = false
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include

function Tutorial:Init(services)
	S = services
end

local function floorOf(position: Vector3): Vector3
	return Vector3.new(position.X, data.bounds.min.Y, position.Z)
end

local function noise(event)
	event.t = S.State.Now()
	S.State.NoiseHeard:Fire(event)
end

local function say(number: number, newStage: string, text: string)
	stage, stageClock = newStage, 0
	Tutorial.Current = number
	Tutorial.Progress = 0
	Tutorial.StepChanged:Fire(number, text)
end

---------------------------------------------------------------- the monster

local function summon(x: number, z: number)
	monster = { at = Vector3.new(x, data.bounds.min.Y, z), goal = nil, speed = Config.Listener.Prowl, stride = 0, yaw = EAST, idle = 0 }
end

local function monsterStep(stance: number)
	noise({ k = NOISE.ListenerStep, p = monster.at, r = Config.Listener.StepRadius, c = Palette.ListenerIndex, y = monster.yaw, s = stance })
end

local function monsterClick()
	noise({ k = NOISE.ListenerStep, p = monster.at, r = Config.Listener.ClickRadius, c = Palette.ListenerIndex, y = monster.yaw, s = STANCE.Still, f = "Click" })
end

local function scream()
	noise({ k = NOISE.Scream, p = monster.at, r = Config.Listener.ScreamRadius, c = Palette.ListenerIndex, y = monster.yaw, s = STANCE.Still })
end

local function send(goal: Vector3, speed: number)
	monster.goal, monster.speed = goal, speed
end

local function moveMonster(dt: number)
	if not monster then
		return
	end
	if monster.goal then
		local offset = monster.goal - monster.at
		local flat = Vector3.new(offset.X, 0, offset.Z)
		local length = monster.speed * dt
		if flat.Magnitude <= length then
			monster.at = monster.goal
			monster.goal = nil
			monster.idle = 0
			monsterStep(STANCE.Still)
		else
			monster.yaw = Motion.YawOf(flat)
			monster.at += flat.Unit * length
			monster.stride += length
			if monster.stride >= Config.Listener.Stride then
				monster.stride = 0
				monsterStep(if monster.speed > Config.Listener.Hunt then STANCE.Sprint else STANCE.Walk)
			end
		end
		return
	end
	-- Standing, it turns and clicks, as it will in a round, so you always know roughly where it is.
	monster.idle += dt
	if monster.idle > 1.4 then
		monster.idle = 0
		monster.yaw = Motion.Wrap(monster.yaw + (if math.sin(clock * 3) > 0 then 0.7 else -0.7))
		monsterClick()
	end
end

---------------------------------------------------------------- the player's own noises

local function footsteps()
	local position = S.Character.Position
	if not lastPosition then
		lastPosition = position
		return
	end
	local moved = position - lastPosition
	lastPosition = position
	local distance = Vector3.new(moved.X, 0, moved.Z).Magnitude
	if distance > 6 then
		return -- put back, not walked
	end
	stride += distance
	local stance = S.Character.Stance
	local length = Config.Move.Stride[stance]
	if length and stride >= length then
		stride = 0
		local surface = MapKit.SurfaceAt(data, position - ROOT)
		noise({
			k = NOISE.Step,
			p = floorOf(position),
			r = Config.Move.StepRadius[stance] * (Config.Surface[surface] or 1),
			c = S.State.Me.colour,
			y = S.Character.Yaw,
			s = stance,
			w = true,
			f = surface,
		})
	end
end

local function ownNoise(kind: number, radius: number)
	noise({ k = kind, p = floorOf(S.Character.Position), r = radius, c = S.State.Me.colour, y = S.Character.Yaw, s = S.Character.Stance, w = true })
end

local function throw()
	rayParams.FilterDescendantsInstances = { folder }
	local at, time = Bottle.Fly(S.Character.Position + Vector3.new(0, 1.5, 0), S.Camera.Aim, function(from, displacement)
		return workspace:Raycast(from, displacement, rayParams)
	end)
	table.insert(flights, { at = at, left = time })
end

-- Input sends every press here while the tutorial runs. Returns whether anything happened.
function Tutorial:Act(action: string): boolean
	if not self.Running or not S.Character.Active then
		return false
	end
	local me, now = S.State.Self, S.State.Now()
	if action == "Strike" then
		if now < (me.strikeReadyAt or 0) then
			return false
		end
		S.State.MergeSelf({ strikeReadyAt = now + Config.Strike.Cooldown })
		ownNoise(NOISE.Strike, Config.Strike.Radius)
	elseif action == "Clap" then
		if now < (me.clapReadyAt or 0) then
			return false
		end
		S.State.MergeSelf({ clapReadyAt = now + 3 })
		ownNoise(NOISE.Clap, Config.Clap.Radius)
	elseif action == "Throw" then
		if (me.bottles or 0) <= 0 then
			return false
		end
		S.State.MergeSelf({ bottles = me.bottles - 1 })
		throw()
	else
		return false
	end
	S.Character:Act(action)
	return true
end

---------------------------------------------------------------- the lessons

local function rewind(number: number, newStage: string, text: string, position: Vector3?)
	mistakes += 1
	scream()
	if position then
		S.Character:Teleport(position + ROOT, EAST)
		lastPosition = nil
	end
	say(number, newStage, text)
end

local function beginThrow(text: string)
	S.State.MergeSelf({ bottles = math.max(S.State.Self.bottles or 0, 2) })
	hintClock = 0
	say(3, "Throw", text)
end

local function finish()
	if done then
		return
	end
	done = true
	say(4, "Done", TEXT.Done)
	Tutorial.Progress = 1
	S.Echo:RevealAll(1.6, S.State.Me.colour)
	Net.Fire("Act", "TutorialDone")
	Tutorial.Finished:Fire()
end

local LESSONS = {}

function LESSONS.Walk(position)
	local span = marks.stop.X - 9 - marks.start.X
	Tutorial.Progress = math.clamp((position.X - marks.start.X) / span, 0, 1)
	if Tutorial.Progress >= 1 then
		summon(marks.start.X, marks.start.Z)
		scream()
		say(2, "Stop", TEXT.Stop)
	end
end

function LESSONS.Stop(position)
	local away = Vector3.new(position.X - marks.stop.X, 0, position.Z - marks.stop.Z).Magnitude
	Tutorial.Progress = math.clamp(0.4 - away / 60, 0, 0.4)
	-- After a mistake, leave time to read why.
	if (away < 3.6 and (mistakes == 0 or stageClock > 1.8)) or stageClock > 14 then
		-- It keeps to the far side of the corridor, so a slow learner in the middle is brushed past, not walked through.
		local side = if position.Z > marks.start.Z then -3.5 else 3.5
		send(Vector3.new(marks.throw.X, marks.start.Y, marks.start.Z + side), Config.Listener.Hunt)
		say(2, "Still", TEXT.Still)
	end
end

function LESSONS.Still(position)
	local span = marks.throw.X - marks.start.X
	Tutorial.Progress = 0.4 + 0.6 * math.clamp((monster.at.X - marks.start.X) / span, 0, 1)
	local distance = (monster.at - floorOf(position)).Magnitude
	local lenient = mistakes >= 3 or stageClock > PATIENCE
	if not lenient and stageClock > 0.8 and distance < HEARS and S.Character.Stance ~= STANCE.Still then
		monster.at = marks.start
		send(monster.at, Config.Listener.Prowl)
		rewind(2, "Stop", TEXT.StillAgain, marks.stop)
		return
	end
	if not monster.goal then
		beginThrow(TEXT.Throw)
	end
end

function LESSONS.Throw(position, dt)
	-- The glass at the first door drips light, so there is something to aim at.
	hintClock -= dt
	local glass = Vector3.new(marks.start.X + 28, marks.start.Y, marks.start.Z)
	if hintClock <= 0 then
		hintClock = 1.8
		noise({ k = NOISE.Hazard, p = glass, r = 12, c = Palette.HazardIndex, f = "Drip" })
	end
	if (monster.at - floorOf(position)).Magnitude < TOO_CLOSE then
		rewind(3, "Throw", TEXT.Close, marks.stop)
		return
	end
	if stageClock > PATIENCE and #flights == 0 then
		throws = 3
		table.insert(flights, { at = glass, left = 0 }) -- an old pane gives way by itself
	end
end

local function landed(at: Vector3)
	local spot = floorOf(at)
	noise({ k = NOISE.Bottle, p = spot, r = Config.Bottle.Radius, c = 0 })
	if stage ~= "Throw" then
		return
	end
	throws += 1
	local glassSide = spot.X < monster.at.X - 16
	if not glassSide and throws < 3 then
		beginThrow(TEXT.ThrowAgain)
		return
	end
	scream()
	local goalX = math.clamp(if glassSide then spot.X else marks.start.X + 28, marks.start.X + 2, marks.start.X + 32)
	send(Vector3.new(goalX, marks.start.Y, marks.start.Z + (if S.Character.Position.Z > marks.start.Z then -3.5 else 3.5)), Config.Listener.Rage)
	say(4, "Leave", TEXT.Leave)
end

function LESSONS.Leave(position)
	local from, to = marks.stop.X, marks.exit.X - 6
	Tutorial.Progress = math.clamp((position.X - from) / (to - from), 0, 1)
	if Tutorial.Progress >= 1 then
		finish()
		return
	end
	local stance = S.Character.Stance
	-- Noise turns its head and brings it a few steps back, but it never catches anybody in here.
	if not monster.goal and (stance == STANCE.Walk or stance == STANCE.Sprint) and stageClock > 3 then
		send(Vector3.new(math.min(monster.at.X + 7, marks.start.X + 44), monster.at.Y, monster.at.Z), Config.Listener.Prowl)
		say(4, "Leave", TEXT.Quieter)
	end
end

function LESSONS.Done()
	if stageClock > 2 then
		Tutorial:_leave()
	end
end

---------------------------------------------------------------- coming and going

function Tutorial:Begin()
	if self.Running or S.State.Me.state == "Tutorial" then
		return
	end
	Net.Fire("Act", "EnterTutorial")
end

-- Asks to go back. Repeats until the server has answered, because the request is rate limited.
function Tutorial:_leave()
	if not leaving then
		leaving, leaveClock = true, 0
	end
end

function Tutorial:Skip()
	if self.Running then
		self:_leave()
	end
end

function Tutorial:_enter()
	if self.Running then
		return
	end
	self.Running = true
	data = MapKit.Get("Corridor")
	marks = data.marks
	holder = Instance.new("Folder")
	holder.Name = "TutorialMap" -- keeps the corridor's own "Map" folder apart from the arena's
	holder.Parent = workspace
	folder = MapKit.Build(data, holder)
	S.Echo:Clear()
	S.World:Load(data, folder)
	monster, lastPosition, stride = nil, nil, 0
	mistakes, throws, done, leaving = 0, 0, false, false
	table.clear(flights)
	S.State.MergeSelf({ bottles = 0, item = false, itemUntil = 0, clapReadyAt = 0, strikeReadyAt = 0, outside = 0 })
	S.Character:Spawn(marks.start + ROOT, EAST, S.State.Me.colour)
	say(1, "Walk", TEXT.Walk)
end

function Tutorial:_exit()
	if not self.Running then
		return
	end
	self.Running = false
	self.Progress = nil
	stage, monster = "", nil
	self.Current = 0
	table.clear(flights)
	local back = S.State.Me.state == "Alive" -- a round has already claimed the body
	if not back then
		S.Character:Despawn()
	end
	S.Echo:Clear()
	local main = S.World.Main
	if main then
		S.World:Load(main.data, main.folder)
	end
	holder:Destroy()
	holder, folder = nil, nil
	if not back then
		S.State.MergeSelf({ bottles = 0, clapReadyAt = 0, strikeReadyAt = 0 })
	end
end

function Tutorial:Start()
	S.State.MeChanged:Connect(function(me)
		if me.state == "Tutorial" then
			self:_enter()
		else
			self:_exit()
		end
	end)
	S.State.ProfileChanged:Connect(function(profile)
		-- An offer, not a trapdoor: the menu marks the word TUTORIAL for as long as it has not been done.
		if not offered and profile.tutorialDone == false and S.State.Me.state ~= "Tutorial" then
			offered = true
			S.State.Toast:Fire({ kind = "Info", title = "First night here?", body = "Thirty seconds in a corridor. Pick TUTORIAL." })
		end
	end)
end

function Tutorial:Step(dt)
	if not self.Running then
		return
	end
	clock += dt
	stageClock += dt
	if leaving then
		if leaveClock <= 0 then
			leaveClock = 2.5
			Net.Fire("Act", "LeaveTutorial")
		end
		leaveClock -= dt
	end
	if not S.Character.Active then
		S.Character:Spawn(marks.start + ROOT, EAST, S.State.Me.colour)
		lastPosition = nil
	end
	footsteps()
	moveMonster(dt)
	for index = #flights, 1, -1 do
		local flight = flights[index]
		flight.left -= dt
		if flight.left <= 0 then
			table.remove(flights, index)
			landed(flight.at)
		end
	end
	local lesson = LESSONS[stage]
	if lesson then
		lesson(S.Character.Position, dt)
	end
end

return Tutorial
