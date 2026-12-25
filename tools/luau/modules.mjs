// Checks across files: does `S.Map:Sees(...)` or `Config.Body.RootHeight` really exist, and is it called with the right punctuation?
//
// `resolve(expr)` answers "which known object is this": a module, a class instance, a table literal inside a module, the
// Services registry, or a place in the instance tree. Anything it cannot prove is left alone, so silence is the default.
import { readFileSync, existsSync } from "node:fs"
import { join } from "node:path"
import { walk } from "./scope.mjs"

const strip = (e) => {
	while (e && (e.type === "Paren" || e.type === "Cast")) e = e.expr
	return e
}
const isGlobal = (e, name) => e.type === "Name" && !e.ref && e.name === name

export class Project {
	// files: Map of "src/shared/Net.luau" -> analysed AST
	constructor(root, files) {
		this.root = root
		this.files = files
		this.places = new Map() // instance path such as "ReplicatedStorage/Shared" -> folder under root
		this.registry = {}
		this.exports = new Map()
		this.memo = new Map()
		this.busy = new Set()
		const project = join(root, "default.project.json")
		if (existsSync(project)) this.readTree(JSON.parse(readFileSync(project, "utf8")).tree, "")
		for (const [file, ast] of files) {
			ast.file = file
			walk(ast, (n) => {
				if (n.type === "Function" && n.info) n.info.file = file
				if (n.type === "Name") n.file = file
			})
		}
		for (const ast of files.values()) this.findObjects(ast)
		for (const ast of files.values()) this.collectWrites(ast)
		this.memo.clear()
		this.registry.server = this.readOrder("src/server/Main.server.luau", (name) => `src/server/Services/${name}.luau`)
		this.registry.client = this.readOrder("src/client/Main.client.luau", (name, folder) => (folder ? `src/client/${folder}/${name}.luau` : `src/client/${name}.luau`))
		this.memo.clear()
		// Members may only become visible once the registry is known (S.Hud.Extra = 1).
		for (const ast of files.values()) this.collectWrites(ast)
		this.memo.clear()
	}

	readTree(node, path) {
		for (const [name, child] of Object.entries(node)) {
			if (name.startsWith("$")) continue
			const at = path ? `${path}/${name}` : name
			if (child.$path) this.places.set(at, child.$path)
			this.readTree(child, at)
		}
	}

	// Main keeps the services in a table called ORDER: plain names, or { "Name", root.Folder }.
	readOrder(file, locate) {
		const names = new Map()
		const ast = this.files.get(file)
		const order = ast?.analysis.locals.find((l) => l.name === "ORDER")?.values[0]
		if (order?.type !== "Table") return null
		for (const item of order.items) {
			if (item.value.type === "String") names.set(item.value.value, locate(item.value.value))
			else if (item.value.type === "Table") {
				const [name, folder] = item.value.items.map((i) => i.value)
				names.set(name.value, locate(name.value, folder?.type === "Index" ? folder.key.value : null))
			}
		}
		return names
	}

	// Every constant local holding a table that has functions attached, or that the file returns, becomes an object.
	findObjects(ast) {
		const objects = new Set()
		walk(ast, (n) => {
			if (n.type === "FunctionStat" && n.target.type === "Index") {
				const base = strip(n.target.object)
				if (base.type === "Name" && base.ref) objects.add(base.ref)
				n.func.selfOf = n.target.object
			}
		})
		const last = ast.body[ast.body.length - 1]
		let returned = last?.type === "Return" && last.exprs.length === 1 ? strip(last.exprs[0]) : null
		if (returned?.type === "Call" && returned.func.type === "Index" && returned.func.key.value === "freeze") returned = strip(returned.args[0])
		if (returned?.type === "Name" && returned.ref) objects.add(returned.ref)
		for (const local of objects) {
			const value = strip(local.values[0])
			if (local.writes > 0 || value?.type !== "Table") continue
			local.object = this.makeObject(value, local.name, ast.file)
			local.object.isExport = returned?.type === "Name" && returned.ref === local
		}
		if (returned?.type === "Table") this.exports.set(ast.file, this.makeObject(returned, moduleName(ast.file), ast.file))
		else if (returned?.type === "Name" && returned.ref?.object) this.exports.set(ast.file, returned.ref.object)
	}

	makeObject(node, name, file) {
		if (node.object) return node.object
		const object = { kind: "object", name, file, members: new Map(), open: false }
		node.object = object
		this.addLiteral(object, node, file)
		return object
	}
	addLiteral(object, node) {
		for (const item of node.items) {
			if (item.kind === "list" || item.key.type !== "String") object.open = true
			else this.addMember(object, item.key.value, item.value, false)
		}
	}
	addMember(object, name, value, method) {
		let member = object.members.get(name)
		if (!member) object.members.set(name, (member = { values: [], func: null, method: false }))
		if (value === null) member.values.push(null)
		else if (!member.values.includes(value)) member.values.push(value)
		const v = value && strip(value)
		if (v?.type === "Function") {
			member.func = v
			member.method = method
		}
	}

	collectWrites(ast) {
		this.again = false
		this.walkWrites(ast)
		if (this.again) this.walkWrites(ast)
	}
	walkWrites(ast) {
		walk(ast, (n) => {
			if (n.type === "FunctionStat") this.write(n.target, n.func, n.method)
			else if (n.type === "Assign") n.targets.forEach((t, i) => this.write(t, n.exprs.length === n.targets.length ? n.exprs[i] : null, false))
			else if (n.type === "Call" && isGlobal(n.func, "setmetatable") && n.args.length === 2) {
				const target = strip(n.args[0])
				// setmetatable(x, { __index = Base }): Base may call methods that only its descendants have.
				const inherited = strip(n.args[1])
				if (inherited.type === "Table") {
					const base = this.resolve(inherited.items.find((i) => i.key?.value === "__index")?.value)
					if (base?.kind === "object") base.open = true
				}
				const meta = this.resolve(n.args[1])
				if (target.type === "Table" && meta?.kind === "object") this.addLiteral(meta, target)
				else if (target.type === "Name") {
					const literal = target.ref && target.ref.writes === 0 ? strip(target.ref.values[0]) : null
					if (meta?.kind === "object" && literal?.type === "Table" && !target.ref.object) {
						// local self = { ... } return setmetatable(self, Class): later writes to `self` are writes to the instance.
						this.addLiteral(meta, literal)
						target.ref.object = meta
						for (const [e, r] of this.memo) if (r === null) this.memo.delete(e)
						this.again = true
						return
					}
					const object = this.resolve(target)
					if (object?.kind === "object" && object !== meta) object.open = true
				}
			} else if (n.type === "Call" && n.func.type === "Index" && n.func.object.type === "Name" && n.func.object.name === "table" && !n.func.object.ref && n.args[0]) {
				const object = this.resolve(n.args[0])
				if (object?.kind === "object" && !["freeze", "isfrozen", "clone"].includes(n.func.key.value)) object.open = true
			}
		})
	}
	write(target, value, method) {
		if (target.type !== "Index") return
		const object = this.resolve(target.object)
		if (object?.kind !== "object") return
		if (target.key.type !== "String") object.open = true
		else this.addMember(object, target.key.value, value, method)
	}

	resolve(e) {
		e = strip(e)
		if (!e) return null
		if (this.memo.has(e)) return this.memo.get(e)
		if (this.busy.has(e)) return null
		this.busy.add(e)
		const r = this.lookup(e) ?? null
		this.busy.delete(e)
		this.memo.set(e, r)
		return r
	}
	// All the known values agree; nil does not count.
	common(values) {
		let result = null
		for (const v of values) {
			if (v === null) return null
			if (v.type === "Nil") continue
			const r = this.resolve(v)
			if (!r || (result && !sameTarget(r, result))) return null
			result = r
		}
		return result
	}

	lookup(e) {
		switch (e.type) {
			case "Table": return e.object
			case "Name": {
				if (!e.ref) return e.name === "script" ? { kind: "place", path: e.file.replace(/\.luau$/, "") } : e.name === "game" ? { kind: "game" } : null
				const l = e.ref
				if (l.object) return l.object
				if (l.kind === "param" || l.kind === "self") return l.writes ? null : this.parameter(l)
				return this.common(l.values)
			}
			case "Index": {
				const base = this.resolve(e.object)
				if (!base || e.key.type !== "String") return null
				return this.field(base, e.key.value)
			}
			case "Or": {
				const left = this.resolve(e.left)
				return left ?? null
			}
			case "MethodCall": {
				const base = this.resolve(e.object)
				if (!base) return null
				const name = e.args[0]?.type === "String" ? e.args[0].value : null
				if (base.kind === "game") return e.name === "GetService" && name ? this.place(name) : null
				if (base.kind === "place") return (e.name === "WaitForChild" || e.name === "FindFirstChild") && name ? this.child(base, name) : null
				return base.kind === "object" ? this.returned(base.members.get(e.name)) : null
			}
			case "Call": {
				const f = strip(e.func)
				if (isGlobal(f, "require")) {
					const arg = strip(e.args[0])
					const path = arg?.type === "String" ? arg.value : this.resolve(arg)?.path
					return path ? this.exports.get(path + ".luau") ?? this.exports.get(path + "/init.luau") : null
				}
				if (isGlobal(f, "setmetatable")) {
					const meta = this.resolve(e.args[1])
					return meta?.kind === "object" ? meta : null
				}
				if (f.type === "Index" && f.object.type === "Name" && !f.object.ref && f.object.name === "table" && f.key.value === "freeze") return this.resolve(e.args[0])
				if (f.type === "Name" && f.ref) return this.returned({ func: strip(f.ref.values[0]), values: f.ref.values })
				if (f.type === "Index" && f.key.type === "String") {
					const base = this.resolve(f.object)
					return base?.kind === "object" ? this.returned(base.members.get(f.key.value)) : null
				}
			}
		}
		return null
	}

	parameter(l) {
		const f = l.fn.node
		const at = f.params.findIndex((p) => p.local === l)
		if (at === 0 && l.name === "self" && f.selfOf) return this.resolve(f.selfOf)
		// function X:Init(Services)
		if (at === 1 && /[:.]Init$/.test(f.name ?? "")) {
			const side = /^src\/(server|client)\//.exec(l.fn.file ?? "")?.[1]
			if (side && this.registry[side]) return { kind: "registry", side }
		}
		return null
	}

	field(base, name) {
		if (base.kind === "place") return name === "Parent" ? this.parent(base) : this.child(base, name)
		if (base.kind === "game") return this.place(name)
		if (base.kind === "registry") {
			const file = this.registry[base.side].get(name)
			return file ? this.exports.get(file) : null
		}
		const member = base.members.get(name)
		if (!member || member.func) return null
		// A table literal held by a module is checked too, as long as nothing else is ever stored there.
		if (member.values.length === 1 && member.values[0]) {
			const v = strip(member.values[0])
			if (v.type === "Table") {
				if (v.items.length === 0) return null
				return this.makeObject(v, `${base.name}.${name}`, base.file)
			}
		}
		return this.common(member.values)
	}
	returned(member) {
		const f = member?.func
		if (f?.type !== "Function" || member.values.length !== 1) return null
		const values = []
		walk(f, (n) => {
			if (n !== f && n.type === "Function") return false
			if (n.type === "Return") values.push(n.exprs.length === 1 ? n.exprs[0] : null)
			return true
		})
		return values.length ? this.common(values) : null
	}

	place(path) {
		return { kind: "place", virtual: path, path: this.places.get(path) }
	}
	child(base, name) {
		if (!base.path) return this.place(`${base.virtual}/${name}`)
		return { kind: "place", path: `${base.path}/${name}` }
	}
	parent(base) {
		if (!base.path || !base.path.includes("/")) return null
		const path = base.path.replace(/\/[^/]+$/, "")
		return path === "src" ? null : { kind: "place", path }
	}

	// ---- reports ----

	check(file) {
		const ast = this.files.get(file)
		const found = []
		const report = (node, severity, rule, message) => found.push({ filename: file, line: node.opLine ?? node.line, column: node.opCol ?? node.col ?? 1, severity, rule, message })
		const targets = new Set()
		walk(ast, (n) => {
			if (n.type === "Assign") n.targets.forEach((t) => targets.add(t))
			else if (n.type === "FunctionStat") targets.add(n.target)
			else if (n.type === "Call") this.checkCall(n, report)
			else if (n.type === "MethodCall") {
				const base = this.resolve(n.object)
				if (base?.kind !== "object") return
				const member = this.member(base, n.name, n, report)
				const f = member?.func
				if (!f || member.values.length !== 1) return
				if (!member.method && !takesSelf(f)) report(n, "error", "method-call", `${base.name}.${n.name} is defined with '.', but called with ':'`)
				else this.arity(n, f, n.args, 1, `${base.name}:${n.name}`, report)
			} else if (n.type === "Index" && n.key.type === "String" && !targets.has(n)) {
				const base = this.resolve(n.object)
				if (base?.kind === "object") this.member(base, n.key.value, n, report)
				else if (base?.kind === "registry" && !this.registry[base.side].has(n.key.value)) {
					report(n, "error", "unknown-service", `there is no ${base.side} service '${n.key.value}' in Main${suggest(n.key.value, this.registry[base.side].keys())}`)
				}
			}
		})
		return found
	}

	member(base, name, node, report) {
		const member = base.members.get(name)
		if (member || base.open || name.startsWith("__")) return member
		report(node, "error", "unknown-member", `${base.name} has no member '${name}' (${base.file})${suggest(name, base.members.keys())}`)
		return null
	}

	checkCall(n, report) {
		const f = strip(n.func)
		if (isGlobal(f, "require") && n.args.length === 1) {
			const arg = strip(n.args[0])
			const path = arg.type === "String" ? arg.value : this.resolve(arg)?.path
			if (path && !this.files.has(path + ".luau") && !this.files.has(path + "/init.luau") && !existsSync(join(this.root, path + ".luau"))) {
				report(n, "error", "unknown-module", `require target ${path}.luau does not exist`)
			}
			return
		}
		if (f.type === "Name" && f.ref && f.ref.writes === 0 && f.ref.values.length === 1) {
			const target = f.ref.values[0] && strip(f.ref.values[0])
			if (target?.type === "Function") this.arity(n, target, n.args, 0, f.name, report)
			return
		}
		if (f.type !== "Index" || f.key.type !== "String") return
		const base = this.resolve(f.object)
		if (base?.kind !== "object") return
		const member = base.members.get(f.key.value)
		if (!member?.func || member.values.length !== 1) return
		const label = `${base.name}.${f.key.value}`
		const first = n.args[0] && strip(n.args[0])
		if (member.method && !(first && (this.resolve(first) === base || (first.type === "Name" && first.name === "self")))) {
			const self = member.func.params[0].local
			const harmless = self.reads === 0 && member.func.params.length === 1 && !member.func.vararg
			if (!harmless) report(n, "error", "method-call", `${base.name}:${f.key.value} is defined with ':', but called with '.'`)
		} else this.arity(n, member.func, n.args, 0, label, report)
	}
	arity(node, f, args, hidden, label, report) {
		if (f.vararg) return
		const last = args[args.length - 1]
		const open = last && (last.type === "Call" || last.type === "MethodCall" || last.type === "Vararg")
		const count = args.length + hidden - (open ? 1 : 0)
		if (count > f.params.length) report(node, "warning", "extra-arguments", `${label} takes ${f.params.length - hidden} argument${f.params.length - hidden === 1 ? "" : "s"}, got ${args.length}`)
	}
}

const takesSelf = (f) => f.vararg || f.params[0]?.name === "self" || f.params[0]?.name === "_self" || f.params[0]?.name === "_"
const sameTarget = (a, b) => a === b || (a.kind === b.kind && a.kind !== "object" && a.path === b.path && a.virtual === b.virtual && a.side === b.side)
const moduleName = (file) => file.split("/").pop().replace(/\.luau$/, "")

function suggest(name, candidates) {
	let best = null
	let bestScore = 3
	for (const c of candidates) {
		const d = c.toLowerCase() === name.toLowerCase() ? 0 : editDistance(name, c, bestScore)
		if (d < bestScore && d < name.length / 2) {
			best = c
			bestScore = d
		}
	}
	return best ? `; did you mean '${best}'?` : ""
}
function editDistance(a, b, limit) {
	if (Math.abs(a.length - b.length) >= limit) return limit
	let row = Array.from({ length: b.length + 1 }, (_, i) => i)
	for (let i = 1; i <= a.length; i++) {
		const next = [i]
		for (let j = 1; j <= b.length; j++) next[j] = Math.min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1))
		row = next
	}
	return row[b.length]
}
