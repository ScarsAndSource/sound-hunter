// Cuts the ground-floor plan out of the real map (src/shared/Maps/School.luau) and writes web/js/school.js.
// Run it again whenever the map changes:   node tools/keyart/plan.mjs
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { createVM } from "../luau/index.mjs";
import { hostFn, LuaTable } from "../luau/runtime.mjs";
import { datatypeGlobals } from "../roblox/datatypes.mjs";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const vm = createVM({ globals: datatypeGlobals({ now: () => 0, freshSeed: () => 1 }) });
let kit;
const run = (path) => vm.call(vm.compile(readFileSync(join(root, path), "utf8"), path, { script: LuaTable.from({ Parent: LuaTable.from({ Parent: LuaTable.from({ MapKit: "MapKit" }) }) }), require: hostFn("require", () => [kit]) }))[0];
kit = run("src/shared/MapKit.luau");
const map = run("src/shared/Maps/School.luau");
const list = (t) => Array.from({ length: t.length() }, (_, i) => t.get(i + 1));

const CUT = 4; // the height a surveyor would cut at
const walls = [], props = [];
for (const box of list(map.get("boxes"))) {
	const kind = box.get("kind"), cf = box.get("cf"), s = box.get("size");
	if (!["wall", "prop", "ramp"].includes(kind) || box.get("outline") === false && kind === "prop") continue;
	const h = [s.x / 2, s.y / 2, s.z / 2], R = [[cf.r00, cf.r01, cf.r02], [cf.r10, cf.r11, cf.r12], [cf.r20, cf.r21, cf.r22]];
	const up = [0, 1, 2].findIndex((i) => Math.abs(R[1][i]) > 0.99);
	const ey = h.reduce((a, v, i) => a + Math.abs(R[1][i]) * v, 0), y0 = cf.y - ey, y1 = cf.y + ey;
	if (up < 0 && kind !== "ramp") continue;
	const [a, b] = (up < 0 ? [0, 2] : [0, 1, 2].filter((i) => i !== up));
	const at = (u, v) => [cf.x + R[0][a] * h[a] * u + R[0][b] * h[b] * v, cf.z + R[2][a] * h[a] * u + R[2][b] * h[b] * v];
	const shape = { a, b, h, R, cf, corners: [at(-1, -1), at(1, -1), at(1, 1), at(-1, 1)] };
	if (kind === "wall" ? y0 < CUT && y1 > CUT : y0 < 6 && y1 > 1.2 && y0 > -1 && Math.min(h[a], h[b]) > 0.35 && Math.max(h[a], h[b]) > 0.8) (kind === "wall" ? walls : props).push(shape);
}
const inside = (w, x, z) => {
	const dx = x - w.cf.x, dz = z - w.cf.z, u = dx * w.R[0][w.a] + dz * w.R[2][w.a], v = dx * w.R[0][w.b] + dz * w.R[2][w.b];
	return Math.abs(u) < w.h[w.a] - 0.03 && Math.abs(v) < w.h[w.b] - 0.03;
};
const n1 = (v) => Math.round(v * 10) / 10, segs = [], seen = new Set();
const trace = (shapes, faint) => {
	for (const s of shapes) for (let i = 0; i < 4; i++) {
		const [p, q] = [s.corners[i], s.corners[(i + 1) % 4]], L = Math.hypot(q[0] - p[0], q[1] - p[1]);
		const fine = Math.max(1, Math.ceil(L / 0.5)), hidden = (t) => { const x = p[0] + (q[0] - p[0]) * t, z = p[1] + (q[1] - p[1]) * t; return shapes.some((o) => o !== s && inside(o, x, z)) || (faint && walls.some((o) => inside(o, x, z))); };
		let from = null;
		for (let k = 0; k <= fine; k++) {
			const open = k < fine && !hidden((k + 0.5) / fine);
			if (open && from === null) from = k;
			if ((!open || (k - from) * L / fine >= 5) && from !== null) {
				const e = [from, k].flatMap((t) => [p[0] + (q[0] - p[0]) * t / fine, p[1] + (q[1] - p[1]) * t / fine]).map(n1);
				const key = [e.slice(0, 2).join(), e.slice(2).join()].sort().join("|");
				if (!seen.has(key) && Math.hypot(e[2] - e[0], e[3] - e[1]) > 0.3) { seen.add(key); segs.push(faint ? [...e, 1] : e); }
				from = open ? k : null;
			}
		}
	}
};
trace(walls, false); trace(props, true);
const nodes = list(map.get("nodes")), keep = new Map();
nodes.forEach((p, i) => { if (p.y < 5) keep.set(i + 1, keep.size); });
const data = {
	rooms: list(map.get("rooms")).filter((r) => r.get("min").y < 5).map((r) => [r.get("name"), n1(r.get("min").x), n1(r.get("min").z), n1(r.get("max").x), n1(r.get("max").z)]),
	segs,
	nodes: nodes.filter((p) => p.y < 5).map((p) => [n1(p.x), n1(p.z)]),
	links: list(map.get("links")).map((l) => [l.get(1), l.get(2)]).filter(([a, b]) => keep.has(a) && keep.has(b)).map(([a, b]) => [keep.get(a), keep.get(b)]),
	den: [n1(map.get("den").x), n1(map.get("den").z)],
};
writeFileSync(join(root, "web", "js", "school.js"), `// Written by tools/keyart/plan.mjs from src/shared/Maps/School.luau. Do not edit.\n(window.SH = window.SH || {}).school = ${JSON.stringify(data)};\n`);
console.log(`${walls.length} walls, ${props.length} props, ${segs.length} lines, ${data.nodes.length} nodes, ${data.links.length} links`);
