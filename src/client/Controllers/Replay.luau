--!nonstrict
-- The lights come on. Plays the final kill, then the near miss nobody noticed, in daylight and slow motion.
-- Framing keeps both people inside the middle third of the screen, so a vertical crop of a recording still works.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Codec = require(Shared.Codec)
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)
local Signal = require(Shared.Signal)
local Kit = script.Parent.Parent.World
local Marks = require(Kit.Marks)
local Blueprint = require(script.Parent.Parent.Body.Blueprint)

local Replay = {
	Playing = false, -- true while a clip is running
	Active = false, -- true from the lights coming on until the next lobby
	Clip = nil,
	Time = 0, -- seconds into the current clip
	Shot = nil, -- { azimuth, elevation }
	ClipStarted = Signal.new(), -- (clip)
	Focus = Signal.new(), -- (clip), at the slow-motion moment
	ClipEnded = Signal.new(), -- (clip)
}

local S
local KIND = Config.Noise
local SLOW = Config.Replay.SlowMotion
local SLOW_BEFORE, SLOW_AFTER, EASE = 0.45, 0.4, 0.35 -- clip seconds around the focus
local INTRO, GAP = 1.25, 0.15 -- real seconds: the crane down while the tubes catch, and the breath between clips
local LONGEST = 7
local CATCH = 0.12 -- gestures start this early, so the blow lands when the sound does
local FOV = 42
local HALF = math.tan(math.rad(FOV / 2))
local THIRD = HALF * 9 / 16 -- half the width of a 9:16 crop, per stud of distance
local TAU = 2 * math.pi
local TICKS = 16
local ACTS = { [KIND.Strike] = "Strike", [KIND.Clap] = "Clap" }

local message
local clips, clipIndex = {}, 0
local budget = 6
local rigs, tracks = {}, {}
local gone, speeds, lastSeen = {}, {}, {}
local stage = "Off" -- Off, Intro, Clip, Gap, After
local stageTime, clock = 0, 0
local cursor, noiseCursor, actCursor = 1, 1, 1
local from, to = 0, 0
local focused = false
local target, distance = Vector3.zero, 20
local lift = 0 -- 0 is the chosen angle, 1 is nearly overhead
local afterFrom -- where the last clip left the camera
local folder, line
local ticks, tickFrames = {}, {}
local PARK = CFrame.new(0, 6000, 0)
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include

function Replay:Init(services)
	S = services
end

---------------------------------------------------------------- time

-- Playback speed at a moment of the clip: full, easing into slow motion around the focus.
function Replay.SpeedAt(clip, at: number): number
	local offset = at - clip.focus
	local outside = if offset < 0 then -offset - SLOW_BEFORE else offset - SLOW_AFTER
	local t = math.clamp(outside / EASE, 0, 1)
	return SLOW + (1 - SLOW) * t * t * (3 - 2 * t)
end

-- Which part of the clip fits in `seconds` of real time. The moment itself is never cut; the approach is.
function Replay.Plan(clip, seconds: number): (number, number, number)
	local step = 0.02
	local finish = math.min(clip.duration, clip.focus + SLOW_AFTER + EASE + 0.35)
	local spent, at = 0, finish
	while at > 0 and spent < seconds do
		at -= step
		spent += step / Replay.SpeedAt(clip, at)
	end
	return math.max(at, 0), finish, spent
end

---------------------------------------------------------------- bodies

local function follow(clip)
	table.clear(tracks)
	table.clear(gone)
	table.clear(speeds)
	for index, frame in clip.frames do
		for _, entry in frame.e do
			local track = tracks[entry.id]
			if not track then
				track = {}
				tracks[entry.id] = track
			end
			track[index] = entry
		end
	end
	table.clear(lastSeen)
	for _, rig in rigs do
		rig:Park()
	end
end

local function colourOf(clip, id: number): number
	for _, actor in clip.actors do
		if actor.id == id then
			return actor.colour
		end
	end
	return 0
end

local function cast()
	for _, clip in clips do
		for _, frame in clip.frames do
			for _, entry in frame.e do
				if not rigs[entry.id] then
					local rig
					if entry.id == Codec.ListenerId then
						rig = S.Phantoms.NewListenerRig({ motors = false, parent = folder })
					else
						local lead = entry.id == clip.a or entry.id == clip.b
						rig = S.Phantoms.NewRig(colourOf(clip, entry.id), { motors = false, simple = not lead, parent = folder })
					end
					rig:Park()
					rigs[entry.id] = rig
				end
			end
		end
	end
end

-- Position, yaw and stance of a body between two recorded frames, or nil when it is not in the clip there.
local function sample(clip, id: number, at: number, index: number)
	local track = tracks[id]
	local a = track and track[index]
	if not a then
		return nil
	end
	local b = track[index + 1]
	if not b then
		return a.pos, a.yaw, a.stance, 0
	end
	local first, second = clip.frames[index].t, clip.frames[index + 1].t
	local span = math.max(second - first, 0.001)
	local t = math.clamp((at - first) / span, 0, 1)
	local turn = (b.yaw - a.yaw + math.pi) % TAU - math.pi
	return a.pos:Lerp(b.pos, t), a.yaw + turn * t, b.stance, (b.pos - a.pos).Magnitude / span
end

local function indexAt(clip, at: number): number
	local index = 1
	while clip.frames[index + 1] and clip.frames[index + 1].t <= at do
		index += 1
	end
	return index
end

local function poseAll(clip, at: number, dt: number, real: number)
	while clip.frames[cursor + 1] and clip.frames[cursor + 1].t <= at do
		cursor += 1
	end
	for id in tracks do
		local rig = rigs[id]
		local position, yaw, stance, speed = sample(clip, id, at, cursor)
		if position then
			speeds[id] = (speeds[id] or speed) + (speed - (speeds[id] or speed)) * math.min(1, dt * 10)
			rig:Pose(CFrame.new(position) * CFrame.Angles(0, yaw, 0), stance, speeds[id], dt)
			rig:SetGlow(if id == clip.a or id == clip.b then 1 else 0.55)
			gone[id] = false
			lastSeen[id] = position
		elseif gone[id] ~= nil and rig.Frame then
			-- It was here a frame ago: this is the elimination.
			if gone[id] == false then
				gone[id] = 0
				Marks.Eliminate(nil, rig.Frame.Position - Vector3.new(0, Config.Body.RootHeight, 0), rig.Colour)
			end
			gone[id] += real / 1.1
			if gone[id] >= 1 then
				rig:Park()
			else
				rig:SetGlow(1 - gone[id])
				rig:Dissolve(gone[id])
			end
		end
	end
end

local function nearestRig(clip, noise)
	local best, bestDistance = nil, 5
	for id in tracks do
		if id ~= Codec.ListenerId then
			local position = sample(clip, id, noise.t, cursor)
			local away = position and (position - noise.p - Vector3.new(0, Config.Body.RootHeight, 0)).Magnitude
			if away and away < bestDistance then
				best, bestDistance = rigs[id], away
			end
		end
	end
	return best
end

local function playNoises(clip, at: number)
	while clip.noises[actCursor] and clip.noises[actCursor].t <= at + CATCH do
		local noise = clip.noises[actCursor]
		actCursor += 1
		if ACTS[noise.k] and noise.t >= from then
			local rig = nearestRig(clip, noise)
			if rig then
				rig:Act(ACTS[noise.k])
			end
		end
	end
	while clip.noises[noiseCursor] and clip.noises[noiseCursor].t <= at do
		local noise = clip.noises[noiseCursor]
		noiseCursor += 1
		if noise.t >= from then
			local event = { k = noise.k, p = noise.p, r = math.min(noise.r, 34), c = noise.c, t = 0, soft = true }
			S.Echo:Ping(event)
			S.Audio:Noise(event)
			local monster = noise.k == Config.Noise.Scream and rigs[Codec.ListenerId]
			if monster then
				monster:Express("Scream")
			end
		end
	end
end

---------------------------------------------------------------- the line between them

local function neon(size: Vector3): Part
	local part = Instance.new("Part")
	part.Name = "Measure"
	part.Size = size
	part.Material = Enum.Material.Neon
	part.Color = Palette.Bone
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = PARK
	part.Parent = folder
	return part
end

local function hideLine()
	if line and line.CFrame ~= PARK then
		line.CFrame = PARK
		for index = 1, TICKS do
			tickFrames[index] = PARK
		end
		workspace:BulkMoveTo(ticks, tickFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

-- A measuring line drawn from both chests towards the middle, with a tick for every stud.
local function drawLine(a: Vector3, b: Vector3, grown: number)
	local gap = b - a
	local length = gap.Magnitude
	if length < 0.2 or grown <= 0 then
		hideLine()
		return
	end
	local frame = CFrame.lookAt((a + b) / 2, b, if math.abs(gap.Unit.Y) > 0.95 then Vector3.xAxis else Vector3.yAxis)
	line.Size = Vector3.new(0.05, 0.05, length * grown)
	line.CFrame = frame
	local half = length * grown / 2
	for index = 1, TICKS do
		local along = index - (TICKS + 1) / 2
		tickFrames[index] = if math.abs(along) <= half then frame * CFrame.new(0, 0, along) else PARK
	end
	workspace:BulkMoveTo(ticks, tickFrames, Enum.BulkMoveMode.FireCFrameChanged)
end

---------------------------------------------------------------- cutaway

local cutAbove: number? -- storeys starting at this height or higher are taken away, like a doll's house
local cutApplied: number? = nil
local cutParts = {}

local function chooseCut(y: number)
	cutAbove = nil
	local data = S.World.Data
	if not data or not data.rooms then
		return
	end
	local levels = Blueprint.Levels(data)
	cutAbove = levels[Blueprint.LevelOf(levels, y - Config.Body.RootHeight) + 1]
end

local function isCut(part: BasePart): boolean
	return cutAbove ~= nil and part.Position.Y > cutAbove - 1.2
end

-- Runs from Step, after Ghost has put back whatever storeys it was hiding.
local function applyCut()
	if cutApplied == cutAbove then
		return
	end
	cutApplied = cutAbove
	for _, part in cutParts do
		part.LocalTransparencyModifier = 0
	end
	table.clear(cutParts)
	for _, part in S.World.Parts do
		if isCut(part) then
			part.LocalTransparencyModifier = 1
			table.insert(cutParts, part)
		end
	end
end

---------------------------------------------------------------- camera

local function open(a: Vector3, b: Vector3): boolean
	local map = S.World.Folder
	if not map then
		return true
	end
	rayParams.FilterDescendantsInstances = { map }
	-- Ceilings and cut storeys are hidden but still solid to rays, so look past them.
	for _ = 1, 10 do
		local ray = b - a
		if ray.Magnitude < 0.1 then
			return true
		end
		local hit = workspace:Raycast(a, ray, rayParams)
		if not hit then
			return true
		end
		local index = tonumber(hit.Instance.Name)
		local box = index and S.World.Data and S.World.Data.boxes[index]
		if not box or box.kind ~= "ceiling" and not isCut(hit.Instance) then
			return false
		end
		a = hit.Position + ray.Unit * 0.6
		if (a - b):Dot(ray) >= 0 then
			return true
		end
	end
	return false
end

-- How far back the camera has to be for both bodies to fit in the middle third.
function Replay.Distance(gap: Vector3, azimuth: number, elevation: number, tall: boolean): number
	local side = Vector3.new(-math.sin(azimuth), 0, math.cos(azimuth))
	local back = Vector3.new(math.cos(azimuth) * math.cos(elevation), math.sin(elevation), math.sin(azimuth) * math.cos(elevation))
	local across = math.abs(gap:Dot(side)) / 2 + (if tall then 1.9 else 1.3)
	local up = back:Cross(side)
	local height = math.abs(gap:Dot(up)) / 2 + (if tall then 5.4 else 3.4)
	-- The nearer body is closer to the lens than the middle is, and looks bigger for it.
	return math.max(across / THIRD, height / HALF, 11) + math.abs(gap:Dot(back)) / 2
end

local function offsetOf(azimuth: number, elevation: number): Vector3
	return Vector3.new(math.cos(azimuth) * math.cos(elevation), math.sin(elevation), math.sin(azimuth) * math.cos(elevation))
end

local HEAD = Vector3.new(0, 1.4, 0)

-- Looks along the line between the two, a little to one side, from wherever the walls allow it.
local function chooseShot(clip)
	local index = indexAt(clip, clip.focus)
	local a = sample(clip, clip.a, clip.focus, index)
	-- A victim's last recorded frame may be the one before the focus.
	while not a and index > 1 do
		index -= 1
		a = sample(clip, clip.a, clip.focus, index)
	end
	local b = clip.b and sample(clip, clip.b, clip.focus, index)
	a = a or b or target
	b = b or a
	chooseCut(math.max(a.Y, b.Y))
	local gap = b - a
	local tall = clip.b == Codec.ListenerId
	local middle = (a + b) / 2
	local along = if gap.Magnitude > 0.5 then math.atan2(gap.Z, gap.X) else 0.8
	local best, bestScore
	for _, elevation in { 0.42, 0.7, 1.02, 1.3 } do
		for _, turn in { 0.5, -0.5, 0.25, -0.25, 0.85, -0.85, 1.3, -1.3 } do
			for _, flip in { 0, math.pi } do
				local azimuth = along + flip + turn
				local away = Replay.Distance(gap, azimuth, elevation, tall)
				local eye = middle + offsetOf(azimuth, elevation) * away
				local score = (elevation - 0.42) * 6 + math.abs(math.abs(turn) - 0.5) * 2
				score += (if open(a + HEAD, eye) then 0 else 12) + (if open(b + HEAD, eye) then 0 else 12) + (if open(middle, eye) then 0 else 4)
				if not bestScore or score < bestScore then
					best, bestScore = { azimuth = azimuth, elevation = elevation, tall = tall, middle = middle }, score
				end
			end
		end
	end
	return best
end

local function pairNow(clip): (Vector3, Vector3)
	local a = sample(clip, clip.a, Replay.Time, cursor)
	local b = clip.b and sample(clip, clip.b, Replay.Time, cursor)
	-- Whoever is gone still counts: the camera stays with the place where it happened.
	a = a or lastSeen[clip.a]
	b = b or (clip.b and lastSeen[clip.b])
	a = a or b or target
	return a, b or a
end

local function look(eye: Vector3, at: Vector3)
	local camera = workspace.CurrentCamera
	camera.CFrame = CFrame.lookAt(eye, at)
	camera.FieldOfView = FOV
	camera.Focus = CFrame.new(at)
end

-- The shot for the current moment: a slow orbit that tightens as the moment comes. Returns the eye and its subject.
local function frameShot(clip, dt: number, snap: boolean): (Vector3, Vector3)
	local shot = Replay.Shot
	local a, b = pairNow(clip)
	-- Far apart on the approach, the camera trusts the place where they are going to meet.
	local middle = (a + b) / 2
	if (b - a).Magnitude > 26 then
		middle, a, b = shot.middle, shot.middle, shot.middle
	end
	local drift = (Replay.Time - clip.focus) * 0.055
	local azimuth = shot.azimuth + drift
	local elevation = shot.elevation + (1.32 - shot.elevation) * lift
	local wanted = Replay.Distance(b - a, azimuth, elevation, shot.tall)
	wanted *= 1 + 0.3 * math.clamp((clip.focus - Replay.Time) / 2.5, 0, 1)
	local k = if snap then 1 else 1 - math.exp(-dt * 4.5)
	target = target:Lerp(middle, k)
	distance += (wanted - distance) * k
	-- A wall in the way: climb over it. The ceilings are gone, so looking down is always clear.
	local plain = target + offsetOf(azimuth, shot.elevation) * distance
	local blocked = not open(a + HEAD, plain) or not open(b + HEAD, plain)
	lift += ((if blocked then 1 else 0) - lift) * (if snap then 1 else 1 - math.exp(-dt * (if blocked then 6 else 1.2)))
	elevation = shot.elevation + (1.32 - shot.elevation) * lift
	return target + offsetOf(azimuth, elevation) * distance, target
end

-- High over the building, turning. Used before the first clip and after the last.
local function wideShot(): (Vector3, Vector3)
	local azimuth = (Replay.Shot and Replay.Shot.azimuth or 0.6) + 0.7 + clock * 0.03
	return target + offsetOf(azimuth, 0.95) * 92, target
end

---------------------------------------------------------------- running order

local function startClip()
	local clip = clips[clipIndex]
	cursor, noiseCursor, actCursor = 1, 1, 1
	focused = false
	Replay.Clip = clip
	from, to = Replay.Plan(clip, budget)
	Replay.Time = from
	follow(clip)
	cursor = indexAt(clip, from)
	Replay.Shot = chooseShot(clip)
	poseAll(clip, from, 0, 0)
end

local function roll()
	stage, stageTime = "Clip", 0
	cutApplied = -1 -- cut again, in case the ghost view gave its storeys back during the intro
	Replay.Playing = true
	Replay.ClipStarted:Fire(Replay.Clip)
end

local function endClip()
	local clip = Replay.Clip
	Replay.Playing = false
	S.Echo.TimeScale = 1
	hideLine()
	stageTime = 0
	if clips[clipIndex + 1] then
		stage = "Gap"
	else
		stage = "After"
	end
	Replay.ClipEnded:Fire(clip)
end

function Replay:Begin(content)
	if self.Active then
		return
	end
	self.Active = true
	table.clear(clips)
	for _, clip in { content.finalKill or false, content.nearMiss or false } do
		if clip and clip.frames and #clip.frames >= 2 then
			table.insert(clips, clip)
		end
	end
	folder = Instance.new("Folder")
	folder.Name = "Replay"
	folder.Parent = workspace
	line = neon(Vector3.new(0.05, 0.05, 1))
	for index = 1, TICKS do
		ticks[index] = neon(Vector3.new(0.04, 0.3, 0.04))
		tickFrames[index] = PARK
	end
	local left = S.State.Round.endsAt - S.State.Now()
	if left < 2 or left > 60 then
		left = Config.Phase.Replay
	end
	budget = math.clamp((left - INTRO - 0.5 - GAP * math.max(#clips - 1, 0)) / math.max(#clips, 1), 2.5, LONGEST)
	cast()

	S.World:SetLights(true, 1.4)
	S.Audio:Play("LightsOn")
	S.Camera:SetMode("Replay")
	stage, stageTime, clipIndex = "After", 0, 0
	afterFrom = nil
	local data = S.World.Data
	target = if data then (data.bounds.min + data.bounds.max) / 2 * Vector3.new(1, 0, 1) else Vector3.zero
	if clips[1] then
		clipIndex = 1
		startClip()
		target = self.Shot.middle
		stage = "Intro"
	end
end

function Replay:Stop()
	if not self.Active then
		return
	end
	if self.Playing then
		endClip()
	end
	self.Active, self.Clip, self.Shot, self.Time = false, nil, nil, 0
	stage = "Off"
	message = nil
	S.Echo.TimeScale = 1
	for _, rig in rigs do
		rig:Destroy()
	end
	table.clear(rigs)
	table.clear(tracks)
	table.clear(gone)
	table.clear(speeds)
	table.clear(lastSeen)
	table.clear(clips)
	folder:Destroy()
	folder, line = nil, nil
	table.clear(ticks)
	table.clear(tickFrames)
	cutAbove = nil
	applyCut()
	S.World:SetFocus(nil)
	S.World:SetLights(false, 0.8)
	if S.Camera.Mode == "Replay" then
		S.Camera:SetMode("Lobby") -- Camera corrects this itself if you belong somewhere else
	end
end

function Replay:Start()
	local function consider()
		if message and S.State.Round.phase == "Replay" and S.State.Me.state ~= "Tutorial" then
			self:Begin(message)
		end
	end
	S.State.ReplayReady:Connect(function(content)
		message = content or {}
		consider()
	end)
	S.State.RoundChanged:Connect(function(round, previous)
		if round.phase == previous then
			return
		end
		if round.phase == "Replay" then
			consider()
		elseif round.phase == "Results" and self.Active then
			-- The bill arrives in the dark. The camera keeps circling until the lobby.
			if self.Playing then
				endClip()
			end
			stage, stageTime = "After", 0
			S.World:SetLights(false, 2.4)
		else
			self:Stop()
			message = nil
		end
	end)
	S.State.MeChanged:Connect(function(me)
		if me.state == "Tutorial" then
			self:Stop()
		end
	end)
end

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

function Replay:Step(dt)
	if not self.Active then
		return
	end
	clock += dt
	stageTime += dt
	applyCut()
	local clip = self.Clip
	local drive = S.Camera.Mode == "Replay"
	if stage == "Intro" then
		poseAll(clip, self.Time, 0.0001, 0)
		local eye, at = frameShot(clip, dt, true)
		local wide = wideShot()
		if drive then
			look(wide:Lerp(eye, smooth(stageTime / INTRO)), at)
		end
		if stageTime >= INTRO then
			roll()
		end
	elseif stage == "Clip" then
		local speed = Replay.SpeedAt(clip, self.Time)
		S.Echo.TimeScale = speed
		local step = dt * speed
		self.Time = math.min(self.Time + step, to)
		if not focused and self.Time >= clip.focus then
			focused = true
			S.Audio:Play("Focus")
			self.Focus:Fire(clip)
		end
		poseAll(clip, self.Time, step, dt)
		playNoises(clip, self.Time)
		if clip.kind == "NearMiss" then
			local a, b = pairNow(clip)
			local lift = Vector3.new(0, 0.7, 0)
			local offset = self.Time - clip.focus
			drawLine(a + lift, b + lift, smooth((offset + 0.4) / 0.3) * (1 - smooth((offset - 0.5) / 0.3)))
		end
		local eye, at = frameShot(clip, dt, stageTime <= dt)
		if drive then
			look(eye, at)
			S.World:SetFocus((eye - at).Magnitude, 9)
		end
		if self.Time >= to then
			afterFrom = eye
			endClip()
		end
	elseif stage == "Gap" then
		if stageTime >= GAP then
			clipIndex += 1
			startClip()
			roll()
		end
	elseif stage == "After" then
		local wide, at = wideShot()
		if drive then
			local t = smooth(stageTime / 5)
			look(if afterFrom then afterFrom:Lerp(wide, t) else wide, at)
			S.World:SetFocus(nil)
		end
	end
end

return Replay
