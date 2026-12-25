// node tools/preview.mjs [filter] [--size 1280x720]   Runs the real client in the simulator and writes preview/*.html
import { spawn } from "node:child_process";
import { mkdirSync, readdirSync, unlinkSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { bootGame, readMap } from "./preview/game.mjs";
import { SCENES, SIZES } from "./preview/scenes.mjs";
import { guiTree, plain, sceneData } from "./preview/snapshot.mjs";
import { escapeHtml, renderGuis } from "./preview/html.mjs";
import { scenePage } from "./preview/page.mjs";
import { mapPage } from "./preview/map.mjs";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const OUT = join(ROOT, "preview");

const drawn = (scene, size) => !scene.sizes || scene.sizes.includes(size.name);

const args = process.argv.slice(2);
const sizeAt = args.indexOf("--size");
const onlySize = sizeAt >= 0 ? args.splice(sizeAt, 2)[1] : null;
const filter = args[0];

function billboard(gui) {
  // Drawn at its size in pixels (offsets) or studs (scales), centred on what it belongs to.
  const adornee = gui.p?.Adornee ?? gui.parent;
  if (!adornee || gui.p?.Enabled === false) return null;
  const isAttachment = adornee.className === "Attachment";
  const cf = plain(adornee.luaIndex(isAttachment ? "WorldCFrame" : "CFrame"));
  if (!cf) return null;
  const [xs, xo, ys, yo] = plain(gui.p.Size);
  const studs = xs > 0 || ys > 0;
  const tree = guiTree(gui);
  const width = studs ? xs * 50 : xo;
  const height = studs ? ys * 50 : yo;
  const offset = plain(gui.p.StudsOffset) ?? [0, 0, 0];
  const html = `<div style="position:absolute;width:${width}px;height:${height}px;transform:translate(-50%,-50%)${studs ? " scale(.02)" : ""}">${renderGuis([tree], { width, height })}</div>`;
  return { p: [cf[0] + offset[0], cf[1] + offset[1], cf[2] + offset[2]], studs, html };
}

function exportScene(scene, size) {
  const started = performance.now();
  const problems = [];
  const game = bootGame({ width: size.width, height: size.height, touch: size.touch });
  for (const step of scene.steps) {
    try {
      if (step.server) game.server(step.server);
      if (step.client) game.client(step.client);
      if (step.wait) game.advance(step.wait);
    } catch (error) {
      problems.push(`step failed: ${error.message}`);
    }
  }
  const warn = (message) => problems.includes(message) || problems.push(message);
  const guis = game.playerGui.children.filter((gui) => gui.className === "ScreenGui" && (!scene.only || gui.name === scene.only)).map((gui) => guiTree(gui));
  const gui = renderGuis(guis, { width: size.width, height: size.height, warn });
  const { data, billboards, unsupported } = sceneData(game.workspace, game.lighting);
  for (const [cls, count] of Object.entries(unsupported)) warn(`not drawn in the preview: ${count} ${cls}`);
  problems.push(...game.messages());
  const file = `${scene.id}-${size.name}.html`;
  const notes = [`parts ${data.parts.length}, beams ${data.beams.length}, lights ${data.lights.length}`, ...problems].join("\n");
  writeFileSync(join(OUT, file), scenePage({ title: `${scene.title} ${size.name}`, width: size.width, height: size.height, gui, scene: data, tags: billboards.map(billboard).filter(Boolean), notes }));
  console.log(`${file}  ${data.parts.length} parts  ${((performance.now() - started) / 1000).toFixed(1)} s`);
  for (const problem of problems) console.log(`    ${problem.split("\n")[0]}`);
  return problems.length;
}

function indexPage() {
  const cell = (scene, size) => {
    const file = `${scene.id}-${size.name}.html`;
    return `<a href="${file}" style="aspect-ratio:${size.width}/${size.height}"><iframe src="${file}" loading="lazy" tabindex="-1" title="${escapeHtml(scene.title)}" width="${size.width}" height="${size.height}"></iframe><span>${size.name}</span></a>`;
  };
  const groups = [...new Set(SCENES.map((scene) => scene.group))];
  return `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Sound Hunter: every screen</title><style>
body{margin:0;padding:36px 40px;background:#000;color:#ede6d6;font:13px/1.5 "Cascadia Mono",Consolas,monospace}
h1,h2{font:700 64px/1 Bahnschrift,Impact,sans-serif;font-stretch:80%;text-transform:uppercase;margin:0}h2{font-size:34px;margin:56px 0 6px;padding-top:12px;border-top:1px solid #262828}
h3{font:inherit;color:#80837e;margin:22px 0 8px}p{color:#80837e;max-width:70ch}a{color:inherit}
.row{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr) minmax(0,1.2fr);gap:16px;align-items:start}
.row a,.map{position:relative;overflow:hidden;display:block;outline:1px solid #262828}.row a:hover,.map:hover{outline-color:#3df5ff}
iframe{border:0;position:absolute;left:0;top:0;transform-origin:0 0;pointer-events:none;background:#000}span{position:absolute;right:6px;bottom:4px;color:#80837e;font-size:11px}
.map{height:520px}.map iframe{width:100%;height:100%}@media(max-width:900px){.row{grid-template-columns:1fr}}</style>
<h1>Every screen</h1><p>The game's own client code, run by the engine simulator and drawn here. Click one to open it full size; there, drag to look around, scroll to zoom, double click to go back.</p>
${groups.map((group) => `<h2>${group}</h2>${SCENES.filter((scene) => scene.group === group).map((scene) => `<h3>${escapeHtml(scene.title)}</h3><div class="row">${SIZES.filter((size) => drawn(scene, size)).map((size) => cell(scene, size)).join("")}</div>`).join("")}`).join("")}
<h2>Map</h2><h3>The Abandoned School</h3><a class="map" href="map-School.html"><iframe src="map-School.html" loading="lazy" tabindex="-1" title="Map"></iframe></a>
<script>const fit=()=>{for(const f of document.querySelectorAll(".row iframe"))f.style.transform="scale("+f.parentElement.clientWidth/f.width+")"};addEventListener("resize",fit);fit()</script></html>`;
}

mkdirSync(OUT, { recursive: true });
let failed = 0;
if (!filter && !onlySize) {
  for (const file of readdirSync(OUT)) if (/-\d+x\d+\.html$/.test(file)) unlinkSync(join(OUT, file));
}
if (!onlySize && (!filter || filter === "map")) {
  try {
    const map = readMap("School");
    writeFileSync(join(OUT, "map-School.html"), mapPage(map));
    console.log(`map-School.html  ${map.boxes.length} boxes, ${map.nodes.length} nodes`);
  } catch (error) {
    failed++;
    console.log(`map-School.html failed: ${error.message}`);
  }
}
if (!onlySize && filter !== "map") {
  // One process per screen size: the simulator is single-threaded.
  const codes = await Promise.all(SIZES.map((size) => new Promise((done) => {
    spawn(process.execPath, [fileURLToPath(import.meta.url), ...(filter ? [filter] : []), "--size", size.name], { stdio: "inherit" }).on("close", done);
  })));
  failed += codes.filter(Boolean).length;
}
for (const size of SIZES.filter((entry) => entry.name === onlySize)) {
  for (const scene of SCENES) {
    if ((filter && !scene.id.includes(filter)) || !drawn(scene, size)) continue;
    try {
      exportScene(scene, size);
    } catch (error) {
      failed++;
      console.log(`${scene.id}-${size.name}.html failed: ${error.stack}`);
    }
  }
}
if (!onlySize) writeFileSync(join(OUT, "index.html"), indexPage());
process.exitCode = failed ? 1 : 0;
