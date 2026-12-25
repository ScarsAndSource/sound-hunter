// Draws docs/map-plan.svg: both storeys of the school, etched in bone on black.
// Usage: node tools/mapcheck/plan.mjs [--nodes]   (--nodes writes a debug plan with waypoint numbers to the path given next)
import { writeFileSync } from "node:fs"
import { join } from "node:path"
import { createLoader, root } from "./load.mjs"

const debugAt = process.argv.indexOf("--nodes")
const debug = debugAt > 0
const map = createLoader().data("School")

const SCALE = 8
const BONE = "#ede6d6", ASH = "#80837e", SOOT = "#262828", AMBER = "#ffb000", RED = "#ff2638"
const f = (n) => Math.round(n * 10) / 10
const out = []

const plans = [
	{ y: 0, title: "GROUND", x: 60, z: 200, from: [-95, -75], to: [95, 75] },
	{ y: 16, title: "UPPER", x: 1720, z: 200, from: [-95, -75], to: [27, 75] },
]

const corner = (box, sx, sy, sz) => {
	const [x, y, z, a, b, c, d, e, g, h, i, j] = box.cf
	const [lx, ly, lz] = [(box.size[0] / 2) * sx, (box.size[1] / 2) * sy, (box.size[2] / 2) * sz]
	return [x + a * lx + b * ly + c * lz, y + d * lx + e * ly + g * lz, z + h * lx + i * ly + j * lz]
}
const corners = (box) => [-1, 1].flatMap((x) => [-1, 1].flatMap((y) => [-1, 1].map((z) => corner(box, x, y, z))))
const hull = (points) => {
	const p = [...points].sort((a, b) => a[0] - b[0] || a[1] - b[1])
	const cross = (o, a, b) => (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
	const half = (list) => {
		const h = []
		for (const q of list) {
			while (h.length > 1 && cross(h.at(-2), h.at(-1), q) <= 1e-6) h.pop()
			h.push(q)
		}
		return h.slice(0, -1)
	}
	return [...half(p), ...half([...p].reverse())]
}

const ROOM_LABELS = {
	"Locker Hall": [-28, -25.4], "South Corridor": [-32, 21.3], "East Corridor": [41, 9, -90], "Backstage": [42.6, 53, -90], "Stage": [31.6, 47, -90],
	"Upper Corridor": [-68, -24.8], "Gallery": [-66, 20.8], "Gymnasium": [-20, 44], "Entrance Hall": [-72, 50.5], "Stair Hall": [-69, 11],
	"Boiler Room": [-11, -3], "Showers": [-35.4, -15], "Library": [-54, -61.6], "Form Room": [-27, -56], "Science Lab": [7.4, -37], "Music Room": [47, -38],
	"Cloakroom": [83.2, -38], "Sick Bay": [19, -3], "Canteen": [74.5, 9], "Kitchen": [71, 37.6], "Scenery Dock": [74, 63],
	"Geography": [-26, -41], "Art Room": [7, -39], "Staff Room": [-42, 9], "Head's Office": [-11, 9.6],
}

out.push(`<defs>
<pattern id="wood" width="100" height="14" patternUnits="userSpaceOnUse"><path d="M0 .5H100M34 .5V14.5" stroke="${BONE}" stroke-opacity=".085" stroke-width="1" fill="none"/></pattern>
<pattern id="tile" width="28" height="28" patternUnits="userSpaceOnUse"><path d="M0 .5H28M.5 0V28" stroke="${BONE}" stroke-opacity=".055" stroke-width="1" fill="none"/></pattern>
<pattern id="carpet" width="8" height="8" patternUnits="userSpaceOnUse" patternTransform="rotate(28)"><circle cx="2" cy="2" r=".9" fill="${BONE}" fill-opacity=".2"/></pattern>
<pattern id="water" width="34" height="9" patternUnits="userSpaceOnUse"><path d="M0 4.5q8.5-5 17 0t17 0" stroke="${BONE}" stroke-opacity=".42" stroke-width="1" fill="none"/></pattern>
<pattern id="metal" width="7" height="7" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><path d="M0 .5H7" stroke="${BONE}" stroke-opacity=".3" stroke-width="1"/></pattern>
</defs>`)
out.push(`<rect width="100%" height="100%" fill="#000"/>`)

for (const plan of plans) {
	const X = (x) => f(plan.x + (x - plan.from[0]) * SCALE)
	const Z = (z) => f(plan.z + (z - plan.from[1]) * SCALE)
	const path = (points) => `M${points.map(([x, z]) => `${X(x)} ${Z(z)}`).join("L")}Z`
	const here = (y) => y >= plan.y - 0.2 && y < plan.y + 9
	const flat = (box) => hull(corners(box).map(([x, , z]) => [x, z]))

	// Floors, each surface with its own engraving.
	const floors = map.boxes.filter((b) => (b.kind === "floor" || b.kind === "ramp") && corners(b).some((c) => c[1] > plan.y + 0.01 && c[1] < plan.y + 9 || Math.abs(c[1] - plan.y) < 0.01))
	for (const b of floors) {
		if (b.surface === "Concrete" || b.surface === "Glass") continue
		out.push(`<path d="${path(flat(b))}" fill="#000"/><path d="${path(flat(b))}" fill="url(#${b.surface.toLowerCase()})"/>`)
	}
	for (const b of floors.filter((b) => b.surface === "Glass")) out.push(`<path d="${path(flat(b))}" fill="${AMBER}" fill-opacity=".1" stroke="${AMBER}" stroke-width="1.4"/>`)

	// Something breathing in the boiler room.
	if (plan.y === 0) {
		for (let i = 1; i <= 8; i++) {
			out.push(`<circle cx="${X(map.den[0])}" cy="${Z(map.den[2])}" r="${i * 2.6 * SCALE}" fill="none" stroke="${RED}" stroke-opacity="${f(0.75 - i * 0.085)}" stroke-width="${i % 4 === 1 ? 2 : 1}"/>`)
		}
	}

	// Waypoints, barely there.
	const links = map.links.filter(([a, b]) => here(map.nodes[a - 1][1]) && here(map.nodes[b - 1][1]))
	out.push(`<path d="${links.map(([a, b]) => `M${X(map.nodes[a - 1][0])} ${Z(map.nodes[a - 1][2])}L${X(map.nodes[b - 1][0])} ${Z(map.nodes[b - 1][2])}`).join("")}" fill="none" stroke="${BONE}" stroke-opacity="${debug ? 0.8 : 0.28}" stroke-width="1.2" stroke-dasharray="2 7" stroke-linecap="round"/>`)

	// Furniture: the game's own outline edges, seen from above. Walls are filled in below.
	const lines = { plain: [], hazard: [] }
	for (const [a, b, hazard, index] of map.segments) {
		const box = map.boxes[index - 1]
		if (box.kind === "wall" || box.kind === "ceiling" || box.kind === "floor") continue
		if (!here(a[1]) || !here(b[1]) || Math.hypot(a[0] - b[0], a[2] - b[2]) < 0.05) continue
		if (Math.max(a[1], b[1]) > plan.y + 14) continue
		lines[hazard ? "hazard" : "plain"].push(`M${X(a[0])} ${Z(a[2])}L${X(b[0])} ${Z(b[2])}`)
	}
	out.push(`<path d="${lines.plain.join("")}" fill="none" stroke="${BONE}" stroke-opacity=".62" stroke-width="1.1" stroke-linecap="round"/>`)
	out.push(`<path d="${lines.hazard.join("")}" fill="none" stroke="${AMBER}" stroke-width="1.6" stroke-linecap="round"/>`)

	// Stage and risers.
	for (const b of floors.filter((b) => b.kind === "floor" && b.cf[1] + b.size[1] / 2 > plan.y + 0.5)) out.push(`<path d="${path(flat(b))}" fill="none" stroke="${BONE}" stroke-opacity=".7" stroke-width="1.4"/>`)
	// The hole in the art room, or the slide that fell through it.
	const hole = [[2, -69.5], [13, -69.5], [13, -43.5], [2, -43.5]]
	if (plan.y === 16) {
		out.push(`<path d="${path(hole)}" fill="#000" stroke="${AMBER}" stroke-width="2"/><path d="${path([[3, -68], [12, -68], [12, -43.5], [3, -43.5]])}" fill="url(#wood)"/>`)
		out.push(`<path d="M${X(7.5)} ${Z(-46)}V${Z(-65)}m-9 -12l9 12 9 -12" fill="none" stroke="${AMBER}" stroke-width="2"/>`)
		out.push(`<text x="${X(-12)}" y="${Z(50)}" text-anchor="middle" class="body">open to the gym below</text>`)
		out.push(`<text x="${X(-72)}" y="${Z(2)}" text-anchor="middle" class="body">stairwell</text>`)
	}

	// Walls, cut at eye level and filled solid.
	const cut = plan.y + 5
	const walls = map.boxes.filter((b) => b.kind === "wall" && b.cf[1] - b.size[1] / 2 < cut && b.cf[1] + b.size[1] / 2 > cut)
	const outer = plan.y === 16 ? map.boxes.filter((b) => b.kind === "wall" && b.cf[1] + b.size[1] / 2 > 30 && b.cf[1] - b.size[1] / 2 < 21) : walls
	out.push(`<path d="${outer.map((b) => path(flat(b))).join("")}" fill="${BONE}"/>`)

	// Bells and the rest of the hazards.
	for (const h of map.hazards.filter((h) => here(h.pos[1]))) {
		if (h.kind === "Bell") {
			for (const r of [10, 17, 24]) out.push(`<circle cx="${X(h.pos[0])}" cy="${Z(h.pos[2])}" r="${r}" fill="none" stroke="${AMBER}" stroke-width="1.5" stroke-opacity="${f(1.2 - r / 26)}"/>`)
			out.push(`<circle cx="${X(h.pos[0])}" cy="${Z(h.pos[2])}" r="4" fill="${AMBER}"/>`)
		} else if (h.kind === "Drip") {
			out.push(`<circle cx="${X(h.pos[0])}" cy="${Z(h.pos[2])}" r="3" fill="${AMBER}"/>`)
		} else {
			out.push(`<circle cx="${X(h.pos[0])}" cy="${Z(h.pos[2])}" r="${f(h.trigger * SCALE)}" fill="none" stroke="${AMBER}" stroke-width="1" stroke-opacity=".55" stroke-dasharray="1 5" stroke-linecap="round"/>`)
		}
	}

	if (debug) {
		map.nodes.forEach((n, i) => here(n[1]) && out.push(`<text x="${X(n[0])}" y="${Z(n[2])}" fill="#0ff" font-size="11" font-family="monospace">${i + 1}</text>`))
		map.spawns.forEach(([p]) => here(p[1]) && out.push(`<circle cx="${X(p[0])}" cy="${Z(p[2])}" r="6" fill="#0f0"/>`))
		map.pickups.forEach((p) => here(p[1]) && out.push(`<circle cx="${X(p[0])}" cy="${Z(p[2])}" r="5" fill="#f0f"/>`))
		map.bottles.forEach((p) => here(p[1]) && out.push(`<circle cx="${X(p[0])}" cy="${Z(p[2])}" r="4" fill="#ff0"/>`))
		map.circles.forEach((p) => here(p[1]) && out.push(`<circle cx="${X(p[0])}" cy="${Z(p[2])}" r="${16 * SCALE}" fill="none" stroke="#0f0" stroke-opacity=".4"/>`))
	}

	for (const room of map.rooms) {
		if (Math.abs(room.min[1] - plan.y) > 1) continue
		const spot = ROOM_LABELS[room.name] ?? [(room.min[0] + room.max[0]) / 2, (room.min[2] + room.max[2]) / 2]
		const turn = spot[2] ? ` transform="rotate(${spot[2]} ${X(spot[0])} ${Z(spot[1])})"` : ""
		const colour = room.name === "Boiler Room" ? RED : BONE
		out.push(`<text x="${X(spot[0])}" y="${Z(spot[1])}"${turn} text-anchor="middle" class="room" fill="${colour}">${room.name.toUpperCase().replace("'", "&#8217;")}</text>`)
	}

	const left = X(plan.from[0])
	out.push(`<text x="${left}" y="172" class="head">${plan.title}</text>`)
}

// Notes in the space under the shorter plan, hung on the same left edge.
const note = (x, y, head, body, colour = BONE) => {
	out.push(`<path d="M${x} ${y - 46}h44" stroke="${colour}" stroke-width="3"/><text x="${x}" y="${y}" class="note" fill="${colour}">${head}</text>`)
	body.forEach((line, i) => out.push(`<text x="${x}" y="${y + 30 + i * 26}" class="body">${line}</text>`))
}
const base = 1500
note(60, base, "TWO FIRE DOORS", ["Both full of broken glass.", "Everyone within 60 studs hears you."], AMBER)
note(560, base, "THE BOILER ROOM", ["The only short cut past the glass.", "Something sleeps in it."], RED)
note(1060, base, "THE BELL", ["Rings by itself. For one second", "the whole hall is visible. So are you."], AMBER)
note(1720, base, "THE FLOOR THAT LEFT", ["The art room fell into the lab.", "You can walk down it. Quickly."])
out.push(`<path d="M60 1650h${20 * SCALE}M60 1642v16M${60 + 20 * SCALE} 1642v16" stroke="${ASH}" stroke-width="1.5" fill="none"/><text x="${76 + 20 * SCALE}" y="1657" class="body">20 studs. One second of sprinting.</text>`)

const width = 2760, height = 1710
const style = `<style>.room{font:700 25px Oswald,"Arial Narrow","Helvetica Neue Condensed",sans-serif;letter-spacing:.09em;paint-order:stroke;stroke:#000;stroke-width:9px;stroke-linejoin:round}.head{font:700 118px Oswald,"Arial Narrow",sans-serif;fill:${BONE};letter-spacing:-.02em}.note{font:700 34px Oswald,"Arial Narrow",sans-serif;letter-spacing:.02em}.body{font:400 20px "Roboto Mono",Consolas,Menlo,monospace;fill:${ASH}}</style>`
const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${width} ${height}" role="img" aria-label="Floor plans of the Abandoned School">${style}${out.join("\n")}</svg>\n`
const target = debug ? process.argv[debugAt + 1] : join(root, "docs", "map-plan.svg")
writeFileSync(target, svg)
console.log(`${target}: ${map.boxes.length} boxes, ${map.segments.length} segments, ${map.nodes.length} nodes, ${map.links.length} links`)
