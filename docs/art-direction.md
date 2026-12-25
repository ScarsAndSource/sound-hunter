# Art direction: Lines

**The school is a blackboard. Sound is chalk. The dark is the eraser.**

You are kept behind in an abandoned school. Every noise draws a little of the building in chalk, and a second later it is
wiped off. The only thing in the building that is not chalk is the Listener. It is the teacher's red pen.

**Signature element: the chalk stroke.** Headlines are not set in a font. They are written, stroke by stroke, with the alphabet
in `src/client/UI/Alphabet.luau`. The same stroke draws rules, rings, gauges, buttons and the edges of the building. It is never
quite straight, its ends miss each other, and it has a dry streak down the middle. Everything else stays quiet so that it can be loud.

## Colour

All of it is in `src/shared/Palette.luau`. `src/client/UI/Theme.luau` gives the interface colours their jobs. No other file may
contain a raw colour for interface work.

| Token | RGB | Job |
| --- | --- | --- |
| Board | 25 34 30 | Surface behind every menu |
| Void | 17 19 18 | The dark in the world, after grading. Lines fade towards this, never towards pure black |
| Bone | 238 234 222 | White chalk: text, and anything you did |
| Ash | 150 160 152 | Secondary text |
| Soot | 58 70 63 | Rules and resting underlines |
| Paper | 233 224 200 | The school report, and nothing else |
| Hazard | 243 178 72 | Orange chalk: something in the building will make a noise |
| Gilt | 232 208 138 | Coins and the season pass |
| Listener | 233 52 43 | Red pen: the Listener, and the remark on your report. Never decoration |

Players are twelve sticks of coloured chalk: dusty, never neon. A Chladni figure repeats what the colour says.

## Type

- **Lettering**: our own capitals, for headlines, place numbers and announcements. 24 px and up.
- **Patrick Hand**: everything written on the board. Body 18, small 16, never under 14 px on a real screen.
- **Merriweather**: only what the school printed, which means the form headings on the report.

Nothing else. No monospace, no condensed grotesque.

## Shape

- No rounded panels, cards, pills, drop shadows or outer glow. A surface is a board or a sheet of paper.
- One stroke weight per size: a tenth of the letter height, never thinner than 1.6 px.
- Three kinds of button. *Primary* is a block rubbed with the side of the chalk, and a screen has at most one. *Word* is a word
  with a line under it. *Tab* is the same, and the chosen one keeps its line.

## World

- `LightingStyle` Realistic. No sky, no sun until the replay. Black is lifted to slate by `ColorCorrectionEffect`, evenly, so it gives nobody away.
- Edges are strokes: thin, slightly crooked, overshooting their corners. The strongest get a second line beside them.
- Bloom is nearly off. If a line glows, it is too bright.
- Rings on the floor are chalk dragged round in a circle: broken, not solid.
- The lobby is the detention room, with lines on the board and one lamp over the plate.
- When the lights come on for the replay, it is late afternoon and ordinary. That is the joke.

## Motion and sound

- Things are *written* in and *wiped* off. Nothing slides in for decoration, bounces or pulses.
- A noise shakes the chalk. The shake moves at 12 frames a second, like drawn animation, and stops.
- Interface sounds are one family: chalk tick, chalk press, eraser.
- `Settings.reducedFlash` and `GuiService.ReducedMotionEnabled` both cut shake to a quarter and skip the writing.

## Copy

Short, dry, slightly unkind: the voice of a school report. Plain words. It never explains a joke.

## Never

Neon, cyan on black, glitch text, scan lines, monospace captions, purple gradients, emoji, stock particles, a red that is not the Listener or
the pen, fake timers, or a purchase prompt nobody pressed for.
