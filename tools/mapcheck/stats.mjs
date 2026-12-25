// Prints where the box and segment budgets go: node tools/mapcheck/stats.mjs [School|Corridor]
import { createLoader } from "./load.mjs"

const map = createLoader().data(process.argv[2] ?? "School")
const tally = new Map()
const at = ([x, y, z]) => map.rooms.find((r) => x >= r.min[0] - 0.6 && x <= r.max[0] + 0.6 && z >= r.min[2] - 0.6 && z <= r.max[2] + 0.6 && y >= r.min[1] - 0.6 && y <= r.max[1] + 0.6)?.name ?? "outside"
const add = (key, field) => {
	const row = tally.get(key) ?? { boxes: 0, segments: 0 }
	row[field]++
	tally.set(key, row)
}
const names = map.boxes.map((b) => (b.kind === "prop" || b.kind === "decal" ? at([b.cf[0], b.cf[1], b.cf[2]]) : `(${b.kind})`))
names.forEach((name) => add(name, "boxes"))
for (const segment of map.segments) add(names[segment[3] - 1], "segments")
console.table(Object.fromEntries([...tally].sort((a, b) => b[1].boxes - a[1].boxes)))
console.log(`${map.boxes.length} boxes, ${map.segments.length} segments, ${map.nodes.length} nodes, ${map.links.length} links`)
