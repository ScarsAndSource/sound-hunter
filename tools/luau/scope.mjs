// Resolves names. After analyze(ast): every Name node has `ref` (a Local, or null for a global), every Function/Chunk
// node has `info` (upvalues, parent), and declarations carry their Local objects.
export class Local {
	constructor(name, kind, decl, fn, id, depth) {
		this.name = name
		this.kind = kind // local | param | self | function | loop
		this.line = decl.line
		this.col = decl.col
		this.fn = fn
		this.id = id
		this.depth = depth
		this.writes = 0
		this.reads = 0
		this.captured = false
		this.values = [] // expressions assigned to it; null stands for "could be anything"
		this.scope = null
	}
}

class Scope {
	constructor(parent, fn) {
		this.parent = parent
		this.fn = fn
		this.names = new Map()
		this.all = []
		this.active = parent && parent.fn === fn ? parent.active : 0
	}
}

export function analyze(ast) {
	const result = { ast, locals: [], globals: [], functions: [], duplicates: [], scopes: [], maxLocals: [] }
	let scope = null
	let fn = null

	const open = () => {
		scope = new Scope(scope, fn)
		result.scopes.push(scope)
	}
	const close = () => {
		scope = scope.parent
	}
	const declare = (decl, kind) => {
		const local = new Local(decl.name, kind, decl, fn, result.locals.length, 0)
		local.scope = scope
		const before = scope.names.get(decl.name)
		if (before && decl.name !== "_" && kind !== "self") result.duplicates.push({ local, before })
		scope.names.set(decl.name, local)
		scope.all.push(local)
		result.locals.push(local)
		decl.local = local
		if (++scope.active > 200 && !fn.tooMany) {
			fn.tooMany = decl
			result.maxLocals.push(decl)
		}
		return local
	}
	const lookup = (name) => {
		for (let s = scope; s; s = s.parent) {
			const local = s.names.get(name)
			if (local) return local
		}
		return null
	}
	const touch = (local) => {
		if (local.fn === fn) return
		local.captured = true
		for (let f = fn; f !== local.fn; f = f.parent) f.upvalues.add(local)
	}

	const func = (node, isChunk) => {
		const info = { id: result.functions.length, parent: fn, node, upvalues: new Set(), calls: [], iterates: [], isChunk }
		node.info = info
		result.functions.push(info)
		const outerFn = fn
		fn = info
		open()
		for (const p of node.params) declare(p, p.implicit ? "self" : "param").values.push(null)
		statements(node.body)
		close()
		fn = outerFn
	}
	const block = (body) => {
		open()
		statements(body)
		close()
	}
	const statements = (body) => {
		for (const s of body) statement(s)
	}
	const write = (target, value) => {
		if (target.type === "Name") {
			const local = lookup(target.name)
			target.ref = local
			target.written = true
			if (local) {
				local.writes++
				local.values.push(value)
				touch(local)
			} else result.globals.push({ node: target, write: true, scope, fn })
		} else expr(target)
	}
	// The expression feeding variable number i (a call stands for its first result), or null for a later result.
	const source = (exprs, i) => {
		if (i < exprs.length) return exprs[i]
		return exprs.length && isMulti(exprs[exprs.length - 1]) ? null : { type: "Nil" }
	}
	const statement = (s) => {
		s.scope = scope
		switch (s.type) {
			case "Local":
				s.exprs.forEach(expr)
				s.vars.forEach((v, i) => declare(v, "local").values.push(source(s.exprs, i)))
				break
			case "LocalFunction":
				declare(s.variable, "function").values.push(s.func)
				func(s.func)
				break
			case "FunctionStat":
				write(s.target, s.func)
				func(s.func)
				break
			case "Assign":
				s.exprs.forEach(expr)
				s.targets.forEach((t, i) => write(t, source(s.exprs, i)))
				break
			case "CompoundAssign":
				expr(s.target)
				expr(s.value)
				if (s.target.type === "Name") {
					if (s.target.ref) {
						s.target.ref.reads-- // "x += 1" alone does not count as using x
						write(s.target, { type: s.op === ".." ? "Concat" : "Binary", op: s.op, left: s.target, right: s.value })
					} else result.globals.push({ node: s.target, write: true, scope, fn })
				}
				break
			case "CallStat": expr(s.call); break
			case "Do": block(s.body); break
			case "While":
				expr(s.cond)
				block(s.body)
				break
			case "Repeat":
				open()
				statements(s.body)
				s.bodyScope = scope
				expr(s.cond)
				close()
				break
			case "If":
				for (const c of s.clauses) {
					expr(c.cond)
					block(c.body)
				}
				if (s.orelse) block(s.orelse)
				break
			case "NumericFor":
				expr(s.from)
				expr(s.to)
				if (s.step) expr(s.step)
				open()
				declare(s.variable, "loop").values.push({ type: "Number", value: 0 })
				statements(s.body)
				close()
				break
			case "GenericFor":
				s.exprs.forEach(expr)
				fn.iterates.push(s.exprs[0])
				open()
				for (const v of s.vars) declare(v, "loop").values.push(null)
				statements(s.body)
				close()
				break
			case "Return": s.exprs.forEach(expr); break
			case "TypeFunction": break
			case "TypeAlias": break
		}
	}
	const expr = (e) => {
		switch (e.type) {
			case "Name": {
				const local = lookup(e.name)
				e.ref = local
				if (local) {
					local.reads++
					touch(local)
				} else result.globals.push({ node: e, write: false, scope, fn })
				break
			}
			case "Function": func(e); break
			case "Paren": case "Cast": expr(e.expr); break
			case "Index":
				expr(e.object)
				expr(e.key)
				break
			case "Call":
				expr(e.func)
				e.args.forEach(expr)
				fn.calls.push(e)
				break
			case "MethodCall":
				expr(e.object)
				e.args.forEach(expr)
				fn.calls.push(e)
				break
			case "Binary": case "And": case "Or":
				expr(e.left)
				expr(e.right)
				break
			case "Unary": expr(e.operand); break
			case "Table":
				for (const item of e.items) {
					if (item.key) expr(item.key)
					expr(item.value)
				}
				break
			case "IfExpr":
				expr(e.cond)
				expr(e.yes)
				expr(e.no)
				break
			case "Interpolated":
				for (const p of e.parts) if (typeof p !== "string") expr(p)
				break
		}
	}

	func(ast, true)
	ast.analysis = result
	return result
}

export const isMulti = (e) => e.type === "Call" || e.type === "MethodCall" || e.type === "Vararg"

// Calls visit(node, parent) for every statement and expression.
export function walk(node, visit, parent = null) {
	if (visit(node, parent) === false) return
	const list = (items) => {
		for (const item of items) walk(item, visit, node)
	}
	switch (node.type) {
		case "Chunk": case "Function": case "Do": list(node.body); break
		case "Local": case "Return": list(node.exprs); break
		case "LocalFunction": walk(node.func, visit, node); break
		case "FunctionStat":
			walk(node.target, visit, node)
			walk(node.func, visit, node)
			break
		case "Assign":
			list(node.targets)
			list(node.exprs)
			break
		case "CompoundAssign":
			walk(node.target, visit, node)
			walk(node.value, visit, node)
			break
		case "CallStat": walk(node.call, visit, node); break
		case "While":
			walk(node.cond, visit, node)
			list(node.body)
			break
		case "Repeat":
			list(node.body)
			walk(node.cond, visit, node)
			break
		case "If":
			for (const c of node.clauses) {
				walk(c.cond, visit, node)
				list(c.body)
			}
			if (node.orelse) list(node.orelse)
			break
		case "NumericFor":
			walk(node.from, visit, node)
			walk(node.to, visit, node)
			if (node.step) walk(node.step, visit, node)
			list(node.body)
			break
		case "GenericFor":
			list(node.exprs)
			list(node.body)
			break
		case "Paren": case "Cast": walk(node.expr, visit, node); break
		case "Index":
			walk(node.object, visit, node)
			walk(node.key, visit, node)
			break
		case "Call":
			walk(node.func, visit, node)
			list(node.args)
			break
		case "MethodCall":
			walk(node.object, visit, node)
			list(node.args)
			break
		case "Binary": case "And": case "Or":
			walk(node.left, visit, node)
			walk(node.right, visit, node)
			break
		case "Unary": walk(node.operand, visit, node); break
		case "Table":
			for (const item of node.items) {
				if (item.key) walk(item.key, visit, node)
				walk(item.value, visit, node)
			}
			break
		case "IfExpr":
			walk(node.cond, visit, node)
			walk(node.yes, visit, node)
			walk(node.no, visit, node)
			break
		case "Interpolated":
			for (const p of node.parts) if (typeof p !== "string") walk(p, visit, node)
	}
}
