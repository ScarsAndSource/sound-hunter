--!nonstrict
-- Every tunable number in the game. Distances are studs, times are seconds.
local Config = {}

Config.Body = {
	RootHeight = 3, -- HumanoidRootPart centre above the floor. actor.pos is always the root centre.
	Radius = 1.2,
	HideReach = 1.5, -- how close to the middle of a cupboard counts as being in it
}

Config.Players = {
	MaxActors = 8,
	MinActors = 4, -- a round never starts with fewer
	BotFillTo = 6, -- bots top the lobby up to this many
	LateJoin = 100, -- seconds into the hunt in which a newcomer still takes over a bot's place instead of watching
}

Config.Phase = {
	Lobby = 20,
	LobbyRematch = 6, -- lobby length once everyone presses Rematch
	Drop = 4,
	Hunt = 270, -- dread needs time. With the silence and overtime a full round is five and a half minutes
	Silence = 45,
	Overtime = 12, -- only if two or more survive the silence
	Replay = 13,
	Results = 9,
}

-- Stance numbers are sent over the network.
Config.Stance = { Still = 0, Crouch = 1, Walk = 2, Sprint = 3 }

Config.Move = {
	SendRate = 20,
	Speed = { [0] = 0, [1] = 6, [2] = 11, [3] = 19 },
	Stride = { [1] = 3.2, [2] = 4.6, [3] = 6.4 }, -- studs between footfalls
	StepRadius = { [1] = 7, [2] = 24, [3] = 48 },
	Tolerance = 1.25, -- allowed over top speed before the server rejects a move
	Burst = 7, -- studs of slack for lag spikes
}

-- Multiplies step radius.
Config.Surface = {
	Tile = 1.0,
	Concrete = 1.0,
	Wood = 0.95,
	Carpet = 0.45,
	Metal = 1.6,
	Glass = 2.6,
	Water = 1.35,
}

-- Noise kinds are sent over the network as numbers.
Config.Noise = {
	Step = 1,
	Clap = 2,
	Bottle = 3,
	Strike = 4,
	Elim = 5,
	Flare = 6,
	ListenerStep = 7,
	Scream = 8,
	Hazard = 9,
	Hum = 10, -- pickups and ambience
	Heartbeat = 11,
	Snore = 12,
}

Config.Clap = { Radius = 75, Cooldown = 7, EchoRadius = 42 } -- within EchoRadius and line of sight, MOVING bodies echo back
Config.Bottle = { Radius = 55, Cooldown = 0.8, Start = 2, Max = 3, Speed = 62, Lift = 0.28, Gravity = 90, MaxTime = 4 }
Config.Strike = { Radius = 45, Reach = 7.5, HalfAngle = 58, Cooldown = 1.1, ElimRadius = 60 }

Config.Item = {
	PickupRange = 4.5,
	RespawnTime = 22,
	ActivePickups = 7,
	ActiveBottles = 6,
	HumRadius = 16,
	HumEvery = { 6, 11 }, -- random interval
	DecoySteps = 14,
	DecoyInterval = 0.42,
	SoftBootsTime = 15,
	FlareReveal = 3.5,
}

Config.Listener = {
	SleepTime = 45,
	Radius = 4.2, -- touch distance
	Prowl = 8,
	Hunt = 12.5,
	Rage = 17, -- the target noise was close
	RageRange = 34,
	Stride = 5.5,
	StepRadius = 42,
	ScreamRadius = 95,
	ScreamCooldown = 18, -- a scream is a peak, not a siren
	Memory = 9, -- seconds before a noise stops being interesting
	SnoreEvery = 5,
	SnoreRadius = 26,
	LingerTime = 2.2,

	StillReach = 2.8, -- it has to all but walk into somebody who is standing still and silent
	Pause = { 1.1, 1.7 }, -- it hears something, and stops. This silence is the warning
	ListenTime = 3.6, -- how long it stands where the noise was
	SharpEars = 1.7, -- how much further it hears while it stands and listens
	Search = 6, -- walking speed while it looks around
	Searches = { 1, 3 }, -- places it tries before giving up
	ClickEvery = { 1.05, 1.5 },
	ClickRadius = 34,
	TurnRadius = 24,
	DragRadius = 30,
	BreathRadius = 24, -- when it stands behind a door and waits, this is all you get
	BreathEvery = { 3, 4.4 },
	WaitTime = { 6, 10 },
	SoftStep = 28, -- radius of a step when it would rather not be heard
	Feed = { 12, 18 }, -- how long it stays with somebody it has taken. The only rest anybody gets
	FeedEars = 9, -- meanwhile it only looks up for noises this close
	Far = 60, -- it walks, rather than runs, to noises further off than this
	Focus = 45, -- once it is after somebody, only a bottle, a flare or a hazard further off than this can call it away

	Gap = 14, -- how far behind you it stays when it follows
	FollowTime = { 11, 19 },
	FollowStep = 36,
	Loses = 5, -- seconds without hearing you before it admits it has lost you
	LoomTime = { 3.4, 4.8 }, -- how long it stands over somebody
	LoomGrace = 1.1, -- and how long they have to stop moving
	LoomRadius = 30,
	Beside = 9, -- while it stands over one person, a noise this close is somebody else asking for it
	Distract = 26, -- somebody running this close is worth leaving the person it is following for
	MaxLag = 0.45, -- the most that a slow connection adds to LoomGrace
	Mercy = 2, -- times a round it does that before running into it is simply the end
	Spared = { 14, 10, 44 }, -- seconds it then leaves them be: the first time, more for each time after, at most. A fright wears out

	CheckTime = { 5, 7.5 }, -- it looks into a cupboard slowly
	CheckNear = 24, -- how far from a noise a cupboard may be and still be worth a look
	CheckChance = 0.45,
	Trust = 2, -- times a round it is content to stand outside the same cupboard it heard somebody in. After that it bends down

	Learns = 2, -- bottles it falls for before it goes to where they came from

	-- What it does to people that is not killing them. Every one of these tells you where it is.
	Notes = 7, -- of a tune it hums on its rounds, one at a time. When it stops in the middle, it has heard something
	NoteEvery = 0.82,
	TuneRadius = 56,
	TuneChance = 0.6,
	Lullaby = 0.8, -- and it hums to whoever it has just taken
	AnswerChance = 0.6, -- somebody claps, and after a moment so does it
	AnswerAfter = { 0.9, 1.3 },
	AnswerEvery = 24, -- seconds before it does that again
	AnswerRadius = 75,
	StandRadius = 60, -- lightning shows it to anybody this close whom it could walk straight up to
	StandTime = 1.8,
	HangChance = 0.7, -- when it waits by a door, it may do so from the ceiling
	HangHeight = 17, -- and only from one this low
	Digests = 0.65, -- how likely it is to go and wait by a door once it has finished with somebody
	Patient = 26, -- while it waits, or is on its way to, only a noise this close or a bottle calls it off
	LookBack = { 1.5, 2.3 }, -- it leaves. After this many seconds it stops, and turns its head
	LookBackChance = 0.7,
}

Config.Director = {
	Rest = { 14, 24 }, -- seconds of quiet after a peak
	Peak = 20, -- the longest a peak may last
	Flat = 16, -- seconds without anything frightening before the Listener is nudged closer
}

-- Twice in a hunt it rains on the roof. Everybody sees the building for a few seconds, and nobody hears much, the Listener included.
Config.Rain = {
	At = { 0.34, 0.76 }, -- shares of the hunt
	Time = 7,
	Drowns = 0.45, -- how much of its hearing the Listener keeps
}

Config.Dread = {
	Lies = 1, -- steps behind you, per round, that nobody took. 0 for an honest game
	LieAfter = { 55, 120 },
	LieQuiet = 9, -- only after this many seconds without a sound
	HouseEvery = { 13, 32 }, -- seconds between a pipe, a beam, a door somewhere
}

Config.Silence = {
	StartRadius = 150,
	EndRadius = 16,
	OutsideGrace = 5, -- seconds outside the circle before you are eliminated
	HeartbeatEvery = { 4.0, 0.7 }, -- start, end
	HeartbeatRadius = { 26, 60 },
}

Config.Ghost = { Fakes = 2, FakeRadius = 24, FakeCooldown = 3, PredictReward = 15, SnapshotRate = 12 }

Config.Replay = { Rate = 12, Length = 6, NearMissMax = 14, SlowMotion = 0.28 }

Config.Echo = {
	WaveSpeed = 52, -- studs per second a sound is seen to travel. Slow enough to watch it come
	Fade = 1.05,
	SegmentLength = 7,
	PoolHigh = 420,
	PoolLow = 150,
	RingsHigh = 28,
	RingsLow = 12,
}

Config.Reward = {
	Play = 10,
	Win = 60,
	Elim = 15,
	NearMiss = 5,
	Placement = { 30, 20, 10 },
	XpPlay = 40,
	XpWin = 120,
	XpElim = 30,
	XpPerMinute = 15,
	LuredElim = 25, -- the Listener caught somebody drawn by your noise
}

-- Fill these in on the Creator Dashboard. 0 means "not for sale" and hides the button.
Config.Products = {
	SeasonPass = 0, -- game pass id
	Coins500 = 0, -- developer product ids
	Coins1500 = 0,
}

-- Places far from the arena. The lobby is only drawn on clients.
Config.LobbyOrigin = Vector3.new(0, 0, 2000)
Config.TutorialOrigin = Vector3.new(0, 0, -2000)

return Config
