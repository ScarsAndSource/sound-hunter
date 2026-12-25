// Everything you hear is synthesised here. Silent until the visitor turns it on.
(function (root) {
  "use strict";
  const SH = (root.SH = root.SH || {});
  let ctx, out, wet, white, drone, plate;
  const A = { on: false };

  function boot() {
    ctx = new (root.AudioContext || root.webkitAudioContext)();
    const squash = ctx.createDynamicsCompressor();
    squash.threshold.value = -14; squash.ratio.value = 6; squash.attack.value = .002;
    out = ctx.createGain(); out.gain.value = 0; out.connect(squash); squash.connect(ctx.destination);
    white = ctx.createBuffer(1, ctx.sampleRate * 2, ctx.sampleRate);
    const d = white.getChannelData(0); for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    // A long hard room: early slaps off lockers, then a dull tail
    const n = ctx.sampleRate * 1.7, ir = ctx.createBuffer(2, n, ctx.sampleRate);
    for (let ch = 0; ch < 2; ch++) {
      const b = ir.getChannelData(ch); let lp = 0;
      for (let i = 0; i < n; i++) { const t = i / ctx.sampleRate; lp += (Math.random() * 2 - 1 - lp) * (.5 * Math.exp(-t * 2.4) + .04); b[i] = lp * Math.exp(-t * 4.6) * .5; }
      [.011, .019, .031, .043, .067].forEach((t, i) => { b[Math.floor((t + ch * .0023) * ctx.sampleRate)] += .5 / (i + 1); });
    }
    wet = ctx.createConvolver(); wet.buffer = ir; const g = ctx.createGain(); g.gain.value = .5; wet.connect(g); g.connect(out);
  }
  const now = () => ctx.currentTime + .004;
  function bus(gain, pan, send) {
    const g = ctx.createGain(), p = ctx.createStereoPanner(), s = ctx.createGain();
    g.gain.value = gain; p.pan.value = Math.max(-1, Math.min(1, pan || 0)); s.gain.value = send === undefined ? .5 : send;
    g.connect(p); p.connect(out); p.connect(s); s.connect(wet);
    return g;
  }
  function env(g, t, a, peak, d) { g.gain.setValueAtTime(0.0001, t); g.gain.linearRampToValueAtTime(peak, t + a); g.gain.exponentialRampToValueAtTime(.0001, t + a + d); }
  function burst(to, t, type, f, q, peak, attack, decay, f2) {
    const s = ctx.createBufferSource(), b = ctx.createBiquadFilter(), g = ctx.createGain();
    s.buffer = white; s.loop = true; b.type = type; b.Q.value = q; b.frequency.setValueAtTime(f, t); if (f2) b.frequency.exponentialRampToValueAtTime(f2, t + attack + decay);
    env(g, t, attack, peak, decay); s.connect(b); b.connect(g); g.connect(to); s.start(t, Math.random() * 1.9); s.stop(t + attack + decay + .05);
  }
  function tone(to, t, type, f, peak, attack, decay, f2) {
    const o = ctx.createOscillator(), g = ctx.createGain(); o.type = type; o.frequency.setValueAtTime(f, t); if (f2) o.frequency.exponentialRampToValueAtTime(f2, t + attack + decay);
    env(g, t, attack, peak, decay); o.connect(g); g.connect(to); o.start(t); o.stop(t + attack + decay + .05);
  }
  const modes = (to, t, f, ratios, peak, decay) => ratios.forEach((r, i) => tone(to, t, "sine", f * r * (1 + (Math.random() - .5) * .01), peak / (1 + i * .7), .001, decay / (1 + i * .5)));

  const steps = {
    Carpet(b, t) { burst(b, t, "lowpass", 420, .5, .5, .012, .09); tone(b, t, "sine", 85, .3, .006, .07, 55); },
    Wood(b, t) { modes(b, t, 128, [1, 2.3, 3.9], .5, .13); burst(b, t, "bandpass", 700, 1, .35, .002, .05); if (Math.random() > .6) tone(b, t + .06, "sawtooth", 210, .03, .03, .12, 260); },
    Tile(b, t) { burst(b, t, "bandpass", 1900, 1.2, .5, .001, .035); tone(b, t, "sine", 170, .4, .001, .05, 90); burst(b, t + .045, "bandpass", 2600, 1, .22, .002, .03); },
    Concrete(b, t) { burst(b, t, "lowpass", 1300, .7, .6, .001, .06); tone(b, t, "sine", 110, .45, .001, .06, 70); burst(b, t + .03, "highpass", 3800, .5, .08, .01, .07); },
    Water(b, t) { burst(b, t, "bandpass", 900, .8, .6, .008, .2, 2600); for (let i = 0; i < 5; i++) { const f = 500 + Math.random() * 1400; tone(b, t + .04 + Math.random() * .22, "sine", f, .12, .004, .05, f * 1.7); } },
    Metal(b, t) { modes(b, t, 196, [1, 2.76, 4.07, 5.4, 8.93, 11.2], .5, .7); burst(b, t, "bandpass", 3200, 2, .3, .001, .03); },
    Glass(b, t) { burst(b, t, "highpass", 2800, .7, .5, .001, .12); for (let i = 0; i < 11; i++) tone(b, t + Math.random() * Math.random() * .3, "sine", 2100 + Math.random() * 6500, .16, .001, .03 + Math.random() * .1); },
  };

  A.set = async function (on) {
    if (on && !ctx) boot();
    if (!ctx) return;
    A.on = on;
    if (on) await ctx.resume();
    out.gain.cancelScheduledValues(ctx.currentTime); out.gain.setTargetAtTime(on ? .8 : 0, ctx.currentTime, .08);
    if (on && !drone) {
      const g = ctx.createGain(); g.gain.value = .05; g.connect(out);
      [41.2, 41.5, 61.9, 82.9].forEach((f, i) => { const o = ctx.createOscillator(), a = ctx.createGain(); o.type = i > 1 ? "sine" : "triangle"; o.frequency.value = f; a.gain.value = 1 / (i + 1); o.connect(a); a.connect(g); o.start(); });
      const s = ctx.createBufferSource(), f = ctx.createBiquadFilter(), a = ctx.createGain(); s.buffer = white; s.loop = true; f.type = "bandpass"; f.frequency.value = 220; f.Q.value = 6; a.gain.value = .25; s.connect(f); f.connect(a); a.connect(g); s.start();
      drone = g;
    }
  };
  A.pause = (hidden) => { if (ctx && A.on) hidden ? ctx.suspend() : ctx.resume(); };
  A.step = (surface, gain, pan) => { if (A.on) steps[surface || "Tile"](bus((gain === undefined ? 1 : gain) * .7, pan), now()); };
  A.scuff = (pan) => { if (A.on) burst(bus(.1, pan), now(), "bandpass", 1400, .8, .5, .02, .08); };
  A.clap = (pan) => { if (!A.on) return; const b = bus(1, pan, .9), t = now(); [0, .007, .013].forEach((d, i) => burst(b, t + d, "bandpass", 1150 + i * 260, 1.1, .9, .001, i === 2 ? .09 : .012)); };
  A.bottle = (pan) => { if (!A.on) return; const b = bus(.8, pan, .9), t = now(); burst(b, t, "highpass", 1800, .7, .9, .001, .16); for (let i = 0; i < 18; i++) tone(b, t + Math.random() * Math.random() * .5, "sine", 1700 + Math.random() * 6500, .2, .001, .05 + Math.random() * .16); };
  A.heart = (gain) => { if (!A.on) return; const b = bus(gain === undefined ? 1 : gain, 0, .15), t = now(); tone(b, t, "sine", 74, .9, .008, .13, 38); tone(b, t + .19, "sine", 62, .6, .008, .15, 34); };
  A.stride = (gain, pan) => { if (!A.on) return; const b = bus(gain, pan, .8), t = now(); tone(b, t, "sine", 58, 1, .004, .28, 30); burst(b, t, "lowpass", 380, 1, .8, .002, .12); burst(b, t + .1, "bandpass", 2300, 7, .12, .05, .22, 1500); };
  A.snore = () => { if (!A.on) return; const b = bus(.3, 0, .9), t = now(); burst(b, t, "bandpass", 140, 3, 1, .8, .7, 95); };
  A.scream = () => {
    if (!A.on) return; const b = bus(.5, 0, .9), t = now();
    [311, 329, 466, 698].forEach((f, i) => { const o = ctx.createOscillator(), g = ctx.createGain(), l = ctx.createOscillator(), lg = ctx.createGain(); o.type = "sawtooth"; o.frequency.setValueAtTime(f * .7, t); o.frequency.exponentialRampToValueAtTime(f * 2.1, t + .16); o.frequency.exponentialRampToValueAtTime(f * .8, t + 1.3); l.frequency.value = 31 + i * 9; lg.gain.value = f * .22; l.connect(lg); lg.connect(o.frequency); env(g, t, .05, .3, 1.3); o.connect(g); g.connect(b); o.start(t); l.start(t); o.stop(t + 1.5); l.stop(t + 1.5); });
    burst(b, t, "bandpass", 1700, 2, .8, .04, 1.2, 700);
  };
  A.hum = (item) => { if (!A.on) return; const b = bus(.16, .3, .7), t = now(); const f = [196, 147, 262, 233][item] || 196; tone(b, t, "sine", f, 1, .15, 1.1); tone(b, t, "sine", f * 1.007, .8, .2, 1.2); };
  // The plate sings at the pitch of its figure: frequency goes with n² + m²
  A.plate = (n, m, level) => {
    if (!A.on) { if (plate) plate.g.gain.setTargetAtTime(0, ctx.currentTime, .05); return; }
    if (!plate) { if (level < .01) return; const o = ctx.createOscillator(), p = ctx.createOscillator(), g = ctx.createGain(), pg = ctx.createGain(); g.gain.value = 0; pg.gain.value = .22; o.connect(g); p.connect(pg); pg.connect(g); g.connect(out); g.connect(wet); o.start(); p.start(); plate = { o, p, g }; }
    const f = 62 + 13.5 * (n * n + m * m);
    plate.o.frequency.setTargetAtTime(f, ctx.currentTime, .03); plate.p.frequency.setTargetAtTime(f * 2.76, ctx.currentTime, .03); plate.g.gain.setTargetAtTime(Math.min(.09, level * .12), ctx.currentTime, .08);
  };
  SH.audio = A;
})(window);
