# Art direction: Heard, not seen

**It is completely dark. You see the way a bat does, or Daredevil: only where a sound lands, and only while it does.**

A step sends out a front that travels. It flashes on the floor, the lockers, a doorframe, somebody's back, and the dark closes behind
it. You are always looking at something that has already stopped being true. The Listener is the one red thing in the building.

**Signature: the travelling flash.** The same front crosses the school when you step, crosses the lobby every few seconds, passes
through the headlines, and carries a new menu page in from wherever you pressed. If something moves on screen, a sound moved it.

## Colour: there is none

`src/shared/Palette.luau` holds every value, `src/client/UI/Theme.luau` gives the interface ones their jobs.

| Token | Job |
| --- | --- |
| Void, Board | Black, and a black you can put writing on |
| Wave | Any sound, whoever made it: cold white |
| Bone, Ash, Soot | Text, quiet text, lines |
| Listener | Red. The Listener, being near it, and being killed by it. Nothing else, ever |

A player's hue is a muted tint. It is strong enough to read only on the marks that say who somebody was: footprints, the diamond on the chest,
names, sigils. That is a rule of the game (Mimic, decoys), not decoration.

## The world

- `World/Sonar` casts rays from the noise. Where one lands, a short dash lies on the surface across the way the sound was going, lit when the
  front gets there. Walls stop it. A few small lights run out on the same front and die against what stops them.
- **The Listener** is a schoolmaster in a frock coat with nobody much in it, holding up a gramophone horn where his head was. The horn says what it is doing: a bud
  when it listens, a snap when it clicks, wide open when it screams or bends over you. Teeth and the cochlea in its throat only show once it opens.
- Each of its steps is one held picture. It never walks on the spot, and nothing about it slides.
- Edges (`Echo`) are the second reading: hair-thin, dimmer than the surfaces.
- `Ramp` is the life of anything lit: a hard flash, a drop to a third, a long time going out.
- The front travels at `Config.Echo.WaveSpeed`, slow enough to watch it come.
- People are black shapes with a lit rim, for about a second. The Listener is seen only as each foot lands: never moving, always nearer.
- And never all of it. A sound lights the part that made it: shins, a hand on the lockers, the horn turning. The whole figure is for when it runs at you.
- The lobby is the detention room under one failing lamp. The replay looks like what a security camera would have kept.

- People are pupils: a blazer bought to be grown into, a badge, a shoe. Their weight moves over the foot that is down. Every colour has its own head of hair
  (`Rig.Heads`), so you know somebody by their outline before their hue. A disguise wears the hair too.
- Stand still with the Listener near and you put both hands over your mouth.
- Every surface answers in its own way. Glass glitters, water ripples, metal rings on, curtains and coats swallow the light.
- The walls have writing on them that only a sound shows. It is never explained and never pointed out. The answer is in `docs/what-happened.md`.
- Twice a round it rains. One stroke of lightning, then the building in lines while the drops land on it, then the dark again.

## Fear

`UI/Dread`: sight narrows as the Listener nears and gives on each heartbeat; a scream leaves an after-image; when it takes you, it takes the
screen. It repeats only what the player can already hear, so it is never an advantage or a cheat. The middle of the screen always stays clear.

## Sound

- A room is a voice. You should know the gym from a corridor with your eyes shut, and a sound round a corner comes through the door.
- **Silence is the loudest thing we have.** When the Listener stops, everything stops: the building, the drone, your heart.
- Clicking means it is looking. Silence means it has heard. Breath means it is behind the door. These never lie.
- It hums while it is at ease, and over whoever it has taken. A tune that breaks off in the middle means it has heard something. The tune never ends properly either.
- It claps back. Only after a silence, and only sometimes.
- The game may lie once a round: two soft steps behind you. Only ever in the ears. The light does not lie.
- No sound twice in a row the same. A scream is a peak and stays rare.

The side of the screen it was last heard on glows red, and when it stands over you the screen says DO NOT MOVE. It is allowed to be frightening. It is not
allowed to be unfair: nobody is taken without having been given a chance to stand still.

**The worst things it does are harmless.** Lightning shows it at the end of your corridor, already looking at you, for less than a second. It waits by a door on the
ceiling, and the only warning is dust. At a cupboard it crouches until the horn is level with your eyes. It lets you go, takes three steps, and turns its head. Each of
these tells you exactly where it is, and none of them may ever kill. The horn grows with everyone it takes, and its voice drops.

It ends in one of four ways, chosen by how it found you: the mouth, hands from behind, dragged off while running, or, if you moved while it stood over you, it simply lowers its head.

In a cupboard you see with your own eyes, through slats. The middle stays open: hiding is for watching it stand there, not for being spared the sight.

**Gentle mode** takes out the teeth, the screams, the false footsteps and the guessing: it is always drawn whole. **Captions** put sounds and their direction into words.

## Interface

- While the Listener is close the clock and the furniture leave the screen.
- Headlines are scratched, with the strokes in `UI/Alphabet`, 24 px and up. Everything else is Titillium Web SemiBold, never under 14 real px.
- Flat black, thin rules, wide space. No cards, pills, shadows, gradients as decoration, emoji or icons in colour.
- *Primary* buttons are a white block and a screen has at most one. *Word* and *Tab* have a line underneath.
- Touch targets at least 44 px, clear of the thumbstick and Roblox's own buttons.

## Motion

- Arrive by the front, leave by the dark. Nothing bounces, slides or pulses for its own sake.
- `Settings.reducedFlash` and the device's reduced motion turn flashes down, stop the lamp flickering, and replace the bite with a fade.

## Copy

Short, dry, slightly unkind. Never explains a joke, never says "scary".

## Never

Outlines in player colours, neon, warm light in the dark, blood, stock jump-scare faces, a second use of red, or a sound the player could not
have heard shown as if they could.
