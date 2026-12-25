// Deterministic stills made with the site's own shaders. ?only=name shows one, ?save posts them all to server.mjs.
(async function () {
  "use strict";
  const canvas = document.getElementById("c"), out = document.getElementById("out"), say = document.getElementById("say"), query = new URLSearchParams(location.search);
  const CYAN = [0.24, 0.96, 1], MINT = [0.345, 1, 0.7], VIOLET = [.62, .43, 1], RED = [1, 0.15, 0.22], BONE = [0.93, 0.9, 0.84];
  // Same grains every time
  let seed = 7; Math.random = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
  const engine = new SH.Engine(canvas, { keep: true, bodies: 3 });
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  while (!engine.prepare()) await wait(5);
  while (!engine.has(...Object.keys(engine.p))) {
    const bad = Object.entries(engine.p).find(([, p]) => p.failed);
    if (bad) { say.textContent = "shader failed: " + bad[0]; return; }
    await wait(30);
  }
  const OFF = [0, -999, 0, 0], NIL = [0, 0, 0, 0];
  const ring = (x, y, z, age, c, radius, gain) => ({ x, y, z, age, c, radius, gain });
  const three = (list, fill) => [0, 1, 2].flatMap((i) => list[i] || fill);
  const hall = (o) => Object.assign({ yaw: 0, pitch: 0, focal: 1.4, cam: [0, 5.2, 0], listener: OFF, reach: 0, glowL: [...RED, 0], rings: [], line: 2, grain: 5.5, glow: .7 }, o,
    { bodies: three(o.bodies || [], OFF), poses: three(o.poses || [], NIL), glowB: three(o.glowB || [], NIL) });

  const word = document.getElementById("word");
  function wordmark(c, x, y, width, lines, tall, kick) {
    word.dataset.lines = lines; const s = word.slit || (word.slit = new SH.Slit(word));
    s.wave = 2.2; s.layout(); s.kickV = kick; s.shown = true; s.draw(0, true);
    const pad = s.em * .16 * s.dpr, k = width / (s.canvas.width - pad * 2);
    c.shadowColor = "#000"; c.shadowBlur = 34; for (let i = 0; i < 2; i++) c.drawImage(s.canvas, x - pad * k, y, s.canvas.width * k, s.canvas.height * k * tall);
    return s.canvas.height * k * tall;
  }

  const shots = {
    "icon": { size: [512, 512], zoom: 2, hall: hall({
      cam: [0, 8.35, 0], pitch: .06, focal: 1.3, listener: [0, 5.75, 0, .2], reach: 0, glowL: [...RED, .98],
      bodies: [[0, 2.25, Math.PI, 0]], poses: [[0, 0, -2.62, 0]], ink: 5, glowB: [[...CYAN, .98]],
      rings: [ring(0, 9, 6, .2, RED, 60, .22)], line: 7, grain: 7, glow: .9 }) },
    "thumb-back-to-back": { size: [1920, 1080], hall: hall({
      cam: [-.6, 2.7, 0], pitch: .09, yaw: .02, focal: 1.32,
      bodies: [[-1.55, 7.6, Math.PI / 2 + .12, .75], [1.35, 7.8, -Math.PI / 2 - .1, -.75], [2.2, 40, .3, .5]], poses: [[.3, 1.5, .12, .1], [1.5, .3, .12, .1], NIL], glowB: [[...CYAN, .97], [...MINT, .97], [...VIOLET, 0]],
      rings: [ring(-5.5, 0, 9, .1, CYAN, 48, .85), ring(6.5, 0, 9, .1, MINT, 48, .85), ring(0, 0, 10, .42, CYAN, 90, .3)], line: 2.4, glow: .8 }) },
    "thumb-listener": { size: [1920, 1080], hall: hall({
      cam: [1.1, 3.1, 14], pitch: .14, yaw: -.07, focal: 1.5, listener: [-.5, 28.4, 0, 1.1], reach: .15, glowL: [...RED, .98],
      bodies: [[2.9, 19.6, Math.PI - .2, 1.2]], poses: [[.4, .2, .55, .25]], glowB: [[...CYAN, .8]],
      rings: [ring(0, 0, 28, .3, RED, 75, .8), ring(2.9, 0, 19, .07, CYAN, 9, .35)], line: 2.4, glow: .8,
      prints: new Float32Array([.1, 27, 0, .9, -1.1, 32, 0, .7, 0, 37, 0, .5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]) }) },
    "thumb-wordmark": { size: [1920, 1080], async paint(c, W, H) {
      canvas.width = W; canvas.height = H; seed = 7; engine.clear();
      const mode = [2, 5], view = { mode, proj: SH.plateMatrix(W / H, { tilt: .98, spin: .62, focal: 3.1, distance: 3.2, x: .02, y: -.03 }), count: 220000 };
      engine.sandInit(view.count);
      for (let i = 0; i < 320; i++) engine.sandStep({ mode, dt: .02, drive: i > 312 ? 2.4 : 1 });
      engine.plate({ ...view, dt: .016, drive: 1.6, tint: CYAN, size: 6.5, lift: .55, alpha: .8 }, [0, 0, W, H]);
      c.drawImage(canvas, 0, 0);
      wordmark(c, 90, 372, 1740, "SOUND|HUNTER", 1, .4);
    } },
  };

  async function draw(name) {
    const s = shots[name], z = s.zoom || 1, [w, h] = s.size;
    out.width = w; out.height = h;
    const c = out.getContext("2d"); c.imageSmoothingQuality = "high"; c.fillStyle = "#000"; c.fillRect(0, 0, w, h);
    if (s.paint) await s.paint(c, w, h);
    else {
      canvas.width = w * z; canvas.height = h * z; engine.clear();
      engine.corridor(s.hall, [0, 0, w * z, h * z], 1.35);
      c.drawImage(canvas, 0, 0, w, h);
    }
    say.textContent = name;
  }
  async function saveAll() {
    for (const name in shots) {
      await draw(name);
      const blob = await new Promise((r) => out.toBlob(r, "image/png"));
      const reply = await fetch("/save?name=" + name + ".png", { method: "POST", body: blob });
      if (!reply.ok) { say.textContent = "not saved: " + name; return; }
    }
    say.textContent = "saved";
  }
  function small() { for (const s of [150, 64]) { const k = document.createElement("canvas"); k.width = k.height = s; const c = k.getContext("2d"); c.imageSmoothingQuality = "high"; c.drawImage(out, 0, 0, s, s); document.getElementById("small").appendChild(k); } }
  document.getElementById("save").addEventListener("click", saveAll);
  const save = async (name) => { await draw(name); await fetch("/save?name=" + name + ".png", { method: "POST", body: await new Promise((r) => out.toBlob(r, "image/png")) }); };
  window.KEY = { save, engine, shots, draw, saveAll, ring, hall };
  if (query.has("save")) await saveAll(); else { await draw(query.get("only") || "icon"); if (out.width === 512) small(); }
})();
