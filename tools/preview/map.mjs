// preview/map-<id>.html: the arena as an orbitable model next to a floor plan of everything the map data declares.
import { inlineJson, GL_SOURCE } from "./page.mjs";
import { escapeHtml } from "./html.mjs";

const SHAPES = { Wedge: "Wedge", Cylinder: "Cylinder" };
const f = (value) => Number(value.toFixed(2));

function hull(points) {
  const sorted = [...points].sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  const turn = (o, a, b) => (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]);
  const half = (list) => {
    const out = [];
    for (const p of list) {
      while (out.length > 1 && turn(out.at(-2), out.at(-1), p) <= 0) out.pop();
      out.push(p);
    }
    return out.slice(0, -1);
  };
  return [...half(sorted), ...half(sorted.reverse())];
}

function corners({ cf, size }) {
  const out = [];
  for (const a of [-0.5, 0.5]) for (const b of [-0.5, 0.5]) for (const c of [-0.5, 0.5]) {
    const local = [a * size[0], b * size[1], c * size[2]];
    out.push([0, 1, 2].map((r) => cf[r] + cf[3 + r * 3] * local[0] + cf[4 + r * 3] * local[1] + cf[5 + r * 3] * local[2]));
  }
  return out;
}

// Floor heights, taken from the rooms and merged when closer than a tall step.
function storeys(map) {
  const heights = [...new Set([...map.rooms.map((r) => r.min[1]), ...map.nodes.map((n) => n[1])].map(Math.round))].sort((a, b) => a - b);
  const levels = [];
  for (const y of heights) {
    const count = map.nodes.filter((n) => Math.abs(n[1] - y) < 1.5).length;
    if (levels.length && y - levels.at(-1).y < 6) {
      if (count > levels.at(-1).count) levels[levels.length - 1] = { y, count };
    } else levels.push({ y, count });
  }
  return levels.filter((level) => level.count > 0).map((level) => level.y);
}

function islands(map) {
  const group = map.nodes.map((_, i) => i);
  const root = (i) => (group[i] === i ? i : (group[i] = root(group[i])));
  for (const [a, b] of map.links) if (map.nodes[a - 1] && map.nodes[b - 1]) group[root(a - 1)] = root(b - 1);
  return new Set(group.map((_, i) => root(i))).size;
}

const FILL = { floor: "#15181a", wall: "#8e8b80", prop: "#3a3f40", ramp: "#23383b", decal: "#1c2224" };

function plan(map, y, next) {
  const { min, max } = map.bounds;
  const pad = 6;
  const onFloor = (p) => p[1] >= y - 3 && p[1] < next - 3;
  const out = [];
  const shapes = map.boxes.map((box) => {
    const all = corners(box);
    const low = Math.min(...all.map((c) => c[1]));
    const high = Math.max(...all.map((c) => c[1]));
    return { box, low, high, points: hull(all.map((c) => [c[0], c[2]])) };
  });
  const order = { floor: 0, decal: 1, ramp: 2, prop: 3, wall: 4 };
  for (const { box, low, high, points } of shapes.sort((a, b) => (order[a.box.kind] ?? 3) - (order[b.box.kind] ?? 3))) {
    if (box.kind === "ceiling") continue;
    const flat = box.kind === "floor" || box.kind === "decal";
    const visible = flat ? high >= y - 1.5 && high < y + 4 : box.kind === "ramp" ? high > y + 0.2 && low < y + 6 : low < y + 5 && high > y + 0.5;
    if (!visible) continue;
    const fill = flat ? `rgb(${box.lit.map((c) => Math.round((c * 0.35 + 0.03) * 255)).join(",")})` : FILL[box.kind];
    const edge = box.outline === "hazard" ? ` stroke="#ffb000"` : box.kind === "prop" ? ` stroke="#5a605f"` : "";
    out.push(`<polygon points="${points.map((p) => p.map(f).join(",")).join(" ")}" fill="${fill}"${edge}><title>${box.index} ${box.kind} ${box.surface}</title></polygon>`);
  }
  for (const room of map.rooms) {
    if (room.min[1] > y + 3 || room.max[1] < y + 1) continue;
    out.push(`<text class="room" x="${f((room.min[0] + room.max[0]) / 2)}" y="${f((room.min[2] + room.max[2]) / 2)}">${escapeHtml(room.name)}</text>`);
  }
  for (const [a, b] of map.links) {
    const p = map.nodes[a - 1];
    const q = map.nodes[b - 1];
    if (p && q && (onFloor(p) || onFloor(q))) out.push(`<path class="link" d="M${f(p[0])} ${f(p[2])}L${f(q[0])} ${f(q[2])}"/>`);
  }
  map.nodes.forEach((node, i) => onFloor(node) && out.push(`<circle class="node" cx="${f(node[0])}" cy="${f(node[2])}" r=".55"><title>node ${i + 1} (${node.map(f)})</title></circle>`));
  const mark = (cls, list, draw) => list.forEach((item, i) => {
    const p = item.pos ?? item;
    if (onFloor(p)) out.push(`<g class="${cls}" transform="translate(${f(p[0])} ${f(p[2])})">${draw(item, i)}<title>${cls} ${i + 1} (${p.slice(0, 3).map(f)})</title></g>`);
  });
  mark("circle", map.circles, () => `<circle r="16"/>`);
  mark("spawn", map.spawns, (s) => `<path d="M0 0L${f(-s[5] * 4)} ${f(-s[11] * 4)}"/><circle r="1.1"/>`);
  mark("pickup", map.pickups, () => `<path d="M0-1.3L1.3 0L0 1.3L-1.3 0Z"/>`);
  mark("bottle", map.bottles, () => `<rect x="-.55" y="-1.1" width="1.1" height="2.2"/>`);
  mark("hazard", map.hazards, (h) => `${h.trigger ? `<circle class="area" r="${h.trigger}"/>` : ""}<circle r="1"/><text y="-1.8">${escapeHtml(h.kind)}</text>`);
  mark("den", [map.den], () => `<circle r="4.2"/><text y="1">DEN</text>`);
  const box = [min[0] - pad, min[2] - pad, max[0] - min[0] + pad * 2, max[2] - min[2] + pad * 2].map(f);
  return `<figure><figcaption>Floor at ${f(y)}</figcaption><svg viewBox="${box.join(" ")}">${out.join("")}</svg></figure>`;
}

export function mapPage(map) {
  const parts = map.boxes.map((box) => [
    SHAPES[box.shape] ?? "Block", ...box.cf, ...box.size, ...box.lit, box.surface === "Glass" ? 0.35 : box.surface === "Water" ? 0.6 : 1, 0,
  ]);
  const ceilings = map.boxes.flatMap((box, i) => (box.kind === "ceiling" ? [i] : []));
  // Outline edges as hair-thin glowing sticks: the way the arena is really seen.
  const edges = (map.segments ?? []).map(({ a, b, hazard }) => {
    const d = b.map((v, i) => v - a[i]);
    const length = Math.hypot(...d) || 1;
    const x = d.map((v) => v / length);
    const helper = Math.abs(x[1]) > 0.9 ? [1, 0, 0] : [0, 1, 0];
    const cross = (p, q) => [p[1] * q[2] - p[2] * q[1], p[2] * q[0] - p[0] * q[2], p[0] * q[1] - p[1] * q[0]];
    const zRaw = cross(x, helper);
    const z = zRaw.map((v) => v / Math.hypot(...zRaw));
    const y = cross(z, x);
    return ["Block", ...a.map((v, i) => f((v + b[i]) / 2)), ...[0, 1, 2].flatMap((r) => [x[r], y[r], z[r]].map((v) => Number(v.toFixed(4)))), f(length), 0.09, 0.09, ...(hazard ? [1, 0.69, 0] : [0.55, 0.85, 0.88]), 1, 1];
  });
  const { min, max } = map.bounds;
  const centre = [(min[0] + max[0]) / 2, min[1], (min[2] + max[2]) / 2];
  const reach = Math.max(max[0] - min[0], max[2] - min[2]) * 1.12;
  const pitch = 1.02;
  const cf = [centre[0], centre[1] + Math.sin(pitch) * reach, centre[2] + Math.cos(pitch) * reach, 1, 0, 0, 0, Math.cos(pitch), Math.sin(pitch), 0, -Math.sin(pitch), Math.cos(pitch)];
  const scene = {
    camera: { cf, fov: 55, focus: reach },
    parts: [], beams: [], lights: [],
    light: { ambient: [0.42, 0.42, 0.44], sun: [0.45, 1, 0.35], sunColor: [0.75, 0.72, 0.65], fogColor: [0, 0, 0], fogStart: 5000, fogEnd: 9000, bloom: 0.3, bloomThreshold: 0.95, exposure: 0, tint: [1, 1, 1], grade: [0, 0, 0] },
  };
  const levels = storeys(map);
  const groups = islands(map);
  const counts = [
    ["boxes", map.boxes.length], ["edges", edges.length], ["nodes", map.nodes.length], ["links", map.links.length], ["separate graphs", groups],
    ["spawns", map.spawns.length], ["pickups", map.pickups.length], ["bottles", map.bottles.length], ["hazards", map.hazards.length], ["circles", map.circles.length], ["rooms", map.rooms.length],
  ];
  return `<!doctype html><html lang="en"><meta charset="utf-8"><title>${escapeHtml(map.name)}</title><style>
body{margin:0;background:#000;color:#ede6d6;font:12px/1.5 "Cascadia Mono",Consolas,monospace;display:grid;grid-template-columns:minmax(0,1.15fr) minmax(0,1fr);height:100vh}
#view{position:sticky;top:0;height:100vh;overflow:hidden}canvas{width:100%;height:100%;display:block;cursor:grab}
#tools{position:absolute;left:24px;top:20px}h1{font:700 40px/1 "Bahnschrift",Impact,sans-serif;font-stretch:80%;text-transform:uppercase;margin:0 0 10px}
label{display:block;cursor:pointer}aside{overflow:auto;padding:20px 24px}table{border-spacing:0;margin-bottom:12px}td{padding:0 14px 0 0;color:#80837e}td:first-child{color:#ede6d6;text-align:right}
.bad td{color:#ff2638!important}figure{margin:0 0 24px}figcaption{color:#80837e;border-bottom:1px solid #262828;margin-bottom:8px}svg{width:100%;display:block}
polygon{stroke-width:.12}.link{stroke:#3df5ff;stroke-width:.14;opacity:.45}.node{fill:#3df5ff}.room{fill:#ede6d6;opacity:.55;font-size:3px;text-anchor:middle}
.circle circle{fill:none;stroke:#ede6d6;stroke-width:.15;stroke-dasharray:1 1.4;opacity:.35}.spawn circle{fill:#58ffb2}.spawn path{stroke:#58ffb2;stroke-width:.35}
.pickup path{fill:#9e6eff}.bottle rect{fill:#348aff}.hazard circle{fill:#ffb000}.hazard .area{fill:#ffb00018;stroke:#ffb000;stroke-width:.1}.hazard text,.den text{font-size:2px;fill:#ffb000;text-anchor:middle}
.den circle{fill:#ff263833;stroke:#ff2638;stroke-width:.3}.den text{fill:#ff2638}
.key span{margin-right:14px}@media(max-width:900px){body{display:block}#view{height:60vh;position:relative}}
</style>
<div id="view"><canvas></canvas><div id="tools"><h1>${escapeHtml(map.name)}</h1>
<label><input type="radio" name="mode" value="lit" checked> lights on</label><label><input type="radio" name="mode" value="edges"> outlines only</label><label><input type="radio" name="mode" value="both"> both</label><label><input type="checkbox" id="roof"> ceilings</label></div></div>
<aside><table>${counts.map(([name, value]) => `<tr${name === "separate graphs" && value > 1 ? ' class="bad"' : ""}><td>${value}</td><td>${name}</td></tr>`).join("")}</table>
<p class="key"><span style="color:#58ffb2">spawn</span><span style="color:#9e6eff">pickup</span><span style="color:#348aff">bottle</span><span style="color:#ffb000">hazard</span><span style="color:#ff2638">den</span><span style="color:#3df5ff">nav</span></p>
${levels.map((y, i) => plan(map, y, levels[i + 1] ?? Infinity)).join("")}</aside>
<script>${GL_SOURCE}
const scene=${inlineJson(scene)},parts=${inlineJson(parts)},edges=${inlineJson(edges)},roof=new Set(${inlineJson(ceilings)});
const canvas=document.querySelector("canvas"),size=()=>{const k=Math.min(2,devicePixelRatio);canvas.width=canvas.clientWidth*k;canvas.height=canvas.clientHeight*k};size();
const view=createView(canvas,scene);
const show=()=>{const mode=document.querySelector("[name=mode]:checked").value,top=document.getElementById("roof").checked;
const solid=parts.filter((p,i)=>top||!roof.has(i)).map(p=>mode==="edges"?p.with(16,0).with(17,0).with(18,0).with(19,1):p);
view.setParts(mode==="lit"?solid:[...solid,...edges]);view.redraw()};
document.getElementById("tools").addEventListener("change",show);addEventListener("resize",()=>{size();view.redraw()});
const wanted=new URLSearchParams(location.search).get("mode");if(wanted)document.querySelector("[value="+wanted+"]").checked=true;show();
if(window!==top)setTimeout(()=>{const still=new Image();still.src=canvas.toDataURL("image/jpeg",.9);still.style.cssText="width:100%;height:100%";canvas.replaceWith(still);view.release()},300);
</script></html>`;
}
