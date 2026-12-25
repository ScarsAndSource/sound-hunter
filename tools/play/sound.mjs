// Plays what the simulated Sound objects are playing, with the recordings in assets/audio, placed around the listener.
// Sound groups become a mixer: each group's effects are built once, nested the way the game nests them.
const OWN = { Boot: 0.8, Claw: 1.6 }; // borrowed recordings, bent to fit
const TAKE = 1.25; // seconds between the takes in one file, as in Audio.luau
const level = (db) => 10 ** (Math.max(-80, db) / 20);

export function createSound(data, borrow) {
  const context = new (globalThis.AudioContext ?? globalThis.webkitAudioContext)();
  const master = context.createGain(); master.gain.value = 0.9;
  const limit = context.createDynamicsCompressor(); limit.threshold.value = -14; limit.ratio.value = 6;
  master.connect(limit).connect(context.destination);
  const buffers = {}, playing = new Map(), groups = new Map(), rooms = new Map();
  for (const [name, text] of Object.entries(data)) context.decodeAudioData(Uint8Array.from(atob(text), (c) => c.charCodeAt(0)).buffer).then((b) => (buffers[name] = b), () => {});
  const nameOf = (id) => id.replace("rbxassetid://", "");
  const bufferOf = (name) => buffers[borrow[name] ?? name];
  globalThis.simSoundLength = (s) => { const name = nameOf(s.p.SoundId), b = bufferOf(name); return b ? b.duration / (OWN[name] ?? 1) : 0; };
  const stop = (sound) => { const n = playing.get(sound); if (!n) return; playing.delete(sound); n.gain.gain.setTargetAtTime(0, context.currentTime, 0.02); n.source.stop(context.currentTime + 0.12); };
  const place = (s) => { const h = s.parent; if (h?.className === "Attachment") return h.get("WorldPosition"); if (h?.rc?.isPart) return h.get("Position"); return null; };

  // The tail of a room: noise that dies away, treble first. Little diffusion leaves it in separate slaps, as between two long walls.
  function tail(decay, density, diffusion) {
    const key = [decay, density, diffusion].map((v) => v.toFixed(1)).join();
    if (rooms.has(key)) return rooms.get(key);
    const rate = context.sampleRate, length = Math.ceil(Math.min(5, decay * 1.05) * rate), buffer = context.createBuffer(2, length, rate);
    const start = 0.004 + 0.012 * Math.min(1, decay / 4), beat = 0.041;
    for (let side = 0; side < 2; side++) {
      const out = buffer.getChannelData(side);
      let dull = 0;
      for (let i = Math.floor(start * rate); i < length; i++) {
        const t = i / rate, slap = Math.exp(-(((t % beat) / beat) * 9)) * 2.2;
        const grain = Math.random() < 0.15 + 0.85 * density ? Math.random() * 2 - 1 : 0;
        const bright = Math.exp(-t / decay * 2.2) * 0.75 + 0.06;
        dull += (grain - dull) * bright;
        out[i] = dull * Math.exp((-6.9 * t) / decay) * (diffusion + (1 - diffusion) * slap);
      }
    }
    rooms.set(key, buffer);
    return buffer;
  }
  const equal = (eq) => {
    const low = context.createBiquadFilter(), mid = context.createBiquadFilter(), high = context.createBiquadFilter();
    low.type = "lowshelf"; low.frequency.value = 400; mid.type = "peaking"; mid.frequency.value = 1300; mid.Q.value = 0.5; high.type = "highshelf"; high.frequency.value = 3200;
    low.connect(mid).connect(high);
    return { in: low, out: high, set() { low.gain.value = Math.max(-40, eq.p.LowGain); mid.gain.value = Math.max(-40, eq.p.MidGain); high.gain.value = Math.max(-40, eq.p.HighGain); } };
  };
  const EFFECTS = {
    EqualizerSoundEffect: equal,
    ReverbSoundEffect(effect) {
      const input = context.createGain(), out = context.createGain(), dry = context.createGain(), wet = context.createGain();
      let conv = null, shape = "";
      input.connect(dry).connect(out); wet.connect(out);
      return { in: input, out, set() {
        const p = effect.p, now = `${p.DecayTime.toFixed(1)},${p.Density.toFixed(1)},${p.Diffusion.toFixed(1)}`;
        dry.gain.value = level(p.DryLevel); wet.gain.value = level(p.WetLevel + 6);
        if (now !== shape) { shape = now; if (conv) { input.disconnect(conv); conv.disconnect(); } conv = context.createConvolver(); conv.buffer = tail(p.DecayTime, p.Density, p.Diffusion); input.connect(conv).connect(wet); }
      } };
    },
    TremoloSoundEffect(effect) {
      const gain = context.createGain(), wave = context.createOscillator(), depth = context.createGain();
      wave.connect(depth).connect(gain.gain); wave.start();
      return { in: gain, out: gain, set() { wave.frequency.value = effect.p.Frequency; depth.gain.value = effect.p.Depth / 2; gain.gain.value = 1 - effect.p.Depth / 2; } };
    },
  };
  // Pitch and distortion only dress up the engine's stock sounds. The recordings never go through them.
  function groupOf(instance) {
    if (instance?.className !== "SoundGroup") return master;
    let g = groups.get(instance);
    if (!g) {
      const input = context.createGain(), volume = context.createGain();
      const effects = instance.children.filter((c) => EFFECTS[c.className]).map((c) => EFFECTS[c.className](c));
      let at = input;
      for (const e of effects) { at.connect(e.in); at = e.out; }
      at.connect(volume);
      g = { input, volume, effects, parent: undefined };
      groups.set(instance, g);
    }
    const parent = instance.parent;
    if (g.parent !== parent) { g.volume.disconnect(); g.volume.connect(groupOf(parent)); g.parent = parent; }
    return g.input;
  }

  return {
    context, playing, groups,
    step(machine, camera) {
      const now = context.currentTime, c = camera.p.CFrame, l = context.listener;
      if (l.positionX) { l.positionX.value = c.x; l.positionY.value = c.y; l.positionZ.value = c.z; l.forwardX.value = -c.r02; l.forwardY.value = -c.r12; l.forwardZ.value = -c.r22; l.upX.value = c.r01; l.upY.value = c.r11; l.upZ.value = c.r21; } else { l.setPosition(c.x, c.y, c.z); l.setOrientation(-c.r02, -c.r12, -c.r22, c.r01, c.r11, c.r21); }
      for (const [instance, g] of groups) { groupOf(instance); g.volume.gain.value = instance.p.Volume; for (const e of g.effects) e.set(); }
      for (const [s] of playing) if (!machine.sounds.has(s)) stop(s);
      for (const s of machine.sounds) {
        let n = playing.get(s);
        const name = nameOf(s.p.SoundId), loud = Math.min(s.p.Volume, 3);
        if (!n || n.started !== s.startedAt || n.name !== name) {
          stop(s);
          const buffer = bufferOf(name); if (!buffer) continue;
          const source = context.createBufferSource(), gain = context.createGain(), at = place(s), out = groupOf(s.p.SoundGroup);
          source.buffer = buffer; source.loop = s.p.Looped; gain.gain.value = 0;
          const eq = s.children.find((child) => child.className === "EqualizerSoundEffect"), filter = eq && equal(eq);
          if (filter) { filter.set(); source.connect(filter.in); filter.out.connect(gain); } else source.connect(gain);
          n = { source, gain, name, started: s.startedAt };
          if (at) { const pan = context.createPanner(); pan.panningModel = "HRTF"; pan.distanceModel = "inverse"; pan.refDistance = Math.max(4, s.p.RollOffMinDistance); pan.maxDistance = Math.max(20, s.p.RollOffMaxDistance); pan.rolloffFactor = 0.9; pan.positionX.value = at.x; pan.positionY.value = at.y; pan.positionZ.value = at.z; gain.connect(pan).connect(out); n.pan = pan; } else gain.connect(out);
          source.start(0, s.p.Looped ? 0 : Math.floor(s.p.TimePosition / TAKE + 0.02) * TAKE); playing.set(s, n);
          gain.gain.setValueAtTime(s.p.Looped ? 0 : loud, now);
        }
        n.source.playbackRate.value = Math.min(4, Math.max(0.1, s.p.PlaybackSpeed * (OWN[name] ?? 1)));
        n.gain.gain.setTargetAtTime(loud, now, 0.03);
      }
    },
  };
}
