# Sound Hunter

- Always follow `docs/art-direction.md` for anything a player can see or hear: black, colourless, lit only by sound. Interface colours, fonts and sizes come from `src/client/UI/Theme.luau`.
- `docs/ARCHITECTURE.md` holds the module and network contracts. Do not change remotes, DataStore keys or economy numbers without asking.
- After changing `src`: `node tools/check.mjs`, `node tools/test.mjs`, `node tools/build.mjs`. Look at `node tools/preview.mjs` output before judging a visual change.
