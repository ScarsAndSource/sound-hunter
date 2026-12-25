// Runs the simulated server and one client in step with the browser, and passes the real keyboard, mouse and touch on to it.
import { World } from "../roblox/index.mjs";
import { Vector3 } from "../roblox/datatypes.mjs";
import { createRenderer } from "./gl.mjs";
import { createGui } from "./gui.mjs";
import { createSound } from "./sound.mjs";

const $ = (id) => document.getElementById(id);
const FRAME = 1 / 60;
const touch = matchMedia("(pointer: coarse)").matches;
const stage = $("stage"), scene = $("scene"), overlay = $("gui");
const KEYS = { Space: "Space", Backspace: "Backspace", ShiftLeft: "LeftShift", ShiftRight: "LeftShift", ArrowLeft: "Left", ArrowRight: "Right", ArrowUp: "Up", ArrowDown: "Down", Enter: "Return" };
["One", "Two", "Three", "Four", "Five", "Six", "Seven"].forEach((name, i) => (KEYS[`Digit${i + 1}`] = name));
const keyOf = (code) => KEYS[code] ?? /^Key([A-Z])$/.exec(code)?.[1];

function start() {
  // The game is laid out for at least a small laptop screen. In a narrower window it gets one anyway, drawn smaller.
  const view = () => (touch ? 1 : Math.min(1, stage.clientWidth / 960));
  const size = () => [Math.max(320, Math.round(stage.clientWidth / view())), Math.max(240, Math.round(stage.clientHeight / view()))];
  const sound = createSound(globalThis.AUDIO, globalThis.BORROW);
  sound.context.resume();
  const world = new World({ project: { root: globalThis.GAME }, seed: (Date.now() % 1e6) + 1, studio: true, record: false, latency: 0.02, unix: Date.now() / 1000 });
  world.startServer();
  const client = world.join({ name: "You", device: touch ? "Touch" : "Keyboard", viewport: size() });
  const renderer = createRenderer(scene), gui = createGui(overlay);
  if (!renderer) { $("fault").textContent = "This browser has no WebGL 2, so the game cannot be drawn."; return; }
  const mouse = () => client.service("UserInputService").p.MouseBehavior.name;
  const wantsLock = () => mouse() !== "Default";
  const locked = () => document.pointerLockElement === stage;
  let edge = 0, lockRefused = false, quality = Math.min(1.5, globalThis.devicePixelRatio || 1), slow = 0;

  // ---- keyboard and mouse ----
  addEventListener("keydown", (e) => { const key = keyOf(e.code); if (!key || e.ctrlKey || e.metaKey || e.altKey) return; e.preventDefault(); if (!e.repeat) client.keyDown(key); });
  addEventListener("keyup", (e) => { const key = keyOf(e.code); if (key) client.keyUp(key); });
  addEventListener("blur", () => { for (const key of [...client.input.down]) key.startsWith("Mouse") ? client.mouseButton(Number(key.slice(-1)), false) : client.keyUp(key); });
  const spot = (e) => { const r = stage.getBoundingClientRect(); return [(e.clientX - r.left) / view(), (e.clientY - r.top) / view()]; };
  // Some windows never hand over the mouse. Then the picture turns while the pointer rests near its left or right edge.
  let hint = 0;
  const refused = () => { if (!lockRefused) hint = performance.now() + 6000; lockRefused = true; };
  const lock = () => { if (locked()) return; try { stage.requestPointerLock()?.catch?.(refused); } catch { refused(); } };
  document.addEventListener("pointerlockerror", refused);
  document.addEventListener("pointerlockchange", () => { if (locked()) { lockRefused = false; hint = 0; } });
  if (!touch) {
    stage.addEventListener("mousemove", (e) => {
      if (wantsLock()) { client.mouseMove(e.movementX, e.movementY); const [x] = spot(e), [w] = size(); edge = locked() ? 0 : x < w * 0.12 ? -(1 - x / (w * 0.12)) : x > w * 0.88 ? (x - w * 0.88) / (w * 0.12) : 0; } else { edge = 0; client.mouseTo(...spot(e)); }
    });
    stage.addEventListener("mouseleave", () => (edge = 0));
    stage.addEventListener("mousedown", (e) => { e.preventDefault(); stage.focus(); sound.context.resume(); if (wantsLock() && !locked()) { lock(); if (!lockRefused) return; } if (!wantsLock()) client.mouseTo(...spot(e)); if (e.button !== 1) client.mouseButton(e.button === 2 ? 2 : 1, true); });
    addEventListener("mouseup", (e) => { if (client.input.down.has(`MouseButton${e.button === 2 ? 2 : 1}`)) client.mouseButton(e.button === 2 ? 2 : 1, false); });
    stage.addEventListener("wheel", (e) => e.preventDefault(), { passive: false });
  }
  const big = $("big");
  big.hidden = !document.fullscreenEnabled;
  big.addEventListener("click", () => { document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen().catch(() => (big.hidden = true)); stage.focus(); });
  stage.addEventListener("contextmenu", (e) => e.preventDefault());

  // ---- touch: a thumbstick on the left, everything else goes to the game's own buttons and camera ----
  let stick = null;
  // A phone has no mouse to lock, so the thumbstick is there whenever there is a body to walk.
  const walking = () => Boolean(client.localPlayer?.p.Character);
  const knob = $("stick");
  const each = (e, fn) => { e.preventDefault(); sound.context.resume(); const r = stage.getBoundingClientRect(); for (const t of e.changedTouches) fn(t.identifier, t.clientX - r.left, t.clientY - r.top); };
  stage.addEventListener("touchstart", (e) => each(e, (id, x, y) => { if (!stick && walking() && x < stage.clientWidth * 0.4 && y > stage.clientHeight * 0.35) { stick = { id, x, y }; knob.style.cssText = `display:block;left:${x}px;top:${y}px`; client.moveVector = new Vector3(); } else client.touch(id, "Begin", x, y); }), { passive: false });
  stage.addEventListener("touchmove", (e) => each(e, (id, x, y) => { if (stick?.id === id) { const dx = x - stick.x, dy = y - stick.y, d = Math.max(46, Math.hypot(dx, dy)); client.moveVector = Math.hypot(dx, dy) < 8 ? new Vector3() : new Vector3(dx / d, 0, dy / d); knob.firstElementChild.style.transform = `translate(${(dx / d) * 46}px,${(dy / d) * 46}px)`; } else client.touch(id, "Change", x, y); }), { passive: false });
  const drop = () => { stick = null; client.moveVector = undefined; knob.style.display = "none"; knob.firstElementChild.style.transform = ""; };
  const lift = (e) => each(e, (id, x, y) => { if (stick?.id === id) drop(); else client.touch(id, "End", x, y); });
  stage.addEventListener("touchend", lift, { passive: false }); stage.addEventListener("touchcancel", lift, { passive: false });

  // ---- the loop ----
  const cost = { sim: 0, scene: 0, gui: 0, frame: 16 }; // milliseconds, averaged
  let last = performance.now(), owed = 0, shown = "", reported = 0;
  new ResizeObserver(() => client.setViewport(...size())).observe(stage);
  function frame(now) {
    requestAnimationFrame(frame);
    const passed = Math.min(0.1, Math.max(0, (now - last) / 1000)); last = now; owed += passed;
    let steps = 0;
    if (stick && !walking()) drop();
    if (edge) client.mouseMove(edge * 620 * passed, 0);
    const t0 = performance.now();
    while (owed >= FRAME * 0.98 && steps < 5) { world.step(FRAME); owed -= FRAME; steps++; }
    if (steps === 5) owed = 0;
    const [w, h] = size();
    // Resolution gives way before the frame rate does. A steady 30 is a browser saving power, not a slow machine.
    slow += passed > 1 / 26 ? 1 : slow > 0 ? -0.5 : 0;
    if (slow > 40 && quality > 0.5) { quality -= 0.17; slow = 0; }
    const [sw, sh] = [Math.max(2, Math.round(stage.clientWidth * quality)), Math.max(2, Math.round(stage.clientHeight * quality))];
    if (scene.width !== sw) scene.width = sw;
    if (scene.height !== sh) scene.height = sh;
    const t1 = performance.now();
    renderer.draw(client.workspace, client.service("Lighting"), scene.width, scene.height, now / 1000);
    const t2 = performance.now();
    gui.draw(client.playerGui, w, h, Math.min(2, globalThis.devicePixelRatio || 1) * view());
    const t3 = performance.now();
    cost.sim += (t1 - t0 - cost.sim) * 0.05; cost.scene += (t2 - t1 - cost.scene) * 0.05; cost.gui += (t3 - t2 - cost.gui) * 0.05; cost.frame += (passed * 1000 - cost.frame) * 0.05;
    sound.step(client, client.workspace.p.CurrentCamera);
    const say = touch || !wantsLock() || locked() ? "" : !lockRefused ? "Click to look around" : now < hint ? "Move the mouse to the left or right edge to turn" : "";
    if (say !== shown) { shown = say; $("grab").hidden = !say; $("grab").textContent = say; }
    if (!wantsLock() && locked()) document.exitPointerLock();
    stage.style.cursor = wantsLock() ? "none" : "default";
    while (reported < world.errors.length) console.error(world.errors[reported].message, world.errors[reported++].traceback);
  }
  requestAnimationFrame(frame);
  globalThis.SOUND_HUNTER = { world, client, cost, sound, get quality() { return quality; } }; // for looking around in the console
}

const button = $("play");
// Some hosts forbid compiling code in the page, and then nothing below can work. Better to say so than to hang.
let able = true;
try { (0, eval)("1"); } catch { able = false; $("fault").textContent = "This site does not allow the game to run. Open it somewhere else."; }
button.disabled = !able; button.textContent = able ? "Play" : "Not here";
button.addEventListener("click", () => {
  button.disabled = true; button.textContent = "Turning the lights off";
  setTimeout(() => { try { start(); $("intro").remove(); stage.focus(); } catch (error) { console.error(error); $("fault").textContent = `It would not start: ${error.message}`; button.textContent = "Play"; button.disabled = false; } }, 30);
});
