# Sound Hunter: architecture and contracts

Read this before writing code. If something here is ambiguous, pick the simplest reading and keep to the names below.

## 1. The rule everything follows

**A client never receives the position of a player it could not hear.** There are no server-side characters. Nothing in
`Workspace` represents a player. The server keeps positions in plain Luau tables (`Actors`), and only two remotes may
carry another player's position: `Noise` (you were inside the radius) and `Snapshot` (ghosts only).
`Replay` carries positions too, but only after the round has ended.

After boot the server never creates, moves or edits a replicated instance, except `Workspace.Map`, which is built once
before any client is let in. Everything else travels through remotes.

## 2. Conventions

- Luau, `--!nonstrict`, tabs, double quotes. No external packages, no asset uploads, no `rbxassetid://`.
- Engine built-ins only: `rbxasset://sounds/...`, `rbxasset://fonts/families/...`, `rbxasset://textures/...`.
- Never set a property you are not sure exists. A strict engine simulator checks class and property names.
- `task.*` only, never `wait`/`spawn`/`delay`. No deprecated APIs (`BodyVelocity`, `Ray.new`, `Instance.new(c, parent)`).
- Comments explain *why*, in one line. No banners, no narration.
- Server and client services are tables with optional `:Init(Services)`, `:Start()`, `:Step(dt)`.
  `Init` stores references (`S = Services`), `Start` connects things. Never call another service from `Init`.
  Server `Step` runs at a fixed 20 Hz. Client `Step` runs each render frame.
- Service order is in `Main.server.luau` and `Main.client.luau`.
- `pos` for any body is the **HumanoidRootPart centre**, `Config.Body.RootHeight` above the floor. Noise positions are at **floor level**.
- `yaw` is radians, and the facing direction is `Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))`, i.e. `CFrame.Angles(0, yaw, 0).LookVector`.
- Time is always `workspace:GetServerTimeNow()`.
- Randomness: `Random.new()`.

## 3. Shared (already written, do not edit): `src/shared`

`Config`, `Palette`, `Modifiers`, `Chladni`, `Net`, `Codec`, `Items`, `Signal`, `Maid`. Read them; they define all numbers and remote names.

Written by agents:

- `MapKit` (map agent), `Nav` (map agent), `Maps/School`, `Maps/Corridor` (map agent)
- `Cosmetics`, `Challenges`, `Progression` (meta agent)

### Map data (`Maps/School.luau` returns this)

```lua
{
  id = "School", name = "The Abandoned School",
  bounds = { min = Vector3, max = Vector3 },
  boxes = { {
    cf = CFrame, size = Vector3,
    shape = nil | "Wedge" | "Cylinder",     -- nil is a block
    surface = "Tile"|"Concrete"|"Wood"|"Carpet"|"Metal"|"Glass"|"Water",
    kind = "floor"|"wall"|"ceiling"|"prop"|"ramp"|"decal",
    lit = Color3,                            -- colour when the lights come on
    outline = nil | false | "hazard",        -- false: never draw edges. "hazard": amber edges
    collide = nil | false,                   -- false: visual only
  } },
  spawns = { CFrame },            -- 12 or more, floor level, facing somewhere open
  pickups = { Vector3 },          -- 14 or more, floor level
  bottles = { Vector3 },          -- 12 or more, floor level
  den = Vector3,                  -- where the Listener sleeps, floor level
  hazards = { { id = string, kind = "Piano"|"Cymbal"|"Drum"|"Bell"|"Locker"|"Drip"|"Door", pos = Vector3, trigger = number, noise = number, cooldown = number, every = { min, max }? } },
                                  -- `trigger`: sets off when a body comes this close (0 = never). `every`: also goes off by itself
  nodes = { Vector3 }, links = { { a, b } },   -- waypoint graph at floor level; every link is walkable in a straight line by a body of radius 1.2
  rooms = { { name = string, min = Vector3, max = Vector3 } },
  doors = { { hinge = Vector3, along = Vector3, into = Vector3 } }?,   -- door leaves; each also has a "Door" hazard
  hides = { { pos = Vector3, front = Vector3, yaw = number } }?,       -- cupboards: the middle, where to stand to look in, the way out
  strokes = { Segment }?, lamps = { { pivot, drop, boxes } }?,         -- lines without a box; things that swing
  circles = { Vector3 },          -- candidate centres for the final safe area, in open walkable places
}
```

### `MapKit`

```lua
MapKit.Get(id) -> data                         -- requires and caches Maps/<id>
MapKit.Build(data, parent) -> Folder           -- creates Parts named tostring(index) for data.boxes[index], black, anchored, attribute "Surface"; folder attribute "MapId"
MapKit.SurfaceAt(data, pos) -> string          -- floor surface under a point (pure maths, no raycast; picks the highest floor/ramp under pos.Y + 1)
MapKit.FloorAt(data, pos) -> number?           -- floor height under a point (pure maths)
MapKit.Segments(data, maxLength) -> { Segment }  -- the outline edges. Segment = { a = Vector3, b = Vector3, mid = Vector3, hazard = boolean, box = number }
                                               -- hidden edges (inside other boxes, flush floor seams, undersides) are dropped, long edges are split
MapKit.RoomAt(data, pos) -> string?
```

### `Nav`

```lua
local nav = Nav.new(data)
nav:Path(from: Vector3, to: Vector3) -> { Vector3 }   -- floor-level points, ends at (or as near as possible to) `to`; A* over the graph
nav:Nearest(pos) -> number                             -- node index on the same storey
nav:RandomPoint(rng) -> Vector3
nav:Distance(a, b) -> number                           -- path length
```

## 4. Network payloads

```lua
NoiseEvent = {
  k = number,        -- Config.Noise kind
  p = Vector3,       -- floor-level position
  r = number,        -- radius in studs
  c = number,        -- colour index (Palette). 0 neutral, 1-12 players, 13 Listener, 14 hazard
  y = number?,       -- yaw of the body that made it
  s = number?,       -- stance; present when a body silhouette should flash (Step, Strike, Clap, Flare, Heartbeat, ListenerStep, Scream)
  w = boolean?,      -- true: this was you
  f = string?,       -- surface name, for footstep sound; or hazard kind for Hazard; or item name for Hum;
                     -- or, on a ListenerStep that is not a step, what it is doing: "Click", "Turn", "Drag", "Breath", "Loom",
                     -- "Tune", "Answer", "Stand", "Above"
  e = { { p = Vector3, y = number, s = number, c = number } }?,  -- clap echoes: moving bodies (root position). Only sent to the clapper
  t = number,        -- server time
}
```
Decoy, ghost and Mimic noises use exactly the same fields as real ones, so a client cannot tell them apart.
Step events alternate feet on the client.

```lua
RoundState = { phase, endsAt, modifier = modifierId, map = "School", alive = n, total = n,
  roster = { { id, name, userId, colour, isBot, alive, title, style, level } }, round = n, rematch = votes }
  -- phase: "Waiting" | "Lobby" | "Drop" | "Hunt" | "Silence" | "Overtime" | "Replay" | "Results"
PlaceMessage = { id, state = "Lobby"|"Alive"|"Ghost"|"Tutorial", colour, pos = Vector3?, yaw = number? }
SelfState (partial) = { bottles, item = string|false, itemUntil, clapReadyAt, strikeReadyAt, fakes, predicted = id|false, outside = seconds outside the circle }
ZoneState = { c = Vector3, r0, r1, t0, t1 }      -- radius goes linearly from r0 to r1 between server times t0 and t1. nil/false clears it
Elim = { id, by = id?, cause = "Strike"|"Listener"|"Circle"|"Left", alive = n, title? , effect? }
Clip = { kind = "FinalKill"|"NearMiss", a = id, b = id?, focus = secondsIntoClip, distance = studs, duration = seconds,
  actors = { { id, name, colour } }, frames = { { t = seconds, e = { { id, pos, yaw, stance } } } }, noises = { { t, k, p, r, c } } }
  -- Listener appears in frames with id 255
ReplayMessage = { finalKill = Clip?, nearMiss = Clip? }
ResultsMessage = { winner = id?, winnerName, winnerColour, placement = n, total = n, elims = n, coins = n, xp = n, lines = { { label, coins, xp } },
  nearMiss = studs?, survived = seconds, level = n, levelled = boolean, badges = { string }, predicted = boolean? }
PublicProfile = { coins, xp, level, owned = { [id]=true }, equipped = { Colour, Steps, Effect, Title }, 
  daily = { { id, text, goal, progress, done, coins } }, dailyEndsAt, stats = { rounds, wins, elims, closest, bestStreak, streak },
  badges = { [id]=true }, season = { id, name, tier, xp, xpPerTier, premium, claimed = n }, tutorialDone = boolean, settings = table, products = Config.Products }
```

`Act` names (client to server): `Ready`, `Strike` (yaw), `Throw` (unit Vector3 aim), `Clap`, `UseItem`, `GhostNoise` (Vector3), `Predict` (actor id),
`Rematch`, `EnterTutorial`, `TutorialDone`, `LeaveTutorial`, `Settings` (table), `Equip` ({slot, id}), `Buy` (id), `BuyPass`, `BuyCoins` (500|1500).
`Query` names: `Board` ("Global" | "Friends") returns `{ { name, userId, wins, you } }`.

`Gateway` is the only server module that connects `Act`, `Move` and `Query`. It type-checks arguments (NaN, infinities, table size),
rate-limits per player, then calls the services below.

## 5. Server services: `src/server/Services`

Gameplay agent: `Map`, `Actors`, `Noise`, `Movement`, `Combat`, `Items`, `Hazards`, `Listener`, `Director`, `Zone`, `Snapshot`, `Gateway`.
Meta agent: `Rules`, `Ghosts`, `Bots`, `Replay`, `Data`, `Rewards`, `Shop`, `Boards`, `Round`.

```lua
Actor = { id, name, userId, player = Player?, isBot, colour, style, title,
  state = "Lobby"|"Alive"|"Ghost"|"Tutorial", pos, yaw, stance, speed,       -- pos/yaw/stance are the validated truth
  elims, joinedAt, spawnedAt, diedAt, placement, bottles, item, bootsUntil, mimic = boolean,
  clapReadyAt, strikeReadyAt, throwReadyAt, outside, fakes, stats = { sprinted = bool, claps, throws, itemsUsed, distance, luredElims, closest } }

Rules.Current                              -- resolved modifier table (Modifiers.Resolve); Rules:Choose() picks this week's

Map.Data, Map.Nav, Map.Folder
Map:Sees(a: Vector3, b: Vector3) -> boolean                -- line of sight through map geometry (raycast, Include filter on Map.Folder)
Map:Cast(origin, displacement) -> RaycastResult?
Map:SurfaceAt(pos) -> string                               -- applies Rules.Current.floor

Actors:All() / :Alive() / :Get(id) / :FromPlayer(player)
Actors:AddBot() -> Actor / :Remove(actor)
Actors:SetState(actor, state)                              -- also tells the client (Place)
Actors:Place(actor, cframeAtFloor, state)                  -- moves, resets movement history, sends Place with pos and yaw
Actors:ResetForRound(actor)                                -- bottles, items, cooldowns, stats
Actors:SendSelf(actor, partial)                            -- no-op for bots
Actors:AssignColours()                                     -- unique colours; equipped colour first when free
Actors.Added, Actors.Removed, Actors.StateChanged(actor, previous)

Noise:Emit({ kind, pos, radius, colour, actor?, yaw?, stance?, surface?, echoes?, silentTo?, fake? }) -> event
   -- The only sender of the Noise remote. Sends to every player whose actor is Alive and within radius, and to every Ghost.
   -- Applies Mimic (actor.mimic) to colour. actor's own client gets w = true and always hears itself.
   -- Events are batched per player and flushed once per Step.
Noise.Made(spec, time)                                      -- Signal for the Listener, bots, replay, rewards. spec.actor may be nil

Movement:Submit(actor, pos, yaw, stance)                    -- validates a client move: finite, speed, burst, walls (Map:Cast), floor height, bounds. Rejects with Correct
Movement:MoveBot(actor, target: Vector3, stance, dt) -> reached: boolean      -- straight line at stance speed, uses Map.Nav points the bot supplies
   -- Both feed the same footstep accumulator, which calls Noise:Emit. The stance used for noise is never quieter than the observed speed allows.

Combat:Strike(actor, yaw) / :Clap(actor) / :Throw(actor, direction)
Combat:Eliminate(actor, by: Actor?, cause)                  -- only valid while Round.Live. Emits Elim noise, sets Ghost, broadcasts Elim, fires Combat.Eliminated(actor, by, cause)

Items:Begin() / :End() / :Use(actor)                        -- spawns pickups and bottles for a round; pickup hum noises; auto-collect in range
Hazards:Begin() / :End()
Listener:Begin() / :End(); Listener.Pos, Listener.Yaw, Listener.State = "Asleep"|"Prowl"|"Heard"|"Hunt"|"Listen"|"Search"|"Lurk"|"Feed"|"Linger"|"Gone"; Listener:Enrage()
Zone:Begin() / :End() / :Collapse(); Zone.State; Zone:RadiusAt(t); Zone:Inside(pos)     -- final silence: heartbeat noises, outside timers

Ghosts:Fake(actor, pos) / :Predict(actor, targetId); Ghosts:Settle(winner)
Bots: brains for bot actors; reads the world only through Noise.Made within earshot, so bots do not cheat
Replay:Begin() / :Stop() -> ReplayMessage                    -- records all actors + Listener at Config.Replay.Rate; tracks the closest miss between living actors
Round.Phase, Round.Live (true in Hunt/Silence/Overtime), Round.EndsAt, Round:Broadcast(), Round.Started, Round.Ended(winner)
Round:EnterTutorial(player) / :LeaveTutorial(player) / :Rematch(player) / :Ready(player)
Data:Get(player) -> profile (raw, mutable) or nil; Data:Push(player) sends the PublicProfile; Data.Loaded(player, profile)
Rewards: listens to Round, Combat, Ghosts; pays out; builds ResultsMessage; daily challenges
Shop:Buy(player, id) / :Equip(player, slot, id) / :BuyPass(player) / :BuyCoins(player, amount)
Boards:Query(player, which)
```

### Listener behaviour
Sleeps `SleepTime` (snores as a faint red ping), then wakes with a Scream. Scores each remembered noise by `radius / (1 + age) - distance * 0.15`
and walks to the best one by `Map.Nav`, not quite exactly. Ignores its own noises and Hum. Each stride emits `ListenerStep`, colour 13, with yaw and stance.
Everything else it does also has a sound (a `ListenerStep` whose `f` names it, a "tell"), because the player has to be able to learn it:

| State | What it does | What you hear |
| --- | --- | --- |
| Prowl | Does its rounds, more often than not past places where it has heard somebody | Steps, a click now and then, nails along anything metal. Sometimes it treads softly |
| Heard | Stops for `Pause` seconds | Nothing. That is the warning |
| Hunt | Goes to the noise. Runs if it is loud, fresh and within `RageRange`; walks if it is faint or further than `Far` | Steps, a scream if it has not screamed for a while |
| Listen | Stands where the noise was and hears `SharpEars` times as far | A turn of the head, then clicks |
| Search | Tries `Searches` places nearby | Steps, clicks at each stop |
| Check | Stands at a cupboard's `front` for `CheckTime` seconds. Goes there if it heard or followed somebody in, and sometimes looks into an empty one near a noise | Nails, breath, one click |
| Follow | Walks `Gap` studs behind somebody who is walking, only while they walk, and one step longer. Loses them after `Loses` seconds of silence | Your steps, and one too many. Breath when you stop |
| Loom | Has reached somebody. Stands over them; `LoomGrace` seconds to stop moving. Whoever then moves is taken, whoever does not is left alone for `Spared` seconds | `Loom`, then breath |
| Lurk | Goes to a doorway and waits just inside | Soft steps, then only `Breath`, `BreathRadius` studs |
| Feed | Stays with whoever it took; deaf beyond `FeedEars` | `Breath` |

Things it does that hurt nobody, all of them tells (`Config.Listener`, from `Notes` down):

| Tell | When |
| --- | --- |
| `Tune` | One note of `Notes`, every `NoteEvery` seconds, on its rounds and while it feeds. Whatever interrupts it interrupts the tune |
| `Answer` | `AnswerAfter` seconds after somebody claps, if it is still listening or on its way. At most every `AnswerEvery` seconds |
| `Stand` | The moment rain begins, to the nearest person within `StandRadius` in a straight line. `Director:Stage()` tries to have it somewhere visible by then |
| `Above` | Breath, while it waits by a door under a ceiling lower than `HangHeight`. It comes down with an ordinary footstep |
| `Turn` | Also `LookBack` seconds after it has let somebody go |

- While it lurks it ignores everything further off than `Patient`, except bottles, flares and hazards.
- The client draws the rest from what it knows: `Listener.Taken` (the horn, `Rig:Grow`), the ceiling (`Rig.Hanging`), and bending to the slats of a cupboard you are in (`Rig:Express("Peer")`).
- It reaches anybody within `Radius` who moves or has just made a noise. Somebody still and silent it has to walk into (`StillReach`).
- Reaching is not killing. The first `Mercy` times it looms, and it always looms over somebody who is standing still. Only overtime skips this.
- Hiding is a place and a stance, not an action: `Map:HideAt(feet)` and standing still (`Listener:Hidden`). Its reach is then 0. Moving in there brings it down on you, and so does being heard in the same
  cupboard more than `Trust` times, but it still only looms. Overtime ignores cupboards. Other players can always strike you.
- A `Door` hazard sounds for walking and sprinting, not for crouching, and covers half of its doorway. It is a noise like any other, not a lure.
- With several people about, see `docs/multiplayer.md` for who it picks. `Listener:Subject()` is that person. `Listener:Grace(actor)` is how long they get to stand still, lag included.
- `Round` gives a newcomer a bot's place during the first `Players.LateJoin` seconds of a hunt; `spent` remembers who has already had their life.
- `Director` spaces the round: `Mood` goes Calm, Build, Peak. It suggests where the Listener walks (`Where`), how well it hears (`Ears`) and whether bots should leave each other be (`Ahead`). It never hands out a position.
- A noise gives somebody away only where they are (`BESIDE_YOU`): a bottle breaking elsewhere does not count against whoever threw it. Broken further off than `Beside` it calls
  the Listener off the person it is standing over, who is then left alone for `Spared` seconds.
- While it is busy, only a bottle, a hazard or a flare further off than `Focus` calls it away.
- After walking to `Learns` broken bottles with nobody near them, it goes to where the next one was thrown from (`spec.from`, server only). Reset every round.
- In overtime none of the hesitation applies.
- If its target noise came from a different actor (or was thrown by one), that actor's `stats.luredElims` is credited.

## 6. Client: `src/client`

`State` and `UI/Kit` are written. `State` is the only module that listens to remotes; everybody else connects to its signals.

World agent: `Controllers/World`, `Echo`, `Phantoms`, `Listener`, `Zone`, `Replay`, `Audio`.
Body agent: `Controllers/Input`, `Character`, `Camera`, `Lobby`, `Ghost`, `Tutorial`.
HUD agent: `UI/Hud`, `Touch`, `Banner`, `GhostHud`, `TutorialHud`.
Menu agent: `UI/Menu` (with sub-screens in `UI/Screens/*.luau`), `Results`.

```lua
World:SetLights(on: boolean, time: number?)     -- off: everything black. on: map boxes take their `lit` colour, warm light, ceilings hidden
World:Load(data, folder)                        -- which map is being drawn (School or Corridor); World.Data, World.Folder
World.LightsOn
World:HideCeilings(on: boolean)                 -- ghosts and replay look down from above

Echo:SetSegments(segments)                      -- outline edges for the current map
Echo:Ping(event: NoiseEvent)                    -- expanding ring, outlines lighting up as the wave passes, a brief light, footprints
Echo:RevealAll(seconds, color)                  -- Flare
Echo:Clear()
Phantoms:Flash(pos, yaw, stance, colour, seconds)   -- a silhouette that appears and dissolves (pos = root centre)
Phantoms.NewRig(colourIndex, options) -> Rig        -- the shared body used by Character, Lobby, Ghost, Replay
   Rig.Model, Rig.Root (HumanoidRootPart), Rig:Pose(cframe, stance, speed, dt), Rig:Animate(speed, stance, dt) (limbs only), Rig:SetColour(i),
   Rig:SetGlow(0..1), Rig:Act("Strike"|"Clap"|"Throw"), Rig:Destroy()
Phantoms.NewListenerRig() -> same interface, plus Rig:Express(name): what it is doing, by the `f` of its sound, "Scream", or nil for a step
   Rig.Held (stop mid stride; the horn goes on moving), Rig.Fear (people, 0..1: hands over the mouth)
Audio:Play(name, { pos?, at?, volume?, pitch?, parent?, mid?, high? }) / :Noise(event) / :SetDrone(0..1) / :UI(name)
Audio.Hush (0..1: how far the background has dropped out), Listener.Silence (it was near and loud, and has stopped)
Input.Pressed(action), Input:Press(action)      -- actions: Strike, Clap, Throw, Item, CrouchToggle, SprintToggle. Touch buttons call Input:Press
Input:SetEnabled(on), Input.WantCrouch, Input.WantSprint, Input.Device = "Keyboard"|"Gamepad"|"Touch", Input.DeviceChanged
Character.Rig, Character.Position, Character.Yaw, Character.Stance, Character.Speed, Character:Spawn(pos, yaw, colour), Character:Despawn(), Character.Active
Camera:SetMode("Lobby"|"Follow"|"Ghost"|"Replay"|"Off"), Camera.Mode, Camera:Shake(0..1), Camera.Aim (unit Vector3), Camera.Yaw
Ghost.Bodies, Ghost:PlaceFake(worldPos), Ghost.Placed
Lobby:SetShown(on), Lobby:Ripple(actorId)
Tutorial:Begin(), Tutorial.Step (1..4), Tutorial.StepChanged(step, text), Tutorial.Finished
Replay:Playing, Replay.ClipStarted(clip), Replay.ClipEnded(clip), Replay.Focus(clip)   -- Focus fires at the slow-motion moment
```

UI reads `Services.State` and calls `Net.Fire("Act", ...)`.

## 7. Art direction: "Heard, not seen"

`docs/art-direction.md` is the rulebook. In code:

- `World/Sonar`: `SetTarget(name, folder)` says what sound can land on (`World` sets "Map", `Lobby` sets "Lobby"); `Cast(origin, spec)` sends the rays.
  Dashes and running lights are pooled by `Quality` (`tier.dashes`, `tier.runners`). `Echo:Ping` drives it for noises, `Echo:Sound` for a bare front.
- `World/Acoustics` is how the building carries sound. `Rooms(data)` gives every room its own reverb from its size and surfaces; `Paths(data, blocked):Hear(ear, source, clock)`
  bends a sound through the doorway it would come through. `Audio` shares six mixer groups between the rooms that are ringing. The Listener's group is nested in the room it is in.
- `Controllers/House` moves the scenery (doors, lamps, dust, rain) on this client only. It reacts to noises the player heard and to nothing else. Rain follows `Config.Rain`, which the
  server's `Director:Raining()` reads too, so the Listener is deafened at the same moments without a message.
- `World/Traces` is writing on the walls, handed to `Echo` as ordinary edges. `MapKit`'s `B.stroke` / `data.strokes` are single lines with no box behind them.
- `Sonar` asks each surface how it answers: glass glitters, water ripples, carpet and curtains swallow, metal rings on.
- `Rig:Only(joints)` draws part of a body; joints with a `with` (petals, fingers, coat tails) go with the one they name. `Controllers/Listener:Glimpse(event)` decides which part of the Listener a sound shows.
- `Palette.Echo(index, tint?)` is what a colour index looks like as sound: white, or red for the Listener. `Ramp.Get` uses it for the world and
  `Ramp.Mark` for the marks that say who it was. `Palette.Get` is only for names and sigils.
- `UI/Dread`: vignette, heartbeat, scream after-image and `Dread:Bite()`. Fed by `Listener.Proximity` and events the client already has.
- `UI/Theme` gives colours, the font, sizes and timings their jobs. `UI/Alphabet` is the headline strokes: `Measure(text)`, `Strokes(text)`.
- `Kit.Lettering(parent, { Text, Cap, Color, Ground })`: `:Write(seconds, delay)`, `:Pulse(seconds)`, `:Wipe(0..1)`, `:Kick(pixels)`, `:SetText`, `:SetCap`,
  `:SetColor(color, ground)`. Text the alphabet cannot write falls back to a label. `Fx.Headline` fits one to a width.
- `Kit.WordButton` takes `Kind = "Primary" | "Tab"`; at most one Primary per screen. A press sets `Kit.Pressed`, where the next page's front starts.
- `Fx.Board`, `Fx.Wave(parent, from)`, `Fx.Settle` (arrives with the front) and `Fx.Scatter` make up every page change.
- `Kit.Reduce(settings)` combines reduced flashing with the device's reduced motion. Read `Kit.ReducedFlash`.
- Touch targets are at least 44 px. Every screen works at 1280x720, 1920x1080 and 812x375, with gamepad selection.

## 8. Shared content modules (meta agent writes, menu agent reads)

```lua
Cosmetics.Slots = { "Colour", "Steps", "Effect", "Title" }
Cosmetics.List = { { id, slot, name, blurb, price = coins | nil, level = n | nil, season = tier | nil, premium = bool | nil, free = bool | nil, value = any } }
   -- Colour value = palette index. Steps value = { sound = name, pitch = n, print = "Shoe"|"Paw"|"Bar"|"Dot"|"Ring" }. Effect value = effect name. Title value = text
Cosmetics.Get(id) -> entry; Cosmetics.InSlot(slot) -> { entry }
Progression.Level(xp) -> level, xpIntoLevel, xpForNextLevel
Progression.Season = { id, name, xpPerTier, tiers = { { free = cosmeticId | coins number | nil, premium = cosmeticId | coins number | nil } } }
Progression.Badges = { { id, name, text } }
Challenges.List = { { id, text, goal, coins, stat... } }; Challenges.ForDay(dayIndex) -> 3 entries
```

`NoiseEvent` also carries `st = string?`, the Steps cosmetic id. `Noise` always looks it up from **whoever currently owns the event's colour**, so a
Mimic, decoy or ghost fake wears a complete disguise.

Lobby: actors do not walk. Each stands at a slot (index in `State.Round.roster`) on a ring around a vibrating plate at `Config.LobbyOrigin`.
Pressing Clap in the lobby sends `Act Clap`; the server broadcasts `LobbyPing(actorId)`.
