(function () {
  "use strict";
  // Fill this in once the experience is public, and the last section shows a link to it.
  const PLAY_URL = "";

  const SH = window.SH, audio = SH.audio, $ = (id) => document.getElementById(id);
  const clamp = (v, a, b) => Math.max(a, Math.min(b, v)), mix = (a, b, t) => a + (b - a) * t;
  const CYAN = [.24, .96, 1], MINT = [.345, 1, .7], VIOLET = [.62, .43, 1], RED = [1, .15, .22], PLAIN = [.77, .81, .8];
  const WAVE = 95;

  const motion = matchMedia("(prefers-reduced-motion: reduce)");
  const setCalm = () => { SH.calm = motion.matches; document.documentElement.classList.toggle("still", SH.calm); };
  setCalm(); motion.addEventListener("change", setCalm);

  // ---- Data, from src/shared/Config, Items and Palette
  const ACTIONS = [
    { name: "Stand still", r: 0, text: "Free. You also learn nothing." },
    { name: "Crouch", r: 7, text: "Six studs a second. Bring patience." },
    { name: "Walk", r: 24, text: "Fine, if the rooms either side are empty." },
    { name: "Sprint", r: 48, text: "Fast, and extremely public." },
    { name: "Throw a bottle", r: 55, text: "Loud where it lands, not where you are." },
    { name: "Clap", r: 75, text: "Shows you anyone moving nearby. Shows them you." },
  ];
  const FLOORS = [["Carpet", .45], ["Wood", .95], ["Tile", 1], ["Concrete", 1], ["Water", 1.35], ["Metal", 1.6], ["Glass", 2.6]];
  const ITEMS = [
    { name: "Decoy Radio", lines: "DECOY|RADIO", text: "Plays footsteps that are not yours.", n: "14", unit: "steps, then it runs out" },
    { name: "Soft Boots", lines: "SOFT|BOOTS", text: "You make no sound at all. Glass included.", n: "15", unit: "seconds" },
    { name: "Flare Horn", lines: "FLARE|HORN", text: "Everyone sees the whole map. And you.", n: "3.5", unit: "seconds" },
    { name: "Mimic", lines: "MIMIC", text: "Your next sound wears someone else’s colour.", n: "1", unit: "sound" },
  ];
  const SIGILS = [["Cyan", 61, 245, 255, 1, 2], ["Mint", 88, 255, 178, 1, 3], ["Violet", 158, 110, 255, 2, 3], ["Azure", 52, 138, 255, 1, 4], ["Orchid", 255, 120, 240, 2, 5], ["Frost", 222, 244, 255, 3, 4], ["Lime", 186, 255, 74, 1, 5], ["Indigo", 92, 84, 255, 3, 5], ["Lagoon", 0, 196, 178, 2, 4], ["Iris", 196, 168, 255, 4, 5], ["Fern", 58, 224, 92, 1, 6], ["Glacier", 140, 206, 255, 3, 6]]
    .map(([name, r, g, b, n, m]) => ({ name, rgb: [r / 255, g / 255, b / 255], css: `rgb(${r},${g},${b})`, n, m }));

  // ---- Renderer
  let canvas = $("gl"), engine;
  const phone = matchMedia("(pointer: coarse)").matches || innerWidth < 760;
  function startEngine() {
    try {
      if (/[?&]flat\b/.test(location.search)) throw 0;
      engine = new SH.Engine(canvas, { bodies: 2, level: phone ? 2 : 3 });
    } catch (e) {
      const fresh = canvas.cloneNode(); canvas.replaceWith(fresh); canvas = fresh;
      engine = new SH.Flat(canvas);
    }
  }
  startEngine();
  canvas.addEventListener("webglcontextlost", (e) => { e.preventDefault(); engine = null; });
  canvas.addEventListener("webglcontextrestored", startEngine);

  const slits = Array.from(document.querySelectorAll("[data-slit]"), (el) => (el.slit = new SH.Slit(el)));
  let W = 0, H = 0, dpr = 1, meterHeard = 0;
  const trace = $("trace"), tctx = trace.getContext("2d");
  const plans = [];
  function resize() {
    W = document.documentElement.clientWidth; H = innerHeight;
    dpr = Math.min(devicePixelRatio || 1, 1.5);
    canvas.width = Math.round(W * dpr); canvas.height = Math.round(canvas.clientHeight * dpr);
    trace.width = Math.round(W * dpr); trace.height = Math.round(46 * dpr);
    slits.forEach((s) => s.layout()); plans.forEach((p) => p.resize()); pulse.width = pulse.clientWidth * dpr; pulse.height = pulse.clientHeight * dpr;
    floorBands();
  }
  let lastW = 0, resizeTimer;
  addEventListener("resize", () => { if (innerWidth === lastW && phone) return; lastW = innerWidth; clearTimeout(resizeTimer); resizeTimer = setTimeout(resize, 120); });

  // ---- Making noise. Everything loud on this page goes through here.
  const pageNoise = { total: 0, loudest: 0, name: "" };
  let loud = 0;
  function noise(radius, name, mine) {
    loud = Math.max(loud, radius / 75);
    slits.forEach((s) => s.shown && s.kick(Math.pow(radius / 75, 1.4) * .75));
    if (mine === false) return;
    meterHeard = radius; $("m-you").textContent = "you " + Math.round(radius);
    pageNoise.total++;
    if (radius > pageNoise.loudest) { pageNoise.loudest = radius; pageNoise.name = name; }
    $("page-noise").textContent = `You made ${pageNoise.total} noises. The worst was ${/^[aeiou]/.test(pageNoise.name) ? "an" : "a"} ${pageNoise.name}, heard from ${Math.round(pageNoise.loudest)} studs`;
  }

  // ---- The hall
  const hall = {
    rings: [], cam: [0, 5.2, 0], z: 0, vel: 0, foot: 1, walked: 0, lastStep: 0, yaw: 0, pitch: 0, aimYaw: 0, aimPitch: 0, kick: 0,
    it: { x: 0, z: 128, phase: 0, phaseTo: 0, zTo: 128, glow: 0, reach: 0, interest: 0, next: 0, quiet: 0, foot: 1, awake: false },
    bodies: [{ x: -2.4, z: 33, yaw: .4, glow: 0, c: MINT, due: -1, away: 0 }, { x: 3.4, z: 70, yaw: -.6, glow: 0, c: VIOLET, due: -1, away: 0 }],
    prints: new Float32Array(32), printAt: 0, caughtAt: -1, idle: 0, ready: false,
  };
  const ring = (x, y, z, c, radius, gain, delay) => { hall.rings.push({ x, y, z, c, radius, gain: gain || 1, age: -(delay || 0) }); if (hall.rings.length > SH.MAX_RINGS) hall.rings.shift(); };
  const footY = .1;
  const focal = () => (W > H ? 1.18 : .82);

  function lookRay(cx, cy) {
    const f = focal(), h = canvas.clientHeight, x = (cx * 2 - W) / h, y = -(cy * 2 - h) / h, R = SH.rotation(hall.yaw, hall.pitch, 0);
    const d = [0, 1, 2].map((i) => R[i] * x + R[3 + i] * y + R[6 + i] * f), l = Math.hypot(...d);
    return d.map((v) => v / l);
  }
  // Where a press lands: the hall is a box, so plain arithmetic will do.
  function lookAt(cx, cy) {
    const d = lookRay(cx, cy), c = hall.cam; let t = 150 - c[2];
    if (d[1] < 0) t = Math.min(t, -c[1] / d[1]); if (d[1] > 0) t = Math.min(t, (11 - c[1]) / d[1]);
    if (d[0] < 0) t = Math.min(t, (-5.2 - c[0]) / d[0]); if (d[0] > 0) t = Math.min(t, (7 - c[0]) / d[0]);
    t = clamp(t * .985, 1, 70);
    return c.map((v, i) => v + d[i] * t);
  }
  let lastClap = -9;
  function clap(cx, cy) {
    if (clock - lastClap < .28) return; lastClap = clock;
    const p = lookAt(cx === undefined ? W / 2 : cx, cy === undefined ? H * .62 : cy);
    ring(p[0], p[1], p[2], CYAN, 75);
    hall.kick = Math.max(hall.kick, .5); hall.idle = 0;
    audio.clap((cx || W / 2) / W * 2 - 1); noise(75, "clap");
    provoke(75); $("hint").classList.add("done");
    for (const b of hall.bodies) { const d = Math.hypot(b.x - p[0], b.z - p[2]); if (d < 62) b.due = clock + (SH.calm ? .5 : d / WAVE); }
  }
  function provoke(radius) { const it = hall.it; it.interest = Math.min(1.3, it.interest + radius / 75 * .55); it.quiet = 0; }

  function footstep(speed) {
    const kind = speed < 9 ? 0 : speed < 30 ? 1 : 2, r = [7, 24, 48][kind];
    hall.foot *= -1; hall.lastStep = clock; hall.idle = 0;
    ring(hall.foot * .7, footY, hall.cam[2] + 1.2, CYAN, r, kind ? 1 : .8);
    audio.step("Tile", [.25, .6, 1][kind], hall.foot * .15); noise(r, ["creeping step", "walking step", "running step"][kind]);
    if (kind) provoke(r * .55);
  }

  function itSteps(toZ, gain) {
    const it = hall.it; it.foot *= -1; it.zTo = toZ; it.phaseTo = it.foot * 1.45; it.stepping = true; it.glow = Math.max(it.glow, .25);
    it.land = clock + (SH.calm ? 0 : .2); it.gain = gain;
  }
  function itLands() {
    const it = hall.it, d = Math.abs(it.zTo - hall.cam[2]), near = clamp(1.3 - d / 110, .15, 1);
    it.land = 0; it.glow = 1;
    ring(it.x + it.foot * .6, footY, it.zTo, RED, 42, .8);
    const i = hall.printAt++ % 8; hall.prints.set([it.x + it.foot * .62, it.zTo - .7, 0, 1], i * 4);
    audio.stride(near, 0); noise(42 * near, "", false); hall.kick = Math.max(hall.kick, near * near * .35);
  }

  function caught() {
    hall.caughtAt = clock; hall.it.reach = 1; hall.it.glow = 1.2; hall.kick = 1.3;
    ring(0, 6, hall.cam[2] + 6, RED, 95, 1); audio.scream(); noise(95, "", false);
    slits.forEach((s) => s.shown && s.kick(1.2)); $("caught").hidden = false; document.body.classList.add("taken");
  }

  function release() { $("caught").hidden = true; document.body.classList.remove("taken"); }
  const progress = (el) => { const r = el.getBoundingClientRect(); return clamp(-r.top / Math.max(1, r.height - H), 0, 1); };
  const visible = (el) => { const r = el.getBoundingClientRect(); return r.bottom > 0 && r.top < H; };
  const canvasRect = (el) => { const r = el.getBoundingClientRect(), ch = canvas.clientHeight; return [Math.round(r.left * dpr), Math.round((ch - r.bottom) * dpr), Math.round(r.width * dpr), Math.round(r.height * dpr)]; };

  const says = Array.from(document.querySelectorAll(".says"));
  let mode = "";
  function hallUpdate(dt) {
    const inWalk = visible($("walk")), inDen = visible($("listener"));
    const next = inDen && (!inWalk) ? "den" : inWalk ? "walk" : "";
    const it = hall.it;
    if (next !== mode) {
      if (next === "den") { hall.z = hall.cam[2] = 66; Object.assign(it, { z: 140, zTo: 140, x: 0, glow: 0, reach: 0, awake: false, next: clock + .6 }); hall.caughtAt = -1; release(); hall.bodies.forEach((b) => (b.z = -900)); }
      if (next === "walk" && mode === "den") Object.assign(it, { z: 128, zTo: 128, reach: 0, interest: 0 });
      if (next === "walk") { hall.bodies[0].z = 33; hall.bodies[1].z = 70; }
      if (next) hall.rings.length = 0;
      mode = next;
    }
    if (!mode) return false;

    // Walking: scroll says where, the body gets there on foot
    const pr = progress(mode === "walk" ? $("walk") : $("listener"));
    const target = mode === "walk" ? pr * 58 : 66 + Math.min(1, pr / .85) * 26;
    const before = hall.z;
    hall.z += SH.calm ? (Math.abs(target - hall.z) > 4.6 || clock - hall.lastStep > .5 ? target - hall.z : 0) : (target - hall.z) * (1 - Math.exp(-dt * 6));
    const moved = Math.abs(hall.z - before), speed = moved / Math.max(dt, .001);
    hall.vel = mix(hall.vel, speed, .2); hall.walked += moved;
    const stride = hall.vel < 9 ? 3.2 : hall.vel < 30 ? 4.6 : 6.4;
    if (hall.walked > stride && clock - hall.lastStep > .17) { hall.walked = 0; footstep(hall.vel); }
    if (Math.abs(target - hall.z) < .01) hall.z = target;
    const bob = SH.calm ? 0 : Math.abs(Math.sin(hall.walked / stride * Math.PI)) * Math.min(.22, hall.vel * .012);
    hall.cam = [0, 5.2 - bob, hall.z];
    if (!SH.calm) { const k = 1 - Math.exp(-dt * 5), up = hall.aimPitch + clamp(1 - (it.z - hall.cam[2] - 9) / 16, 0, 1) * .1; hall.yaw += (hall.aimYaw - hall.yaw) * k; hall.pitch += (up - hall.pitch) * k; if (Math.abs(hall.aimYaw - hall.yaw) < .0006) hall.yaw = hall.aimYaw; if (Math.abs(up - hall.pitch) < .0006) hall.pitch = up; }

    // It
    if (hall.caughtAt >= 0) {
      const a = clock - hall.caughtAt;
      it.glow = Math.max(0, 1.2 - a * .9);
      if (a > 1.9) { hall.caughtAt = -1; release(); Object.assign(it, { z: hall.cam[2] + 100, zTo: hall.cam[2] + 100, reach: 0, interest: 0, glow: 0, quiet: 0 }); it.z = it.zTo = Math.min(it.z, 144); }
    } else if (mode === "walk") {
      it.interest = Math.max(0, it.interest - dt / 9); it.quiet += dt;
      it.z = Math.max(it.z, hall.cam[2] + 9); it.zTo = Math.max(it.zTo, hall.cam[2] + 9);
      if (it.interest > .22 && clock > it.next && !it.land) {
        const rage = it.interest > .9; it.next = clock + (rage ? .42 : .62);
        const z = it.zTo - 5.5; itSteps(z, 1);
        if (z - hall.cam[2] < 12) { it.zTo = it.z = hall.cam[2] + 8.6; caught(); it.land = 0; }
      } else if (it.interest <= .05 && it.quiet > 9 && clock > it.next && it.zTo < Math.min(144, hall.cam[2] + 100)) { it.next = clock + 1.6; itSteps(it.zTo + 5.5, .6); }
    } else {
      const asleep = pr < .18;
      if (asleep) {
        it.awake = false; if (it.zTo < 139) { it.z = it.zTo = 140; }
        if (clock > it.next) { it.next = clock + 5; ring(it.x, 2, it.zTo - 2, RED, 26, .75); it.glow = .5; audio.snore(); }
      } else {
        if (!it.awake) { it.awake = true; it.glow = 1; ring(0, 8, it.zTo, RED, 95, .8); audio.scream(); hall.kick = .9; noise(95, "", false); it.next = clock + .5; }
        const steps = Math.round(clamp((pr - .2) / .64, 0, 1) * 13), want = mix(140, hall.cam[2] + 9.4, clamp(steps / 13, 0, 1));
        if (Math.abs(want - it.zTo) > 1.4 && clock > it.next && !it.land) { it.next = clock + .3; const jump = clamp(want - it.zTo, -14, 14); itSteps(it.zTo + jump, 1); }
        const face = pr > .86; if (face) it.glow = Math.max(it.glow, .3); it.reach = mix(it.reach, face ? 1 : 0, SH.calm ? 1 : 1 - Math.exp(-dt * 4));
        if (Math.abs(it.reach - (face ? 1 : 0)) < .004) it.reach = face ? 1 : 0;
        // Up close it breathes, and that is enough to see it by
        if (face && !it.land && clock > it.next + 1.1) { it.next = clock; ring(0, 9, it.zTo - 2, RED, 42, .7); it.glow = 1; audio.snore(); }
      }
    }
    if (it.land && clock >= it.land) { it.z = it.zTo; it.phase = it.phaseTo; itLands(); }
    else if (it.land) { const k = 1 - Math.exp(-dt * 14); it.z += (it.zTo - it.z) * k; it.phase += (it.phaseTo - it.phase) * k; }
    if (hall.caughtAt < 0) it.glow *= Math.exp(-dt * (SH.calm ? 1 : 2.1));
    for (let i = 3; i < 32; i += 4) hall.prints[i] *= Math.exp(-dt * .55);

    // Somebody else is in the corridor. A clap finds them; then they leave.
    for (const b of hall.bodies) {
      b.glow *= Math.exp(-dt * 1.7);
      if (b.due > 0 && clock > b.due) { b.due = -1; if (b.z > hall.cam[2] + 3) { b.glow = 1; b.away = clock + 1.5; } }
      if (b.away && clock > b.away) {
        b.away = 0; const from = b.z; b.x = (b.x > 0 ? -1 : 1) * (1.4 + Math.random() * 2.2); b.z = hall.cam[2] + 16 + Math.random() * 44; b.yaw = Math.random() * 2 - 1; b.glow = 0;
        for (let i = 0; i < 3; i++) ring((i % 2 ? .6 : -.6) + b.x * .4, footY, mix(from, b.z, (i + 1) / 4), b.c, 24, .7, i * .34);
        audio.step("Tile", .3, b.x / 5);
      }
      if (mode === "walk" && b.z < hall.cam[2] + 2 && b.z > -500) { b.z = hall.cam[2] + 24 + Math.random() * 40; b.glow = 0; }
    }
    // If nobody touches anything, the building still settles
    hall.idle += dt;
    if (mode === "walk" && hall.idle > (hall.ready ? 5.5 : 0) && hall.up) {
      hall.idle = 0; const z = hall.cam[2] + 16 + Math.random() * 34, first = !hall.ready; hall.ready = true;
      ring(Math.random() * 6 - 3, first ? 3 : 10.5, first ? 12 : z, PLAIN, first ? 75 : 55, first ? 1 : .75); audio.bottle(0); noise(first ? 60 : 30, "", false);
    }
    for (const r of hall.rings) r.age += dt;
    hall.rings = hall.rings.filter((r) => r.age < r.radius / WAVE + 1.8);
    hall.kick *= Math.exp(-dt * 5); if (hall.kick < .004) hall.kick = 0;

    says.forEach((el) => el.classList.toggle("on", mode === "den" && pr >= +el.dataset.from && pr < +el.dataset.to));
    const dist = it.z - hall.cam[2];
    $("m-it").textContent = `it ${Math.round(dist)}`;
    SH.tremble = hall.caughtAt >= 0 ? 1.5 : clamp(1 - dist / 45, 0, 1) * (it.interest > 0 || mode === "den" ? 1 : 0);
    return true;
  }
  function hallDraw() {
    const it = hall.it, full = [0, 0, canvas.width, canvas.height], sec = canvasRect(mode === "walk" ? $("walk") : $("listener"));
    const y0 = clamp(sec[1], 0, canvas.height), y1 = clamp(sec[1] + sec[3], 0, canvas.height);
    if (y1 <= y0) return;
    const sway = hall.caughtAt >= 0 && !SH.calm ? Math.exp(-(clock - hall.caughtAt) * 3) * .04 : 0;
    const ok = engine.corridor({
      cam: hall.cam, yaw: hall.yaw + sway * Math.sin(clock * 47), pitch: hall.pitch + sway * Math.sin(clock * 39), roll: 0, focal: focal(),
      listener: [it.x, it.z, 0, it.phase], reach: it.reach, bodies: hall.bodies.flatMap((b) => [b.x, b.z, b.yaw, .5]), poses: [0, 0, 0, 0, .3, .2, .5, 0],
      rings: hall.rings, glowL: [...RED, it.glow], glowB: hall.bodies.flatMap((b) => [...b.c, b.glow]), prints: hall.prints,
      kick: hall.kick, calm: SH.calm, time: clock, line: dpr, grain: 5 * Math.min(1.4, dpr), glow: .6,
    }, full, 0, [0, y0, canvas.width, y1 - y0]);
    if (ok) hall.up = true;
  }

  // ---- Pointer and keys
  let scuff = null;
  $("walk").addEventListener("pointerdown", (e) => { if (e.button === 0) down = [e.clientX, e.clientY, scrollY]; });
  $("listener").addEventListener("pointerdown", (e) => { if (e.button === 0) down = [e.clientX, e.clientY, scrollY]; });
  let down = null;
  addEventListener("pointerup", (e) => { if (down && Math.hypot(e.clientX - down[0], e.clientY - down[1]) < 12 && Math.abs(scrollY - down[2]) < 12) clap(e.clientX, e.clientY); down = null; });
  addEventListener("pointercancel", () => (down = null));
  addEventListener("pointermove", (e) => {
    if (e.pointerType !== "mouse" || !mode) return;
    hall.aimYaw = (e.clientX / W - .5) * .2; hall.aimPitch = -(e.clientY / H - .5) * .1;
    // Moving the mouse is moving your hand: it brushes things
    if (!scuff) scuff = [e.clientX, e.clientY];
    if (Math.hypot(e.clientX - scuff[0], e.clientY - scuff[1]) > 150) {
      scuff = [e.clientX, e.clientY]; const p = lookAt(...scuff);
      ring(...p, CYAN, 9, .55); audio.scuff(e.clientX / W * 2 - 1); hall.idle = Math.max(0, hall.idle - 1);
    }
  }, { passive: true });
  addEventListener("keydown", (e) => {
    if (e.code !== "Space" || e.repeat || e.ctrlKey || e.metaKey || e.altKey || !mode) return;
    if (/^(BUTTON|A|INPUT)$/.test(document.activeElement && document.activeElement.tagName)) return;
    e.preventDefault(); clap();
  });
  $("sound").addEventListener("click", async (e) => {
    const on = !audio.on; try { await audio.set(on); } catch (_) { return; }
    $("sound").setAttribute("aria-pressed", String(audio.on)); $("sound").textContent = audio.on ? "Sound is on" : "Sound is off";
  });

  // ---- How far it carries
  const actPlan = new SH.Plan($("plan-actions")); plans.push(actPlan);
  const actList = $("action-list");
  let act = 0, actNext = 0, actHold = 0;
  const others = [[17, -27], [-36, -28], [-12, -2], [38, -46], [52, -24], [-20, 34], [60, 12]].map((q) => SH.plan.spot(...q)).map(([x, y], i) => ({ x, y, yaw: i * 1.7, heard: 0, due: -1, hue: SH.plan.HUES[(i + 1) % 7] }));
  const ME = [0, -27];
  ACTIONS.forEach((a, i) => {
    const li = document.createElement("li"), b = document.createElement("button"); b.type = "button";
    b.innerHTML = `<b>${a.r}</b><span>${a.name}</span><small>${a.text}</small>`;
    const pick = () => { actHold = clock + 6; setAct(i); };
    b.addEventListener("click", pick); b.addEventListener("focus", () => b.matches(":focus-visible") && pick()); b.addEventListener("pointerenter", (e) => e.pointerType === "mouse" && pick());
    li.appendChild(b); actList.appendChild(li);
  });
  let bottle = null;
  function setAct(i) {
    if (i !== act || !actList.querySelector(".on")) { act = i; Array.from(actList.querySelectorAll("button"), (b, k) => { b.classList.toggle("on", k === i); b.setAttribute("aria-pressed", String(k === i)); }); }
    actNext = clock;
  }
  function doAct() {
    const a = ACTIONS[act]; let [x, y] = ME;
    if (act === 4) { bottle = { t: 0 }; return; }
    if (a.r) { actPlan.ping(x, y, a.r); sounded(x, y, a.r); noise(a.r, a.name.toLowerCase().replace("stand still", "silence"), true); act === 5 ? audio.clap(0) : audio.step("Tile", [0, .25, .6, 1][act], 0); }
    else { meterHeard = 0; $("m-you").textContent = "you 0"; $("heard").textContent = `Nobody of ${others.length} heard that`; }
  }
  function sounded(x, y, r) {
    let n = 0; for (const o of others) { const d = Math.hypot(o.x - x, o.y - y); if (d <= r) { n++; o.due = clock + d / WAVE; o.at = Math.atan2(x - o.x, -(y - o.y)); } }
    $("heard").textContent = `${n || "Nobody"} of ${others.length} heard that`;
  }
  function actionsFrame(dt) {
    const p = actPlan, c = p.ctx, tall = W < 760, k = progress($("actions"));
    if (clock > actHold) { const i = Math.min(5, Math.floor(k * 6.2)); if (i !== act || !actList.querySelector(".on")) setAct(i); }
    p.px = tall ? .5 : .66; p.py = tall ? .29 : .52; p.scale = tall ? Math.min(W / 116, H / 210) : Math.min(W * .33, H * .66) / 75; p.ox = ME[0]; p.oy = ME[1]; p.base = 0;
    if (clock >= actNext) { doAct(); actNext = clock + (act === 4 ? 2.9 : act >= 1 && act <= 3 ? [0, 1.5, 1.25, 1][act] : 2.4); }
    p.begin(dt); p.walls(); p.waves();
    // The scale: one hairline arc per action, a rule along the corridor
    const X = p.X(ME[0]), Y = p.Y(ME[1]);
    c.lineWidth = 1;
    ACTIONS.forEach((a, i) => { if (!a.r || i === 4) return; c.beginPath(); c.arc(X, Y, a.r * p.scale, 0, 7); c.strokeStyle = i === act ? "rgba(237,230,214,.75)" : "rgba(237,230,214,.16)"; c.stroke(); });
    c.beginPath(); c.moveTo(X, Y); c.lineTo(X + 80 * p.scale, Y); for (let s = 0; s <= 80; s += 5) { const u = X + s * p.scale; c.moveTo(u, Y); c.lineTo(u, Y + (s % 25 ? 5 : 11)); } c.strokeStyle = "rgba(237,230,214,.45)"; c.stroke();
    for (const s of [25, 50, 75]) p.text(String(s), X + s * p.scale, Y + 27, "#80837e", 13, "center");
    if (bottle) {
      bottle.t += dt / .8; const B = [ME[0] + 40, ME[1] + 2], t = bottle.t;
      c.setLineDash([3, 6]); c.beginPath(); c.moveTo(X, Y); c.lineTo(p.X(B[0]), p.Y(B[1])); c.strokeStyle = "rgba(237,230,214,.4)"; c.stroke(); c.setLineDash([]);
      if (t < 1) { c.save(); c.translate(p.X(mix(ME[0], B[0], t)), p.Y(mix(ME[1], B[1], t)) - Math.sin(t * Math.PI) * 26); c.rotate(t * 14); c.fillStyle = "#ede6d6"; c.fillRect(-3, -9, 6, 18); c.restore(); }
      else if (!bottle.done) { bottle.done = true; p.ping(B[0], B[1], 55); sounded(B[0], B[1], 55); audio.bottle(.3); noise(55, "thrown bottle"); }
      if (bottle.done) { c.beginPath(); c.arc(p.X(B[0]), p.Y(B[1]), 55 * p.scale, 0, 7); c.strokeStyle = "rgba(237,230,214,.75)"; c.stroke(); }
      if (act !== 4) bottle = null;
    }
    for (const o of others) {
      if (o.due > 0 && clock > o.due) { o.due = -1; o.heard = 1; }
      o.heard *= Math.exp(-dt * .7);
      if (o.heard > .1) { let d = o.at - o.yaw; d = Math.atan2(Math.sin(d), Math.cos(d)); o.yaw += d * (1 - Math.exp(-dt * 9)); }
      if (o.heard > .03) p.body(o.x, o.y, o.yaw, `rgba(${o.hue},${o.heard})`);
    }
    p.body(ME[0], ME[1], 0, "#ede6d6");
  }

  // ---- Floors
  const bandList = $("bands"), floorEl = $("floor");
  FLOORS.forEach(([name, f]) => { const li = document.createElement("li"); li.innerHTML = `<div><b>×${f.toFixed(2).replace(/0$/, "")}</b><span>${name}</span></div>`; bandList.appendChild(li); });
  const bands = new Float32Array(8);
  const floor = { steps: new Float32Array(56).fill(-1), stepsB: new Float32Array(56), at: 0, last: null, foot: 1, turn: false, auto: { x: .02, dir: 1 }, touched: -9, scale: 9, queue: null };
  function floorBands() { floor.turn = W < 760; for (let i = 0; i <= 7; i++) bands[i] = i === 7 ? 1.001 : i / 7; floor.scale = floor.turn ? 7 : clamp(W / 150, 7, 12); }
  function floorStep(x, y, angle) {
    const r = floorEl.getBoundingClientRect(), along = floor.turn ? y / r.height : x / r.width, b = clamp(Math.floor(along * 7), 0, 6), f = FLOORS[b][1], radius = 24 * f;
    floor.foot *= -1; const i = floor.at++ % 14;
    floor.steps.set([x / floor.scale, y / floor.scale, 0, radius], i * 4); floor.stepsB.set([angle, floor.foot, b, 0], i * 4);
    audio.step(FLOORS[b][0], .8, x / r.width * 2 - 1);
    Array.from(bandList.children, (li, k) => li.classList.toggle("on", k === b));
    $("surface-read").innerHTML = `<b>${Math.round(radius)}</b> studs`;
    return radius;
  }
  function walkTo(x, y, mine) {
    if (!floor.last) { floor.last = [x, y]; return; }
    const dx = x - floor.last[0], dy = y - floor.last[1], d = Math.hypot(dx, dy), stride = 4.6 * floor.scale;
    if (d < stride) return;
    // Fast hands skip steps rather than machine-gunning them
    const n = Math.min(3, Math.floor(d / stride)), a = Math.atan2(dx, -dy); let r = 0;
    for (let i = 1; i <= n; i++) r = floorStep(floor.last[0] + dx * i / n, floor.last[1] + dy * i / n, a);
    floor.last = [x, y]; if (mine) noise(r, "step on the " + FLOORS[clamp(Math.floor((floor.turn ? y / floorEl.clientHeight : x / floorEl.clientWidth) * 7), 0, 6)][0].toLowerCase());
  }
  floorEl.addEventListener("pointermove", (e) => { const r = floorEl.getBoundingClientRect(); if (clock - floor.touched > 1.5) floor.last = null; floor.touched = clock; walkTo(e.clientX - r.left, e.clientY - r.top, true); });
  floorEl.addEventListener("pointerdown", (e) => { const r = floorEl.getBoundingClientRect(); floor.touched = clock; floor.last = [e.clientX - r.left, e.clientY - r.top]; const q = floorStep(floor.last[0], floor.last[1], 0); noise(q, "stamp"); });
  function floorFrame(dt) {
    for (let i = 2; i < 56; i += 4) if (floor.steps[i] >= 0) { floor.steps[i] += dt; if (floor.steps[i] > 5) floor.steps[i] = -1; }
    if (clock - floor.touched > 2.5) {
      const a = floor.auto, w = floorEl.clientWidth, h = floorEl.clientHeight; a.x += dt * a.dir * 11 * floor.scale / (floor.turn ? h : w); if (a.x > .98) a.dir = -1; if (a.x < .02) a.dir = 1;
      const wob = Math.sin(a.x * 9) * .16; if (Math.hypot((floor.last || [0])[0] - w * a.x, 0) > 300 && !floor.turn) floor.last = null;
      floor.turn ? walkTo(w * (.62 + wob), h * a.x) : walkTo(w * a.x, h * (.45 + wob));
    }
    engine.floor({ scale: floor.scale * dpr, time: clock, turn: floor.turn, calm: SH.calm, bands, tint: CYAN, steps: floor.steps, stepsB: floor.stepsB }, canvasRect(floorEl));
  }

  // ---- Sigils
  const plate = { n: 1, m: 2, tn: 1, tm: 2, sel: 0, drive: 1, spin: .5, over: 0, touched: 0 };
  const sigilName = $("sigil-name").slit, sigilList = $("sigil-list");
  SIGILS.forEach((s, i) => { const li = document.createElement("li"), b = document.createElement("button"); b.type = "button"; b.textContent = s.name; b.style.setProperty("--c", s.css); b.addEventListener("click", () => { plate.touched = clock + 12; pickSigil(i); }); li.appendChild(b); sigilList.appendChild(li); });
  function pickSigil(i) { plate.sel = i; plate.tn = SIGILS[i].n; plate.tm = SIGILS[i].m; plate.drive = 1.3; showSigil(i); }
  function showSigil(i) { plate.sel = i; const s = SIGILS[i]; sigilName.colour = s.css; sigilName.setText(s.name.toUpperCase(), s.name); Array.from(sigilList.querySelectorAll("button"), (b, k) => b.classList.toggle("on", k === i)); }
  const plateEl = $("plate");
  plateEl.addEventListener("pointermove", (e) => {
    const r = plateEl.getBoundingClientRect(), x = W < 760 ? (e.clientX - r.left) / r.width : clamp(((e.clientX - r.left) / r.width - .4) / .58, 0, 1), y = clamp((e.clientY - r.top) / r.height, 0, 1);
    if (W >= 760 && (e.clientX - r.left) / r.width < .4) return;
    plate.over = clock; plate.tn = 1 + x * 3.4; plate.tm = plate.tn + 1 + y * 3.6; plate.drive = Math.min(1.6, plate.drive + .12);
  });
  plateEl.addEventListener("keydown", (e) => { const d = { ArrowLeft: [-.25, 0], ArrowRight: [.25, 0], ArrowUp: [0, .25], ArrowDown: [0, -.25] }[e.key]; if (!d) return; e.preventDefault(); plate.over = clock; plate.tn = clamp(plate.tn + d[0], 1, 5); plate.tm = clamp(plate.tm + d[1], 1.5, 7); plate.drive = 1; });
  function plateFrame(dt) {
    if (plate.over && clock - plate.over > .5) {
      // Hands off: it drops into the nearest player
      plate.over = 0; let best = 0, bd = 1e9; SIGILS.forEach((s, i) => { const d = Math.hypot(s.n - plate.tn, s.m - plate.tm); if (d < bd) { bd = d; best = i; } });
      plate.tn = SIGILS[best].n; plate.tm = SIGILS[best].m; if (best !== plate.sel) showSigil(best);
    }
    // Left alone, it works through the players
    if (plate.over) plate.touched = clock; else if (clock - plate.touched > 5.5) { plate.touched = clock; pickSigil((plate.sel + 1) % 12); }
    const k = 1 - Math.exp(-dt * 7); plate.n += (plate.tn - plate.n) * k; plate.m += (plate.tm - plate.m) * k;
    plate.drive = Math.max(.1, plate.drive * Math.exp(-dt * 1.5)); if (!SH.calm) plate.spin = .55 + Math.sin(clock * .13) * .22;
    $("mode").textContent = `${plate.n.toFixed(2)} by ${plate.m.toFixed(2)}, ${Math.round(62 + 13.5 * (plate.n ** 2 + plate.m ** 2))} Hz`;
    audio.plate(plate.n, plate.m, plate.drive);
    const rect = canvasRect(plateEl), s = SIGILS[plate.sel], small = W < 760;
    const proj = SH.plateMatrix(rect[2] / rect[3], { tilt: small ? 1.0 : .95, spin: plate.spin, focal: small ? 1.75 : 2.6, distance: 3.6, x: small ? 0 : .24, y: small ? 0 : .02 });
    engine.plate({ count: phone ? 16000 : 52000, mode: [plate.n, plate.m], dt: Math.min(dt, .033), drive: plate.drive * (SH.calm ? .4 : 1), proj, tint: s.rgb, size: (small ? 5 : 6.4) * dpr, lift: SH.calm ? 0 : .3, iterations: 1, alpha: .85 }, rect);
  }

  // ---- Pickups
  const itemEl = $("item-stage"), itemName = $("item-name").slit; let item = -1; const itemRings = []; let itemPing = 0, itemTurn = 0;
  ITEMS.forEach((it) => { const li = document.createElement("li"); li.textContent = it.name; $("item-list").appendChild(li); });
  function setItem(i) { if (i === item) return; item = i; const t = ITEMS[i]; itemName.setText(t.lines, t.name); $("item-blurb").textContent = t.text; $("item-number").textContent = t.n; $("item-unit").textContent = t.unit; Array.from($("item-list").children, (li, k) => li.classList.toggle("on", k === i)); itemPing = 0; }
  setItem(0);
  // The mimic tries on one player after another
  function disguise() { const t = clock * .45, a = SIGILS[Math.floor(t) % 12].rgb, b = SIGILS[(Math.floor(t) + 1) % 12].rgb, k = clamp((t % 1 - .7) / .3, 0, 1); return a.map((v, i) => mix(v, b[i], k) * 1.15); }
  function itemFrame(dt) {
    const pr = progress($("items")); setItem(clamp(Math.floor(pr * 4), 0, 3));
    itemTurn = SH.calm ? .5 : Math.sin(clock * .4) * .55 + (pr * 4 % 1 - .5) * .9;
    if (clock > itemPing) { itemPing = clock + 2.3; itemRings.push({ x: 0, y: 0, z: -1, c: CYAN, radius: 9, age: 0, gain: 1.1 }); audio.hum(item); if (itemRings.length > 4) itemRings.shift(); }
    itemRings.forEach((r) => (r.age += dt));
    const small = W < 760, d = 8.6, a = itemTurn, el = .16, rect = canvasRect(itemEl);
    engine.specimen({
      cam: [-Math.sin(a) * d * Math.cos(el), Math.sin(el) * d + .3, -Math.cos(a) * d * Math.cos(el)], yaw: a, pitch: -el, focal: small ? 1.75 * W / H * 1.55 : 2.35, shift: small ? [0, .02] : [-.5, 0],
      item, morph: .5 + .5 * Math.sin(clock * .5), rings: itemRings, speed: 7, calm: SH.calm, time: clock, self: .62, selfC: item === 3 ? disguise() : [.93, .9, .84], line: dpr, grain: 3.6 * Math.min(1.4, dpr), glow: .5,
    }, rect);
  }

  // ---- Final silence
  const quiet = new SH.Plan($("plan-silence")); plans.push(quiet);
  const pulse = $("pulse"), pctx = pulse.getContext("2d");
  const HOLD = SH.plan.spot(-4, -26), hearts = [HOLD, ...[[-36, -26], [16, -10], [-12, 34], [50, -24]].map((q) => SH.plan.spot(...q))].map(([x, y], i) => ({ x, y, yaw: i * 2, next: i * .31, seen: 0, hue: i ? SH.plan.HUES[i] : SH.plan.CYAN }));
  const beats = [];
  function silenceFrame(dt) {
    const pr = progress($("silence")), p = quiet, c = p.ctx, small = W < 760, R = mix(150, 16, pr), every = mix(4, .7, pr), heard = mix(26, 60, pr);
    p.px = small ? .5 : .58; p.py = small ? .46 : .46; p.ox = HOLD[0]; p.oy = HOLD[1]; p.scale = Math.min(W, H * 1.5) / mix(260, 95, pr); p.base = 0;
    $("s-circle").textContent = Math.round(R); $("s-every").textContent = every.toFixed(1); $("s-heard").textContent = Math.round(heard); $("s-left").textContent = Math.round(45 * (1 - pr));
    p.begin(dt);
    hearts.forEach((h, i) => {
      h.next -= dt; if (h.next > every) h.next = every * Math.random();
      if (h.next <= 0) { h.next += every; h.seen = 1; const inside = Math.hypot(h.x - HOLD[0], h.y - HOLD[1]) < R; if (!inside && i) { h.gone = true; } if (!h.gone) { p.ping(h.x, h.y, heard, h.hue, i ? .7 : 1); if (!i) { beats.push(clock); audio.heart(1); noise(heard, "heartbeat"); } } }
      if (i && Math.hypot(h.x - HOLD[0], h.y - HOLD[1]) < R) h.gone = false;
      h.seen *= Math.exp(-dt * 1.1);
    });
    p.walls(); p.waves();
    c.beginPath(); c.arc(p.X(HOLD[0]), p.Y(HOLD[1]), R * p.scale, 0, 7); c.strokeStyle = "#ffb000"; c.lineWidth = 1.5; c.stroke();
    c.beginPath(); for (let a = 0; a < 72; a++) { const t = a / 72 * Math.PI * 2 + clock * .05, r = R * p.scale; c.moveTo(p.X(HOLD[0]) + Math.cos(t) * r, p.Y(HOLD[1]) + Math.sin(t) * r); c.lineTo(p.X(HOLD[0]) + Math.cos(t) * (r + 7), p.Y(HOLD[1]) + Math.sin(t) * (r + 7)); } c.lineWidth = 1; c.stroke();
    hearts.forEach((h, i) => { if (!h.gone && (h.seen > .03 || !i)) p.body(h.x, h.y, h.yaw, `rgba(${h.hue},${i ? h.seen : 1})`); });
    // The trace, right to left, six seconds wide
    const w = pulse.width, ph = pulse.height, mid = ph * .62; pctx.clearRect(0, 0, w, ph); pctx.beginPath();
    while (beats.length && clock - beats[0] > 8) beats.shift();
    const g = (x, m, s) => Math.exp(-((x - m) * (x - m)) / (s * s));
    for (let x = 0; x <= w; x += 2 * dpr) {
      const t = clock - (1 - x / w) * 6; let y = 0;
      for (const b of beats) { const u = t - b; if (u > -.05 && u < .7) y += .12 * g(u, .04, .03) - .16 * g(u, .1, .011) + g(u, .125, .013) - .3 * g(u, .15, .014) + .22 * g(u, .36, .055); }
      x ? pctx.lineTo(x, mid - y * ph * .55) : pctx.moveTo(x, mid - y * ph * .55);
    }
    pctx.strokeStyle = "#ede6d6"; pctx.lineWidth = 2 * dpr; pctx.lineJoin = "round"; pctx.stroke();
  }

  // ---- Ghost: draws in ink, because the lights are on
  const above = new SH.Plan($("plan-ghost"), { ink: true, base: 1 }); plans.push(above);
  const ghost = { fakes: 2, walkers: [], out: [], cursor: null };
  function ghostReset() {
    ghost.fakes = 2; ghost.out = [];
    ghost.walkers = Array.from({ length: 5 }, (_, i) => { const s = SH.plan.randomSpot(); return { x: s[0], y: s[1], yaw: 0, path: [], step: 0, speed: 11, drawn: 0, wait: Math.random(), it: i === 4 }; });
    const it = ghost.walkers[4]; [it.x, it.y] = SH.plan.den; it.speed = 8; it.wait = 2;
    $("ghost-read").textContent = "Two false noises left."; $("ghost-again").hidden = true;
  }
  ghostReset(); $("ghost-again").addEventListener("click", () => { ghostReset(); $("plan-ghost").focus({ preventScroll: true }); });
  function haunt(cx, cy) {
    if (!ghost.fakes) return; ghost.fakes--;
    const [x, y] = above.world(cx, cy), X = clamp(x, -93, 93), Y = clamp(y, -74, 74);
    above.ping(X, Y, 24); audio.step("Tile", .7, X / 95); noise(24, "false footstep");
    let n = 0; for (const w of ghost.walkers) { const d = Math.hypot(w.x - X, w.y - Y); if (d < (w.it ? 90 : 60)) { n++; w.path = SH.plan.route([w.x, w.y], [X + Math.random() * 3 - 1.5, Y + Math.random() * 3 - 1.5]); w.drawn = clock + 14; w.wait = 0; } }
    $("ghost-read").textContent = `${n ? n + (n === 1 ? " goes" : " go") + " to look." : "Nobody was near enough to care."} ${ghost.fakes ? "One left." : "That was the last one."}`;
    if (!ghost.fakes) $("ghost-again").hidden = false;
  }
  $("plan-ghost").addEventListener("click", (e) => { const r = e.currentTarget.getBoundingClientRect(); haunt(e.clientX - r.left, e.clientY - r.top); });
  $("plan-ghost").addEventListener("keydown", (e) => { if (e.key !== "Enter" && e.code !== "Space") return; e.preventDefault(); const s = SH.plan.randomSpot(); haunt(above.X(s[0]), above.Y(s[1])); });
  function ghostFrame(dt) {
    const p = above, c = p.ctx, small = W < 760; p.scale = small ? W / 196 : Math.min((W - Math.max(400, W * .33)) / 188, H * 1.0 / 148); p.px = small ? .5 : 1; p.py = small ? .56 : .53; p.ox = small ? 0 : 94 + 42 / p.scale; p.oy = 0;
    p.begin(dt); p.walls();
    c.textAlign = "center"; for (const r of SH.plan.ROOMS) if (r[2] * p.scale > r[4].length * (small ? 7 : 8) + 8) p.text(r[4], p.X(r[0] + r[2] / 2), p.Y(r[1] + r[3] / 2) + 4, "rgba(0,0,0,.55)", small ? 11 : 13, "center");
    p.waves();
    for (const w of ghost.walkers) {
      w.wait -= dt; if (!w.path.length && w.wait < 0) { const s = SH.plan.randomSpot(); w.path = SH.plan.route([w.x, w.y], s); w.wait = 1 + Math.random() * 3; }
      if (w.path.length) {
        const [tx, ty] = w.path[0], dx = tx - w.x, dy = ty - w.y, d = Math.hypot(dx, dy), v = (w.drawn > clock ? w.it ? 12.5 : 14 : w.speed) * dt;
        if (d < v + .05) w.path.shift(); else { w.x += dx / d * v; w.y += dy / d * v; w.yaw = Math.atan2(dx, -dy); w.step += v; }
        if (w.step > (w.it ? 5.5 : 4.6) && !SH.calm) { w.step = 0; above.ping(w.x, w.y, w.it ? 42 : 24, w.it ? SH.plan.RED : SH.plan.CYAN, w.it ? .5 : .22); }
      }
      p.body(w.x, w.y, w.yaw, w.it ? "#ff2638" : "#000", w.it);
    }
    for (const a of ghost.walkers) for (const b of ghost.walkers) {
      if (a === b || b.it || b.dead || a.dead || Math.hypot(a.x - b.x, a.y - b.y) > (a.it ? 4.2 : 5) || !(a.drawn > clock && b.drawn > clock)) continue;
      b.dead = true; ghost.out.push([b.x, b.y]); above.ping(b.x, b.y, 60, a.it ? SH.plan.RED : SH.plan.CYAN); a.drawn = 0; audio.bottle(0); noise(60, "", false);
      $("ghost-read").textContent = a.it ? "It got there first. Your noise did that." : "Two came to look and one is leaving. Your noise did that.";
    }
    ghost.walkers = ghost.walkers.filter((w) => !w.dead);
    c.strokeStyle = "#000"; c.lineWidth = 3; for (const [x, y] of ghost.out) { const X = p.X(x), Y = p.Y(y); c.beginPath(); c.moveTo(X - 9, Y - 9); c.lineTo(X + 9, Y + 9); c.moveTo(X + 9, Y - 9); c.lineTo(X - 9, Y + 9); c.stroke(); }
  }

  // ---- The line along the bottom: how loud the page has been
  const history = new Float32Array(240); let hAt = 0, hT = 0;
  function meterFrame(dt) {
    loud *= Math.exp(-dt * 4); hT += dt; while (hT > 1 / 30) { hT -= 1 / 30; history[hAt = (hAt + 1) % 240] = loud * (hAt % 2 ? 1 : -.55) * (.7 + .3 * Math.sin(hAt * 1.7)); }
    if (loud < .01 && meterHeard) { meterHeard = 0; $("m-you").textContent = "you 0"; }
    const w = trace.width, h = trace.height; tctx.clearRect(0, 0, w, h); tctx.beginPath();
    for (let i = 0; i < 240; i++) { const v = history[(hAt + 1 + i) % 240], x = i / 239 * w, y = 9 * dpr - v * 8 * dpr; i ? tctx.lineTo(x, y) : tctx.moveTo(x, y); }
    tctx.strokeStyle = "rgba(237,230,214,.6)"; tctx.lineWidth = dpr; tctx.stroke();
  }

  if (PLAY_URL) { const a = document.createElement("a"); a.href = PLAY_URL; a.textContent = "Play it on Roblox"; const s = $("status"); s.textContent = "Sound Hunter is on Roblox. "; s.appendChild(a); }

  // ---- Loop
  let clock = 0, last = 0, compiled = false;
  function frame(ms) {
    requestAnimationFrame(frame);
    const raw = Math.min(.25, (ms - last) / 1000 || .016); last = ms; const dt = SH.page.hold ? 0 : Math.min(raw, .05); clock += dt;
    if (!engine) return;
    const inHall = hallUpdate(dt);
    if (hall.up && !compiled) compiled = engine.prepare();
    engine.clear();
    if (inHall) hallDraw(); else { $("m-it").textContent = ""; SH.tremble = 0; }
    if (visible(floorEl)) floorFrame(dt);
    if (visible(plateEl)) plateFrame(dt); else if (audio.on) audio.plate(1, 2, 0);
    if (visible(itemEl)) itemFrame(dt);
    if (visible($("actions"))) actionsFrame(dt);
    if (visible($("silence"))) silenceFrame(dt);
    if (visible($("ghost"))) ghostFrame(dt);
    meterFrame(dt); slits.forEach((s) => s.draw(dt));
    if (inHall && hall.up && compiled && !document.hidden) pace(raw);
  }
  // Trade resolution for speed when frames run long. If that did not help, the renderer was not the cause: put it back.
  let spent = 0, frames = 0, trial = 0, rest = 0;
  function pace(raw) {
    if (raw > .2) return;
    if (rest > 0) { rest -= raw; return; }
    spent += raw; if (++frames < 45) return;
    const mean = spent / frames; spent = frames = 0;
    if (trial) { const helped = mean < trial * .88; trial = 0; if (!helped) { engine.level = Math.min(4, engine.level + 1); rest = 25; return; } }
    if (mean > .0205 && engine.level > 0) { trial = mean; engine.level--; }
    else if (mean < .0172 && engine.level < (phone ? 2 : 4)) { engine.level++; rest = 12; }
  }
  document.addEventListener("visibilitychange", () => { audio.pause(document.hidden); last = performance.now(); });
  resize(); lastW = innerWidth; pickSigil(9);
  if (document.fonts && document.fonts.ready) document.fonts.ready.then(() => slits.forEach((s) => s.layout()));
  // Handles for the console and for tests. hold = true stops time
  SH.page = { hold: false, hall, clap, get engine() { return engine; }, get clock() { return clock; }, ghost, plate, floor };
  requestAnimationFrame(frame);
})();
