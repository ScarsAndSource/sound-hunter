# Audio

Twenty-five original sounds, all made by `tools/audio/synth.py` (numpy, encoded with ffmpeg). No samples, no third-party material.
44.1 kHz mono OGG. The game runs without them, on sounds built into Roblox; uploading these replaces those.

| File | Seconds | What it is |
| --- | --- | --- |
| `drone` | 20, loops | The empty building: mains, air, something settling |
| `heartbeat` | 0.5 | One beat. Final silence |
| `clap` | 0.4 | The player's scan |
| `step_tile`, `step_carpet`, `step_metal`, `step_glass`, `step_water`, `step_wood` | 0.2 to 0.9 | One footfall on each floor. Concrete uses tile |
| `bottle` | 1.2 | A thrown bottle breaking |
| `scream` | 2.7 | The Listener waking, or catching somebody |
| `snore` | 3.4 | The Listener asleep |
| `breath` | 2.9 | The Listener close by |
| `bell`, `piano`, `cymbal`, `drum` | 1.1 to 3.7 | Hazards |
| `hum` | 4, loops | A pickup waiting |
| `strike` | 0.4 | Melee swing and hit |
| `elim` | 2.1 | Somebody is out |
| `flare` | 2.6 | Flare horn |
| `ui_tick`, `ui_confirm` | 0.05, 0.5 | Interface |
| `sting_win`, `sting_lose` | 3.9, 3.0 | End of a round |

## Levels

The loudest 400 ms of the longer sounds sits at about -14 LUFS, and true peaks stay below -1 dBTP. Very short sounds (claps, steps) reach
the peak limit first and measure lower. The interface sounds, carpet, `hum`, `drone` and `breath` are quieter on purpose.
`python tools/audio/synth.py --check` measures the files again.

## Putting them in the game

1. Open the [Creator Hub](https://create.roblox.com/dashboard/creations), choose **Development Items**, then **Audio**, and upload the `.ogg` files.
   Upload as the same user or group that owns the experience. Roblox checks each file, and limits how many you can upload in a month.
2. If the experience belongs to somebody else, open each sound's **Permissions** and add the experience.
3. Copy each asset id into the table `Audio.Uploaded` in `src/client/Controllers/Audio.luau`. The keys are the file names without `.ogg`:

   ```lua
   Audio.Uploaded = {
   	drone = 1234567890, heartbeat = 1234567891,
   ```

   Leave an entry at `0` to keep the built-in sound.

## Changing a sound

Edit its function in `synth.py`, then run `python tools/audio/synth.py clap` (any names; none means all). Unchanged code gives the same file.
