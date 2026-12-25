// Runs the shared map modules in the Luau VM without a game around them.
import { readFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"
import { createVM, LuaTable, hostFn } from "../luau/index.mjs"
import { datatypeGlobals } from "../roblox/datatypes.mjs"

export const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..")

// The flattened copy keeps this file independent of how the VM stores its datatypes.
const EXPORT = `
local MapKit, id, maxLength = ...
local data = MapKit.Get(id)
local function v(p) return { p.X, p.Y, p.Z } end
local function all(list) local out = {} for i, p in list do out[i] = v(p) end return out end
local out = { name = data.name, boxes = {}, rooms = {}, hazards = {}, segments = {}, links = data.links,
	nodes = all(data.nodes), pickups = all(data.pickups), bottles = all(data.bottles), circles = all(data.circles),
	den = v(data.den), spawns = {}, bounds = { v(data.bounds.min), v(data.bounds.max) } }
for i, b in data.boxes do
	out.boxes[i] = { cf = { b.cf:GetComponents() }, size = v(b.size), kind = b.kind, surface = b.surface, shape = b.shape or "Block",
		solid = b.collide ~= false, hazard = b.outline == "hazard", lit = { b.lit.R, b.lit.G, b.lit.B } }
end
for i, r in data.rooms do out.rooms[i] = { name = r.name, min = v(r.min), max = v(r.max) } end
for i, h in data.hazards do out.hazards[i] = { id = h.id, kind = h.kind, pos = v(h.pos), trigger = h.trigger, noise = h.noise } end
for i, cf in data.spawns do out.spawns[i] = { v(cf.Position), v(cf.LookVector) } end
for i, s in MapKit.Segments(data, maxLength) do out.segments[i] = { v(s.a), v(s.b), s.hazard, s.box } end
return out
`

const plain = (value) => {
	if (!(value instanceof LuaTable)) return value
	const entries = [...value.entries()]
	return value.length() === entries.length ? entries.map(([, v]) => plain(v)) : Object.fromEntries(entries.map(([k, v]) => [k, plain(v)]))
}

export function createLoader() {
	const files = new Map()
	const cache = new Map()
	const waitForChild = hostFn("WaitForChild", (args) => args[0].get(args[1]))
	const folder = (parent) => {
		const node = new LuaTable()
		node.set("Parent", parent)
		node.set("WaitForChild", waitForChild)
		return node
	}
	const shared = folder()
	const maps = folder(shared)
	shared.set("Maps", maps)
	const add = (parent, name, path) => {
		const node = folder(parent)
		parent.set(name, node)
		files.set(node, path)
	}
	for (const name of ["Config", "MapKit", "Nav"]) add(shared, name, `src/shared/${name}.luau`)
	for (const name of ["School", "Corridor"]) add(maps, name, `src/shared/Maps/${name}.luau`)

	const load = (node) => {
		if (!cache.has(node)) {
			const path = files.get(node)
			const vm = createVM({ globals: { ...globals, script: node } })
			cache.set(node, vm.call(vm.compile(readFileSync(join(root, path), "utf8"), path), [])[0])
		}
		return cache.get(node)
	}
	const globals = { ...datatypeGlobals({ now: () => 0, freshSeed: () => 1 }), require: hostFn("require", (args) => load(args[0])) }

	return {
		run(source, args = []) {
			const vm = createVM({ globals })
			return vm.call(vm.compile(source, "=mapcheck"), args)
		},
		module: (name) => load(shared.get(name) ?? maps.get(name)),
		data(id, maxLength = 7) {
			return plain(this.run(EXPORT, [this.module("MapKit"), id, maxLength])[0])
		},
	}
}
