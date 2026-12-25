/*
	What the preview shows. Each scene is a short script for the server side of a simulated game: it sends the same remote
	payloads the real services send, waits on the shared clock, and the real client does the rest.
	`steps`: { server: Luau } runs with the helpers below in scope, { client: Luau } runs inside the player's machine,
	{ wait: seconds } advances the clock. A failing step is reported and the scene is drawn as far as it got.
*/

export const SERVER_PRELUDE = `
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local MapKit = require(Shared.MapKit)
local Codec = require(Shared.Codec)
local Nav = require(Shared.Nav)
local map = MapKit.Get("School")
local N = Config.Noise
local UP = Vector3.new(0, Config.Body.RootHeight, 0)
local player = game:GetService("Players"):GetPlayers()[1]

local function now() return workspace:GetServerTimeNow() end
local function send(name, ...) Net.Send(player, name, ...) end

local NAMES = { "you", "quietly_max", "Oona", "brickfoot", "Tamsin", "deaf_leopard" }
local LEVELS = { 14, 9, 31, 3, 22, 6 }
local TITLES = { "Light Sleeper", nil, "Head Girl", nil, "Bad Influence", nil }
local function roster(dead)
	local list = {}
	for id, name in NAMES do
		list[id] = { id = id, name = if id == 1 then player.Name else name, userId = if id == 1 then player.UserId else -id, colour = ({ 1, 3, 5, 7, 2, 4 })[id],
			isBot = id > 4, alive = not (dead and dead[id]), title = TITLES[id], style = nil, level = LEVELS[id] }
	end
	return list
end
local function round(phase, left, dead, extra)
	local people = roster(dead)
	local alive = 0
	for _, entry in people do
		if entry.alive then alive += 1 end
	end
	local state = { phase = phase, endsAt = now() + left, modifier = "Applause", map = "School", alive = alive, total = #people, roster = people, round = 7 }
	for key, value in extra or {} do state[key] = value end
	send("Round", state)
end
local function place(state, pos, yaw) send("Place", { id = 1, state = state, colour = 1, pos = pos and pos + UP, yaw = yaw }) end
local function noise(...)
	local events = { ... }
	for _, event in events do
		event.t = event.t or now()
		event.y = event.y or 0
	end
	send("Noise", events)
end

-- A place with somewhere to look: the graph node with the most neighbours, facing the longest straight link.
local function stage(skip)
	local count = {}
	for _, link in map.links do
		count[link[1]] = (count[link[1]] or 0) + 1
		count[link[2]] = (count[link[2]] or 0) + 1
	end
	local order = {}
	for index, node in map.nodes do
		if math.abs(node.Y) < 1 then table.insert(order, index) end
	end
	table.sort(order, function(a, b)
		if (count[a] or 0) ~= (count[b] or 0) then return (count[a] or 0) > (count[b] or 0) end
		return a < b
	end)
	local here = map.nodes[order[1 + (skip or 0)]]
	local best, reach = Vector3.new(0, 0, -1), 0
	for _, node in map.nodes do
		local gap = node - here
		if math.abs(gap.Y) < 1 and gap.Magnitude > reach and gap.Magnitude < 70 then
			local clear = not workspace:Raycast(here + UP, gap)
			if clear then best, reach = gap.Unit, gap.Magnitude end
		end
	end
	return here, best, math.atan2(-best.X, -best.Z), reach
end
local here, ahead, yaw, reach = stage(0)
local right = Vector3.new(-ahead.Z, 0, ahead.X)

local DAY = 24 * 3600
local owned = {}
local Cosmetics = require(Shared.Cosmetics)
for index, entry in Cosmetics.List do
	if entry.free or index % 3 == 1 then owned[entry.id] = true end
end
local equipped = {}
for _, slot in Cosmetics.Slots do
	for _, entry in Cosmetics.InSlot(slot) do
		if owned[entry.id] then equipped[slot] = entry.id break end
	end
end
local Progression = require(Shared.Progression)
local badges = {}
for index, badge in Progression.Badges do
	if index % 2 == 1 then badges[badge.id] = true end
end
local daily = {}
for index, entry in require(Shared.Challenges).ForDay(20812) do
	daily[index] = { id = entry.id, text = entry.text, goal = entry.goal, coins = entry.coins, progress = if index == 1 then entry.goal else math.floor(entry.goal * 0.4), done = index == 1 }
end
local function profile(extra)
	local data = { coins = 1240, xp = 5230, level = Progression.Level(5230), owned = owned, equipped = equipped, daily = daily, dailyEndsAt = now() + 5 * 3600 + 720,
		stats = { rounds = 61, wins = 9, elims = 48, closest = 2.4, bestStreak = 3, streak = 1 }, badges = badges,
		season = { id = Progression.Season.id, name = Progression.Season.name, tier = 6, xp = 340, xpPerTier = Progression.Season.xpPerTier, premium = false, claimed = 6 },
		tutorialDone = true, settings = {}, products = Config.Products }
	for key, value in extra or {} do data[key] = value end
	send("Profile", data)
end
local function self(extra)
	local data = { bottles = 2, item = false, itemUntil = 0, clapReadyAt = 0, strikeReadyAt = 0, fakes = 2, predicted = false, outside = 0 }
	for key, value in extra or {} do data[key] = value end
	send("Self", data)
end
local function hunt(left, dead, at, facing)
	profile()
	round("Drop", 1, dead)
	place("Alive", at or here, facing or yaw)
	self()
	task.wait(1)
	round("Hunt", left, dead)
end
-- a went out or was missed, b did it.
local function clip(kind, a, b, distance)
	local colours = { 1, 3, 5, 7, 2, 4 }
	local frames, noises = {}, {}
	for index = 0, 72 do
		local t = index / 12
		local gap = math.max(2.5, 26 - t * 5.2)
		local e = {
			{ id = a, pos = here + ahead * (6 + t * 0.4) + UP, yaw = yaw + 0.4, stance = 1 },
			{ id = b, pos = here + ahead * (6 + gap) + right * math.sin(t) * 1.5 + UP, yaw = yaw + math.pi, stance = if t > 3.5 then 3 else 2 },
			{ id = 255, pos = here + ahead * 34 - right * (10 - t) + UP, yaw = yaw + 1.2, stance = 2 },
		}
		if kind == "FinalKill" and t > 4.75 then table.remove(e, 1) end
		table.insert(frames, { t = t, e = e })
		if index % 5 == 0 and #e == 3 then
			table.insert(noises, { t = t, k = N.Step, p = e[2].pos - UP, r = 24, c = colours[b] })
		end
	end
	table.insert(noises, { t = 4.6, k = N.Strike, p = frames[56].e[2].pos - UP, r = 45, c = colours[b] })
	return { kind = kind, a = a, b = b, focus = 4.7, distance = distance, duration = 6, frames = frames, noises = noises,
		actors = { { id = a, name = if a == 1 then player.Name else NAMES[a], colour = colours[a] }, { id = b, name = NAMES[b], colour = colours[b] } } }
end
`;

// Runs once, before the client boots: the parts of the server the client depends on.
export const SERVER_BOOT = `
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local MapKit = require(Shared.MapKit)
Net.Setup()
local folder = MapKit.Build(MapKit.Get("School"), workspace)
folder.Name = "Map"
folder.Parent = workspace
Net.Get("Query").OnServerInvoke = function(player, name, which)
	local rows = {}
	for index, who in { "Oona", "slowclap", "quietly_max", "HALLMONITOR", "brickfoot", "Tamsin", "deaf_leopard", "nine_volt", "Mothball" } do
		if which ~= "Friends" or index % 3 == 1 then
			table.insert(rows, { name = who, userId = -index, wins = math.floor(412 / index), you = false })
		end
	end
	table.insert(rows, { name = player.Name, userId = player.UserId, wins = 9, you = true })
	return rows
end
`;

const server = (code) => ({ server: code });
const wait = (seconds) => ({ wait: seconds });
const client = (code) => ({ client: code });

const lobby = [server(`profile() round("Lobby", 14) place("Lobby") self()`), wait(2.5)];
const screen = (id) => ({
  id: `menu-${id.toLowerCase()}`, title: id, group: "Menu",
  steps: [...lobby, client(`require(Client.UI.Menu):Open("${id}")`), wait(2.2)],
});
const replay = [
  server(`hunt(3, { [3] = true, [4] = true, [5] = true, [6] = true })`), wait(2),
  server(`round("Replay", 13, { [2] = true, [3] = true, [4] = true, [5] = true, [6] = true }) send("Replay", { finalKill = clip("FinalKill", 2, 1), nearMiss = clip("NearMiss", 3, 5, 2.4) })`),
];
const results = (body) => [
  server(`profile() round("Results", 9, { [2] = true, [3] = true, [4] = true, [5] = true }) place("Lobby") send("Results", ${body})`), wait(5),
];

function art(id, title, steps, words, x, width) {
  const code = `
    local Kit, Alphabet = require(Client.UI.Kit), require(Client.UI.Alphabet)
    local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
    local _, root = Kit.Screen("Art", 99)
    local size = Kit.Viewport / Kit.Scale
    local shade = Kit.New("Frame", { Visible = ${words.length > 0}, Size = UDim2.fromScale(0.62, 1), BackgroundTransparency = 0, BackgroundColor3 = Palette.Void, Parent = root })
    Kit.New("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.55, 0.4), NumberSequenceKeypoint.new(1, 1) }), Parent = shade })
    local words, y = { ${words.map((word) => `"${word}"`).join(", ")} }, 0
    local made = {}
    for index, text in words do
      local cap = size.X * ${width} / Alphabet.Measure(text)
      made[index] = Kit.Lettering(root, { Text = text, Cap = cap, Weight = 0.12, ZIndex = 2 })
      y += cap + 26
    end
    local top = (size.Y - y) / 2
    for _, word in made do
      word.Instance.Position = UDim2.fromOffset(size.X * ${x}, top)
      top += word.Cap + 26
    end`;
  return { id, title, group: "Store pictures", only: "Art", sizes: ["1920x1080"], steps: [...steps, client(code)] };
}

export const SCENES = [
  { id: "loading", title: "Loading", group: "Menu", steps: [wait(1.5)] },
  { id: "lobby", title: "Lobby", group: "Menu", steps: [...lobby, server(`send("LobbyPing", 3)`), wait(0.35)] },
  { id: "lobby-countdown", title: "Lobby, three seconds left", group: "Menu", steps: [server(`profile() round("Lobby", 5.4) place("Lobby") self()`), wait(2.9)] },
  screen("Locker"), screen("Contracts"), screen("Season"), screen("Boards"), screen("Settings"),
  { id: "drop", title: "Drop", group: "Round", steps: [server(`profile() round("Lobby", 2) place("Lobby")`), wait(2), server(`round("Drop", 4) place("Alive", here, yaw) self()`), wait(1.9)] },
  {
    id: "clap", title: "Hunting, just clapped", group: "Round",
    steps: [
      server(`hunt(155)`), wait(5.5),
      server(`
        noise({ k = N.Step, p = here + ahead * math.min(reach * 0.6, 20) + right, r = 24, c = 5, y = yaw + 2, s = 2, f = "Tile" })
        self({ clapReadyAt = now() + 7, item = "Mimic" })
        noise({ k = N.Clap, p = here, r = 75, c = 1, y = yaw, s = 0, w = true, f = "Tile", e = {
          { p = here + ahead * math.min(reach * 0.7, 24) + UP, y = yaw + 2.6, s = 2, c = 5 }, { p = here + ahead * math.min(reach * 0.45, 14) - right * 2 + UP, y = yaw + 1, s = 1, c = 7 } } })`),
      wait(0.42),
    ],
  },
  {
    id: "dark", title: "Hunting, silence between sounds", group: "Round",
    steps: [server(`hunt(120, { [6] = true }) self({ bottles = 1, item = "Decoy" })`), wait(4), server(`noise({ k = N.Step, p = here + ahead * 9, r = 24, c = 1, y = yaw, s = 2, w = true, f = "Tile" })`), wait(0.25)],
  },
  {
    id: "hunted", title: "Hunted by the Listener", group: "Round",
    steps: [
      server(`hunt(96, { [4] = true })`), wait(1.5),
      server(`
        local from = math.min(reach * 0.75, 26)
        for index = 0, 3 do
          noise({ k = N.ListenerStep, p = here + ahead * (from - index * 4.2), r = 42, c = 13, y = yaw + math.pi, s = 3, f = "Tile" })
          task.wait(0.32)
        end
        noise({ k = N.Scream, p = here + ahead * (from - 14), r = 95, c = 13, y = yaw + math.pi, s = 3 })`),
      wait(1.6),
    ],
  },
  {
    id: "loomed", title: "It has found you. Do not move", group: "Round",
    steps: [
      server(`hunt(96, { [4] = true })`), wait(1.6),
      server(`
        for index = 0, 2 do
          noise({ k = N.ListenerStep, p = here + ahead * (12 - index * 4), r = 42, c = 13, y = yaw + math.pi, s = 2, f = "Tile" })
          task.wait(0.4)
        end
        noise({ k = N.ListenerStep, p = here + ahead * 2.6, r = 30, c = 13, y = yaw + math.pi, s = 0, f = "Loom" })
        task.wait(1.1)
        noise({ k = N.ListenerStep, p = here + ahead * 2.6, r = 30, c = 13, y = yaw + math.pi, s = 0, f = "Breath" })`),
      wait(2.4),
    ],
  },
  {
    id: "lightning", title: "Lightning, and it was there", group: "Round",
    steps: [
      server(`hunt(180) task.wait(1.88) noise({ k = N.ListenerStep, p = here + ahead * 24, r = 60, c = 13, y = yaw + math.pi, s = 0, f = "Stand" })`),
      wait(2.95),
    ],
  },
  {
    id: "ceiling", title: "It waits above the door", group: "Round",
    steps: [
      server(`
        local at, along, facing = here, ahead, yaw
        for skip = 0, 40 do -- somewhere with a ceiling it can reach
          local spot, way, turn, clear = stage(skip)
          local over = workspace:Raycast(spot + UP, Vector3.new(0, 40, 0))
          if over and over.Position.Y < 17 and clear > 18 then at, along, facing = spot, way, turn break end
        end
        hunt(150, nil, at, facing) task.wait(1.5)
        noise({ k = N.ListenerStep, p = at + along * 5, r = 24, c = 13, y = facing + math.pi, s = 0, f = "Above" })`),
      wait(2.75),
    ],
  },
  {
    id: "cupboard", title: "In a cupboard, and it has come to look", group: "Round",
    steps: [
      server(`
        local hide = map.hides[3]
        hunt(150, nil, hide.pos, hide.yaw) task.wait(1.5)
        local facing = math.atan2(-(hide.pos.X - hide.front.X), -(hide.pos.Z - hide.front.Z))
        noise({ k = N.ListenerStep, p = hide.front, r = 30, c = 13, y = facing, s = 0, f = "Drag" }) task.wait(1.4)
        noise({ k = N.ListenerStep, p = hide.front, r = 24, c = 13, y = facing, s = 0, f = "Breath" })`),
      wait(4.4),
    ],
  },
  {
    id: "silence", title: "Final silence", group: "Round",
    steps: [
      server(`hunt(1.2, { [4] = true, [5] = true })`), wait(2.1),
      server(`
        round("Silence", 45, { [4] = true, [5] = true })
        local centre = here + ahead * 12
        send("Zone", { c = centre, r0 = 60, r1 = 16, t0 = now() - 24, t1 = now() + 21 })
        self({ outside = 0 })
        task.wait(3.2)
        noise({ k = N.Heartbeat, p = here + ahead * 16 + right * 3, r = 45, c = 3, y = yaw + 2.4, s = 1 }, { k = N.Heartbeat, p = here, r = 45, c = 1, y = yaw, s = 0, w = true })`),
      wait(3.55),
    ],
  },
  {
    id: "eliminated", title: "The moment you lose", group: "Round",
    steps: [
      server(`hunt(80)`), wait(1.6),
      server(`
        noise({ k = N.Strike, p = here + ahead * 4, r = 45, c = 3, y = yaw + math.pi, s = 2 })
        noise({ k = N.Elim, p = here, r = 60, c = 1, y = yaw })
        send("Elim", { id = 1, by = 2, cause = "Strike", alive = 5 })
        round("Hunt", 80, { [1] = true })
        place("Ghost")`),
      wait(0.8),
    ],
  },
  {
    id: "ghost", title: "Ghost", group: "Round",
    steps: [
      server(`hunt(90, { [1] = true }) place("Ghost") self({ fakes = 2 })`), wait(1.2),
      server(`
        for tick = 0, 48 do
          local t = tick / 12
          send("Snapshot", Codec.Encode(now(), {
            { id = 2, pos = here + ahead * (4 + t * 2) + UP, yaw = yaw, stance = 2 }, { id = 3, pos = here + ahead * 18 + right * (t - 2) + UP, yaw = yaw + 1.5, stance = 1 },
            { id = 4, pos = map.spawns[3].Position + UP, yaw = 0, stance = 0 }, { id = 5, pos = map.spawns[6].Position + UP, yaw = 2, stance = 0 },
            { id = 6, pos = map.spawns[9].Position + UP, yaw = 4, stance = 0 }, { id = 255, pos = here + ahead * (30 - t * 2) + UP, yaw = yaw + math.pi, stance = 2 } }))
          if tick % 8 == 0 then noise({ k = N.Step, p = here + ahead * (4 + t * 2), r = 24, c = 3, y = yaw, s = 2, f = "Tile" }) end
          task.wait(1 / 12)
        end`),
      wait(3.6),
    ],
  },
  { id: "replay-kill", title: "Replay, final kill", group: "After", steps: [...replay, wait(1.1)] },
  {
    id: "replay-miss", title: "Replay, near miss in slow motion", group: "After",
    steps: [...replay, client(`
      local Banner, Replay = require(Client.UI.Banner), require(Client.Controllers.Replay)
      local limit = os.clock() + 20
      repeat task.wait() until (Banner._now and Banner._now.clip and Banner._now.clip.kind == "NearMiss" and Replay.Time >= 4.72) or os.clock() > limit`)],
  },
  {
    id: "results-win", title: "Results, won", group: "After",
    steps: results(`{ winner = 1, winnerName = player.Name, winnerColour = 1, placement = 1, total = 6, elims = 3, coins = 120, xp = 264,
      lines = { { label = "Last one standing", coins = 60, xp = 120 }, { label = "Three eliminations", coins = 45, xp = 90 }, { label = "Turned up", coins = 10, xp = 40 }, { label = "Near miss", coins = 5, xp = 14 } },
      nearMiss = 2.4, survived = 221, level = 14, levelled = true, badges = { Progression.Badges[1].id }, predicted = nil }`),
  },
  {
    id: "results-loss", title: "Results, lost", group: "After",
    steps: results(`{ winner = 3, winnerName = "Oona", winnerColour = 5, placement = 4, total = 6, elims = 0, coins = 25, xp = 58,
      lines = { { label = "Turned up", coins = 10, xp = 40 }, { label = "Survived 1:12", coins = 0, xp = 18 }, { label = "Called the winner", coins = 15, xp = 0 } },
      nearMiss = nil, survived = 72, level = 14, levelled = false, badges = {}, predicted = true }`),
  },
  // Store pictures: the game with its interface off and a few words chalked on top. Drawn at one size only.
  art("art-listener", "Thumbnail, the Listener", [
    server(`
      hunt(96) task.wait(1.5)
      for index = 0, 3 do
        noise({ k = N.ListenerStep, p = here + ahead * (24 - index * 3.6) + right * 1.5, r = 42, c = 13, y = yaw + math.pi, s = 3, f = "Tile" })
        task.wait(0.32)
      end
      noise({ k = N.Scream, p = here + ahead * 11 + right * 1.5, r = 95, c = 13, y = yaw + math.pi, s = 3 })`),
    wait(4.1),
  ], ["IT HEARS", "BETTER", "THAN YOU"], 0.05, 0.3),
  art("art-icon", "Icon, cropped from the middle", [
    server(`
      hunt(96) task.wait(1.5)
      for index = 0, 3 do
        noise({ k = N.ListenerStep, p = here + ahead * (16 - index * 3.4) + right * 2.6, r = 42, c = 13, y = yaw + math.pi, s = 1, f = "Tile" })
        task.wait(0.32)
      end`),
    wait(3.72),
  ], [], 0, 0),
  art("art-clap", "Thumbnail, the clap", [
    server(`
      hunt(155) task.wait(3)
      noise({ k = N.Clap, p = here, r = 75, c = 1, y = yaw, s = 0, w = true, f = "Tile", e = {
        { p = here + ahead * 10 + right * 3 + UP, y = yaw + 2.6, s = 2, c = 5 }, { p = here + ahead * 8 - right * 2.5 + UP, y = yaw + 1, s = 1, c = 7 }, { p = here + ahead * 17 + UP, y = yaw + 2, s = 3, c = 3 } } })`),
    wait(4.36),
  ], ["EVERY SOUND", "DRAWS YOU"], 0.05, 0.3),
  art("art-detention", "Thumbnail, detention", [
    server(`profile() round("Lobby", 14) place("Lobby") self()`), wait(3.2),
  ], ["SOUND", "HUNTER"], 0.05, 0.42),
  ...[1, 2, 3, 4].map((step) => ({
    id: `tutorial-${step}`, title: `Tutorial, step ${step}`, group: "Tutorial",
    steps: [
      server(`profile({ tutorialDone = false }) round("Lobby", 18) place("Lobby")`), wait(1),
      server(`self({ bottles = 1 }) local corridor = MapKit.Get("Corridor") place("Tutorial", corridor.spawns[1].Position, 0)`), wait(1.6),
      ...(step > 1 ? [client(`TUTORIAL_STEP(${step})`), wait(0.4)] : []),
    ],
  })),
];

export const SIZES = [
  { name: "1280x720", width: 1280, height: 720, touch: false },
  { name: "1920x1080", width: 1920, height: 1080, touch: false },
  { name: "812x375", width: 812, height: 375, touch: true },
];

export const CLIENT_PRELUDE = `
local Client = game:GetService("Players").LocalPlayer:WaitForChild("PlayerScripts"):WaitForChild("Client")
-- Plays the lesson the way a careful player would, until the wanted step is on screen.
local function TUTORIAL_STEP(wanted)
	local Tutorial, Character = require(Client.Controllers.Tutorial), require(Client.Controllers.Character)
	local Camera = require(Client.Controllers.Camera)
	local Shared = game:GetService("ReplicatedStorage").Shared
	local marks = require(Shared.MapKit).Get("Corridor").marks
	local root = Vector3.new(0, require(Shared.Config).Body.RootHeight, 0)
	local function reach(step)
		local limit = os.clock() + 40
		repeat task.wait() until Tutorial.Current >= step or os.clock() > limit
		assert(Tutorial.Current >= step, "the tutorial never reached step " .. step)
	end
	reach(1)
	Character:Teleport(marks.stop - Vector3.new(4, 0, 0) + root)
	reach(2)
	Character:Teleport(marks.stop + root)
	if wanted == 2 then
		task.wait(3)
		return
	end
	reach(3)
	if wanted == 3 then
		task.wait(1)
		return
	end
	for _ = 1, 3 do
		if Tutorial.Current == 3 then
			local back = marks.start + Vector3.new(28, 0, 0) - Character.Position
			Camera.Aim = (Vector3.new(back.X, 6, back.Z)).Unit
			Tutorial:Act("Throw")
			task.wait(3)
		end
	end
	reach(4)
end
`;
