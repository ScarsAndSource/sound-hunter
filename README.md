# Sound Hunter

Every sound you make shows where you are. Six to eight players hunt each other through a pitch-black school where noise is the only light.

![The lobby: detention, under one failing lamp](docs/images/lobby.jpg)

| | |
| --- | --- |
| ![A clap crosses the corridor and catches two people moving](docs/images/clap.jpg) | ![The Listener](docs/images/listener.jpg) |
| ![The lights-on replay freezes on the closest miss](docs/images/near-miss.jpg) | ![Results](docs/images/results.jpg) |

These are renders from `tools/preview`, which runs the real client code outside Roblox. Lighting and fonts differ a little in the engine.

## Open it

1. Open **`SoundHunter.rbxlx`** in Roblox Studio and press Play. Nothing else is needed: bots fill the round, so one person can play.
2. If you use Rojo, `rojo serve` works with `default.project.json`.
3. After changing anything in `src`, run `node tools/build.mjs` to rebuild the place file.

To save progress while testing in Studio, turn on *Game Settings > Security > Enable Studio Access to API Services*. Without it the game runs normally and forgets you.

## Controls

| Action | Keyboard and mouse | Gamepad | Touch | Heard within |
| --- | --- | --- | --- | --- |
| Walk | WASD | Left stick | Left thumb | 24 studs |
| Crouch | C, or hold Ctrl | B | Button | 7 |
| Sprint | Hold Shift | L3 | Button | 48 |
| Clap | Space | A | Button | 75 |
| Strike | Left mouse | RT | Button | 45 |
| Throw a bottle | Right mouse | LT | Button | 55, where it lands |
| Use item | E | X | Button | depends |

Carpet cuts footsteps by about half. Metal, water and broken glass make them louder. A clap shows anyone nearby who is moving; it cannot see someone who stands still.

**Hiding.** Ten tall cupboards stand along the walls. Walk in and stand still: the Listener may come and look, but it cannot find what does not move. Other people can.

**When it stands over you.** Do not move, and it leaves. Or throw a bottle somewhere far off: it would rather go and look. One that breaks at your own feet only tells it where you are.

**Doors.** Ten doorways have a door hanging in one half. Walking through that half creaks (30 studs), running is worse (48), crouching is silent, and so is the open half.

## Play it with other people

Roblox puts people into the same server, so there is no room code. [`docs/multiplayer.md`](docs/multiplayer.md) has the steps from testing alone to strangers on phones, who the Listener goes for, and every multiplayer case with its test.

## Before you publish

- [ ] Play it in Studio and on a real phone. See "Not verified" below.
- [ ] Creator Dashboard: set the maximum server size to **8**.
- [ ] Complete the maturity questionnaire and set the audience you want (the plan says 16+).
- [ ] Upload `assets/marketing/icon.png` and the three thumbnails.
- [ ] Optional: upload `assets/audio/*.ogg` and put the ids in `Audio.Uploaded` in `src/client/Controllers/Audio.luau`. Until then the game uses sounds built into Roblox.
- [ ] Optional: create the season pass and coin products and put their ids in `Config.Products` in `src/shared/Config.luau`. At 0 the buttons stay hidden.
- [ ] Optional: set `PLAY_URL` at the top of `web/js/main.js` once the game has a public link.

## How it keeps hidden players hidden

There are no characters on the server. Each client builds only its own body, and the server keeps everyone's position in plain tables. A living player is sent
somebody else's position only when that person makes a sound within earshot. A wallhack has nothing to read, because the position never arrives.
`tests/server/wire.test.mjs` and `tests/sim/rounds.test.mjs` read all simulated traffic during full rounds and fail if that stops being true.

## What is in it

| Plan | State |
| --- | --- |
| Free-for-all, the Abandoned School, full round loop | Built |
| Noise, surfaces, bottle, strike, four pickups | Built |
| The Listener, final silence, overtime | Built |
| Room echoes, sound round corners, a Listener that investigates, learns and waits | Built |
| It follows you, stands over you, and leaves if you do not move. A director that spaces out the fear | Built |
| Real bodies and furniture, surfaces that answer differently, writing on the walls, doors, lamps, rain | Built |
| Captions, gentle mode, four ways to be caught | Built |
| It hums, claps back, waits on the ceiling, stands in the lightning, looks in at the cupboard, and looks back when it leaves | Built |
| A Listener whose horn shows what it is doing. Twelve pupils you can tell apart by outline | Built |
| Cupboards to hide in, which it checks slowly. Doors that creak unless you crouch or keep to the other side | Built |
| Holding your breath | Not built. Left out for now |
| Ghosts: full view, two fake noises, predictions | Built |
| Lights-on replay: final kill and closest miss | Built |
| Bots and solo play | Built |
| Daily challenges, weekly rule, levels, badges, season track, boards | Built |
| Cosmetics shop, season pass | Built; real-money items are off until you add ids |
| Tutorial, touch controls, colour vision, sound compass, reduced flashing | Built |
| Duos, Nightmare, Heist, metro and hospital maps, mic noise | Not built. The plan holds these until after launch |

![Plan of the school](docs/map-plan.svg)

## Not verified

This was built on a machine without Roblox Studio. The code has been run in a simulator written for this project (`tools/`), not in Roblox itself.
Check these first:

- **Sound rings.** They are flat `Beam`s, and the docs do not say which way a beam's width points when `FaceCamera` is off.
- **The rooms.** Echo uses six `SoundGroup`s with reverb, re-tuned as rooms start to ring, with the Listener's group nested inside. Listen for clicks when a room changes, and
  check the cost on a phone. Roblox also has its own acoustic simulation (`SoundService.AcousticSimulationEnabled`, with `AudioEmitter`); it needs Studio to compare, and this game's sounds would have to move to the newer audio objects first.
- **The rain.** Up to 300 raycasts a second and three 60-stud lights for seven seconds, on High. Watch the frame rate on a phone.
- **Look and mix.** How bright the travelling flash is, the lamp in the lobby, volume, and whether each built-in sound file still exists.
- **The sonar.** Up to 720 small parts and 12 small lights on High, 150 and 3 on Low. Watch the frame rate when somebody claps.
- **Lettering.** Headlines are many thin `Path2D` lines. Check they are crisp on a phone, and that opening a menu does not stutter.
- **The blackboard.** It is a `SurfaceGui` with `LightInfluence` 1. The preview draws it, but only the engine lights it for real.
- **Feel.** Listener speed, bot difficulty and movement tolerance. The numbers are all in `src/shared/Config.luau`.
- **Frame rate on a phone.** Quality steps down by itself below about 40 fps, but nobody has measured it.
- **Real stores.** Purchases and leaderboards have only met simulated services.

## Tools

Tested with Node 24. No packages to install.

```
node tools/check.mjs            syntax, lint, Roblox API names, calls between modules
node tools/test.mjs [filter]    all tests, including full simulated rounds
node tools/build.mjs [--watch]  SoundHunter.rbxlx
node tools/preview.mjs          preview/index.html: every screen at three sizes, and the map in 3D
node tools/play/build.mjs       play/index.html: the real game against bots, playable in a browser (shorter rounds)
```

`web/` is the teaser page, with a hand-written WebGL2 corridor. Serve the folder over HTTP or open `web/index.html`.
`docs/ARCHITECTURE.md` describes every module and message. `docs/art-direction.md` is what the game is supposed to look like, and why.
The store pictures are game renders: the `art-` scenes in `tools/preview/scenes.mjs`. `web/` and `tools/keyart/` still show the first, neon look.
