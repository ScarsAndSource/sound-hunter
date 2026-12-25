// Compiles an analysed AST to JavaScript.
//
// Every Luau function becomes a factory that takes its upvalues and returns a LuaFunction with two bodies: a plain JS
// function used wherever nothing can yield, and a generator used inside coroutines. Factories sit side by side at the
// top level, so nesting does not multiply the code. Upvalues that never change after capture are passed by value;
// the others live in `{ v }` boxes.
//
// Generated code carries "\x01<line>\x02" marks. The last step turns each change of line into a real newline, which gives an
// exact map from JS stack frames back to Luau lines at no runtime cost.
import vm from "node:vm"
import { analyze, isMulti, walk } from "./scope.mjs"
import { register } from "./yields.mjs"
import * as RT from "./runtime.mjs"
import { DIRECT, NUMERIC, SINGLE, CONSTANTS, implementations } from "./stdlib.mjs"

const MUTABLE_GLOBALS = new Set(["game", "Game", "workspace", "Workspace", "script", "plugin", "shared", "_G"])
const at = (line) => `\x01${line}\x02`
const quote = (s) => JSON.stringify(s)
const isIdentifier = (s) => /^[A-Za-z_]\w*$/.test(s)
const property = (s) => (isIdentifier(s) ? "." + s : `[${quote(s)}]`)
const strip = (e) => {
	while (e.type === "Paren" || e.type === "Cast") e = e.expr
	return e
}
const NIL = "undefined"
const JS_OPS = { "+": "+", "-": "-", "*": "*", "/": "/" }
const SLOW_OPS = { "+": "add", "-": "sub", "*": "mul", "/": "div", "%": "mod", "^": "pow", "//": "idiv" }
let chunkCount = 0

export function compileChunk(ast, chunkname) {
	const analysis = ast.analysis ?? analyze(ast)
	const chunk = { name: chunkname, lines: [], protos: [] }
	for (const info of analysis.functions) {
		const n = info.node
		n.proto = {
			id: info.id, name: n.name ?? "", line: n.line, chunk, fast: true, lua: true, isChunk: info.isChunk,
			arity: n.params.length, vararg: n.vararg, edges: [],
		}
		chunk.protos.push(n.proto)
	}
	analysis.stores = collectStores(ast)
	register(analysis)
	const written = new Set(analysis.globals.filter((g) => g.write).map((g) => g.node.name))
	inferTypes(analysis, written)
	const generator = new Generator(analysis, written)
	const { text, lines } = layout(generator.build())
	const filename = `luau-vm:${++chunkCount}:${chunkname}`
	chunk.lines = lines
	chunk.js = text
	RT.chunks.set(filename, chunk)
	const factory = new vm.Script(text, { filename }).runInThisContext()
	const lib = { ...RT, ...implementations }
	return (gg, sg, imp) => factory(lib, chunk.protos, gg, sg, imp)
}

function collectStores(ast) {
	const stores = []
	const store = (target, value) => {
		if (target.type === "Name") {
			if (!target.ref) stores.push({ name: "global " + target.name, value })
		} else if (target.key.type === "String") stores.push({ name: target.key.value, value })
	}
	walk(ast, (n) => {
		if (n.type === "FunctionStat") store(n.target, n.func)
		else if (n.type === "Assign") {
			n.targets.forEach((t, i) => {
				const last = n.exprs[n.exprs.length - 1]
				store(t, i < n.exprs.length ? n.exprs[i] : isMulti(last) ? null : { type: "Nil" })
			})
		} else if (n.type === "Table") {
			for (const item of n.items) if (item.key?.type === "String") stores.push({ name: item.key.value, value: item.value })
		}
	})
	return stores
}

// "math.floor" for a direct reference or a constant local holding one.
function builtinName(e, written, depth = 0) {
	e = strip(e)
	if (e.type === "Name") {
		if (e.ref) return e.ref.writes === 0 && e.ref.kind === "local" && e.ref.values[0] && depth < 4 ? builtinName(e.ref.values[0], written, depth + 1) : null
		return DIRECT.has(e.name) && !written.has(e.name) ? e.name : null
	}
	if (e.type === "Index" && e.key.type === "String" && e.object.type === "Name" && !e.object.ref && !written.has(e.object.name)) {
		const name = `${e.object.name}.${e.key.value}`
		return DIRECT.has(name) || name in CONSTANTS ? name : null
	}
	return null
}

function typeOf(e, written) {
	switch (e.type) {
		case "Number": return "num"
		case "String": case "Interpolated": return "str"
		case "True": case "False": return "bool"
		case "Nil": return "nil"
		case "Table": return "tbl"
		case "Function": return "fn"
		case "Paren": case "Cast": return isMulti(e.expr) && e.expr.type === "Vararg" ? "any" : typeOf(e.expr, written)
		case "Name": return e.ref ? e.ref.type : "any"
		case "Index": {
			const name = builtinName(e, written)
			return name in CONSTANTS ? "num" : "any"
		}
		case "Unary":
			if (e.op === "not") return "bool"
			if (e.op === "#") return "num"
			return typeOf(e.operand, written) === "num" ? "num" : "any"
		case "Binary": {
			if (e.op in SLOW_OPS) return typeOf(e.left, written) === "num" && typeOf(e.right, written) === "num" ? "num" : "any"
			if (e.op === "..") {
				const ok = (t) => t === "num" || t === "str"
				return ok(typeOf(e.left, written)) && ok(typeOf(e.right, written)) ? "str" : "any"
			}
			return "bool"
		}
		case "And": {
			const l = typeOf(e.left, written)
			const r = typeOf(e.right, written)
			if (l === "num" || l === "str" || l === "tbl" || l === "fn") return r
			return l === r ? l : "any"
		}
		case "Or": {
			const l = typeOf(e.left, written)
			if (l === "num" || l === "str" || l === "tbl" || l === "fn") return l
			return l === typeOf(e.right, written) ? l : "any"
		}
		case "IfExpr": {
			const y = typeOf(e.yes, written)
			return y === typeOf(e.no, written) ? y : "any"
		}
		case "Call": {
			const name = builtinName(e.func, written)
			return name && NUMERIC.has(name) ? "num" : "any"
		}
	}
	return "any"
}

function inferTypes(analysis, written) {
	const numeric = []
	for (const l of analysis.locals) {
		l.type = "any"
		if (l.values.length && l.values.every((v) => v !== null && v.type !== "Concat")) {
			l.type = "num"
			numeric.push(l)
		}
	}
	let changed = true
	while (changed) {
		changed = false
		for (const l of numeric) {
			if (l.type === "num" && !l.values.every((v) => typeOf(v, written) === "num")) {
				l.type = "any"
				changed = true
			}
		}
	}
	for (const l of analysis.locals) {
		if (l.type === "any" && l.writes === 0 && l.values.length === 1 && l.values[0] && (l.kind === "local" || l.kind === "function")) l.type = typeOf(l.values[0], written)
	}
}

function layout(marked) {
	const lines = [0, 0]
	let text = ""
	let current = 0
	const pieces = marked.split("\x01")
	text += pieces[0]
	for (const c of pieces[0]) if (c === "\n") lines.push(0)
	for (let i = 1; i < pieces.length; i++) {
		const stop = pieces[i].indexOf("\x02")
		const line = Number(pieces[i].slice(0, stop))
		if (line !== current) {
			text += "\n"
			lines.push(line)
			current = line
		}
		const rest = pieces[i].slice(stop + 1)
		text += rest
		for (let j = 0; j < rest.length; j++) if (rest.charCodeAt(j) === 10) lines.push(line)
	}
	return { text, lines }
}

class Generator {
	constructor(analysis, written) {
		this.analysis = analysis
		this.written = written
		this.libs = new Set()
		this.imports = new Map()
		this.gen = false
		this.temps = 0
		this.maxTemps = 0
		this.unique = 0
		this.repeats = []
	}

	build() {
		let factories = ""
		for (const info of this.analysis.functions) factories += this.factory(info) + "\n"
		const helpers = [...Object.keys(RT)].filter((k) => /^[A-Za-z]\w*$/.test(k)).join(",")
		const libs = [...this.libs].map((n) => `const ${libName(n)}=RT[${quote(n)}];`).join("")
		const imports = this.imports.size ? `let ${[...this.imports.values()].join(",")};` : ""
		return `(function(RT,PR,gg,sg,imp){"use strict";const {${helpers}}=RT;const LF=LuaFunction,LT=LuaTable;${libs}${imports}\n${factories}return P0();})`
	}

	type(e) {
		return (e.ty ??= typeOf(e, this.written))
	}
	local(l) {
		return `${l.name}_${l.id}`
	}
	boxed(l) {
		return l.captured && l.writes > 0
	}
	lib(name) {
		this.libs.add(name)
		return libName(name)
	}

	factory(info) {
		const node = info.node
		const own = [...info.upvalues].find((u) => u.kind === "function" && u.writes === 0 && u.values[0] === node)
		const upvalues = [...info.upvalues].filter((u) => u !== own).map((u) => this.local(u))
		const self = own ? this.local(own) : "self$"
		const plain = this.body(info, false)
		const generator = this.body(info, true)
		return `const P${info.id}=(${upvalues.join(",")})=>{const ${self}=new LF(PR[${info.id}],${plain},${generator});return ${self}};`
	}

	body(info, gen) {
		const node = info.node
		this.gen = gen
		this.temps = this.maxTemps = 0
		this.repeats = []
		let intro = ""
		const params = node.params.map((p) => {
			const name = this.local(p.local)
			if (!this.boxed(p.local)) return name
			intro += `const ${name}={v:${name}$};`
			return name + "$"
		})
		if (node.vararg) params.push("...va")
		const code = this.block(node.body)
		const last = node.body[node.body.length - 1]
		const temps = this.maxTemps ? "let " + Array.from({ length: this.maxTemps }, (_, i) => "t" + i).join(",") + ";" : ""
		return `function${gen ? "*" : ""} F${info.id}(${params.join(",")}){${temps}${intro}${code}${last?.type === "Return" ? "" : "return EMPTY"}}`
	}

	temp() {
		const name = "t" + this.temps++
		if (this.temps > this.maxTemps) this.maxTemps = this.temps
		return name
	}
	// Runs `build` and releases the temporaries it took.
	scoped(build) {
		const before = this.temps
		const code = build()
		this.temps = before
		return code
	}
	id(prefix) {
		return `${prefix}$${++this.unique}`
	}

	// ---- statements ----

	block(body) {
		let code = ""
		for (const s of body) code += at(s.line) + this.scoped(() => this.statement(s))
		return code
	}

	declare(decl, code) {
		const l = decl.local
		const value = this.boxed(l) ? `{v:${code}}` : code
		const hoist = this.repeats[this.repeats.length - 1]
		if (hoist && hoist.scope === l.scope) {
			hoist.names.push(this.local(l))
			return `${this.local(l)}=${value};`
		}
		return `let ${this.local(l)}=${value};`
	}

	statement(s) {
		switch (s.type) {
			case "Local": return this.localStatement(s)
			case "LocalFunction": {
				const l = s.variable.local
				if (!this.boxed(l)) return this.declare(s.variable, this.func(s.func))
				return this.declare(s.variable, NIL) + `${this.local(l)}.v=${this.func(s.func)};`
			}
			case "FunctionStat": return this.assign(s.target, this.func(s.func))
			case "Assign": return this.assignment(s)
			case "CompoundAssign": return this.compound(s)
			case "CallStat": return this.multi(s.call) + ";"
			case "Do": return `{${this.block(s.body)}}`
			case "While": return `while(${this.cond(s.cond)}){${this.block(s.body)}}`
			case "Repeat": return this.repeat(s)
			case "If": {
				let code = ""
				s.clauses.forEach((c, i) => {
					code += `${i ? "else " : ""}if(${at(c.line)}${this.cond(c.cond)}){${this.block(c.body)}}`
				})
				if (s.orelse) code += `else{${this.block(s.orelse)}}`
				return code
			}
			case "NumericFor": return this.numericFor(s)
			case "GenericFor": return this.genericFor(s)
			case "Return": return this.returns(s)
			case "Break": return "break;"
			case "Continue": {
				const loop = this.repeats[this.repeats.length - 1]
				return loop?.label ? `break ${loop.label};` : "continue;"
			}
		}
		return "" // type aliases
	}

	// Loops push an entry so `continue` and hoisting refer to the innermost one.
	loop(entry, build) {
		this.repeats.push(entry)
		const code = build()
		this.repeats.pop()
		return code
	}

	repeat(s) {
		let continues = false
		for (const inner of s.body) {
			walk(inner, (n) => {
				if (n.type === "Continue") continues = true
				return !(n.type === "While" || n.type === "Repeat" || n.type === "NumericFor" || n.type === "GenericFor" || n.type === "Function")
			})
		}
		if (!continues) return this.loop(null, () => `while(true){${this.block(s.body)}${at(s.cond.line)}if(${this.cond(s.cond)})break;}`)
		// `continue` has to jump to the condition, which can still see the body's locals: hoist them out of the labelled block.
		const entry = { label: this.id("C"), scope: s.bodyScope, names: [] }
		const body = this.loop(entry, () => this.block(s.body))
		const names = entry.names.length ? `let ${entry.names.join(",")};` : ""
		return `while(true){${names}${entry.label}:{${body}}${at(s.cond.line)}if(${this.cond(s.cond)})break;}`
	}

	numericFor(s) {
		const l = s.variable.local
		const number = (e, what) => (this.type(e) === "num" ? this.expr(e) : `forNumber(${this.expr(e)},"${what}")`)
		const from = this.id("i")
		const to = this.id("n")
		let code = `let ${from}=${number(s.from, "initial value")},${to}=${number(s.to, "limit")}`
		let test
		let step = "1"
		const constant = s.step && constantNumber(s.step)
		if (!s.step || (constant !== null && constant !== 0)) {
			if (s.step) step = `(${constant})`
			test = !s.step || constant > 0 ? `${from}<=${to}` : `${from}>=${to}`
		} else {
			step = this.id("s")
			code += `,${step}=${number(s.step, "step")}`
			test = `(${step}>0?${from}<=${to}:${from}>=${to})`
		}
		const variable = `let ${this.local(l)}=${this.boxed(l) ? `{v:${from}}` : from};`
		return this.loop(null, () => `{${code};for(;${test};${from}+=${step}){${variable}${this.block(s.body)}}}`)
	}

	genericFor(s) {
		const it = this.id("it")
		let start
		const only = s.exprs.length === 1 ? strip(s.exprs[0]) : null
		const name = only?.type === "Call" && only.args.length === 1 && !isMulti(only.args[0]) ? builtinName(only.func, this.written) : null
		if (name === "pairs") start = `iteratePairs(${this.expr(only.args[0])})`
		else if (name === "ipairs") start = `iterateArray(${this.expr(only.args[0])})`
		else if (s.exprs.length === 1 && isMulti(s.exprs[0])) start = `iterateList(${this.multi(s.exprs[0])})`
		else if (s.exprs.length === 1) start = `iterate(${this.expr(s.exprs[0])},undefined,undefined)`
		else start = `iterateList(${this.listArray(s.exprs)})`
		const names = ["k", "v"]
		let vars = ""
		s.vars.forEach((v, i) => {
			const value = i < 2 ? `${it}.${names[i]}` : `${it}.rest(${i})`
			vars += `let ${this.local(v.local)}=${this.boxed(v.local) ? `{v:${value}}` : value};`
		})
		const step = this.gen ? `${it}.slow?${it}.feed(yield* ${it}.f.g(${it}.s,${it}.k)):${it}.next()` : `${it}.next()`
		return this.loop(null, () => `for(const ${it}=${at(s.line)}${start};${at(s.line)}${step};){${vars}${this.block(s.body)}}`)
	}

	returns(s) {
		const n = s.exprs.length
		if (n === 0) return "return EMPTY;"
		if (n === 1) {
			const e = s.exprs[0]
			if (e.type === "Vararg") return "return pack(va);"
			return `return (${isMulti(e) ? this.multi(e) : this.expr(e)});`
		}
		return isMulti(s.exprs[n - 1]) ? `return pack(${this.listArray(s.exprs)});` : `return ${this.listArray(s.exprs)};`
	}

	localStatement(s) {
		const { vars, exprs } = s
		if (vars.length === 1 && exprs.length <= 1) return this.declare(vars[0], exprs.length ? this.expr(exprs[0]) : NIL)
		const last = exprs[exprs.length - 1]
		if (exprs.length && exprs.length < vars.length && isMulti(last)) {
			let code = ""
			for (let i = 0; i < exprs.length - 1; i++) code += this.declare(vars[i], this.expr(exprs[i]))
			const from = exprs.length - 1
			if (last.type === "Vararg") {
				for (let i = from; i < vars.length; i++) code += this.declare(vars[i], `va[${i - from}]`)
				return code
			}
			const r = this.id("r")
			code += `const ${r}=${this.multi(last)};`
			const many = this.id("m")
			code += `const ${many}=${r} instanceof Array;`
			for (let i = from; i < vars.length; i++) {
				const k = i - from
				code += this.declare(vars[i], k === 0 ? `${many}?${r}[0]:${r}` : `${many}?${r}[${k}]:undefined`)
			}
			return code
		}
		// Later initialisers cannot see earlier names (they resolve to other ids), so declaring in order is safe.
		let code = ""
		vars.forEach((v, i) => {
			code += this.declare(v, i < exprs.length ? this.expr(exprs[i]) : NIL)
		})
		for (let i = vars.length; i < exprs.length; i++) code += this.expr(exprs[i]) + ";"
		return code
	}

	assignment(s) {
		const { targets, exprs } = s
		if (targets.length === 1 && exprs.length === 1) return this.assign(targets[0], null, exprs[0])
		// Tables and keys first, then every value, then the stores.
		let code = ""
		const places = targets.map((t) => {
			if (t.type === "Name") return null
			const object = this.temp()
			code += `${object}=${this.expr(t.object)};`
			if (t.key.type === "String" || t.key.type === "Number") return { object, key: this.expr(t.key) }
			const key = this.temp()
			code += `${key}=${this.expr(t.key)};`
			return { object, key }
		})
		const values = []
		const last = exprs[exprs.length - 1]
		const spread = exprs.length < targets.length && isMulti(last) ? exprs.length - 1 : -1
		exprs.forEach((e, i) => {
			if (i === spread) {
				const r = this.temp()
				code += `${r}=list(${this.multi(e)});`
				for (let k = i; k < targets.length; k++) values.push(`${r}[${k - i}]`)
				return
			}
			const v = this.temp()
			code += `${v}=${this.expr(e)};`
			values.push(v)
		})
		targets.forEach((t, i) => {
			const value = values[i] ?? NIL
			if (t.type === "Name") code += this.store(t, value)
			else code += `${at(t.opLine)}setindex(${places[i].object},${places[i].key},${value});`
		})
		return code
	}

	store(target, code) {
		if (!target.ref) return `sg(${quote(target.name)},${code});`
		return `${this.local(target.ref)}${this.boxed(target.ref) ? ".v" : ""}=${code};`
	}

	assign(target, code, value) {
		if (target.type === "Name") return this.store(target, code ?? this.expr(value))
		const line = at(target.opLine)
		const object = this.operand(target.object)
		const pre = object.pre ? object.pre + ";" : ""
		if (target.key.type === "String") {
			const name = target.key.value
			const v = code === null && this.isSimple(value) ? this.operand(value) : null
			let ref
			let setup = pre
			if (v) ref = v.ref
			else {
				ref = this.temp()
				setup += `${ref}=${code ?? this.expr(value)};`
			}
			if (name.startsWith("__")) return `${setup}${line}setindex(${object.ref},${quote(name)},${ref});`
			const field = `${object.ref}.h${property(name)}`
			return `${setup}if(${object.ref} instanceof LT&&${ref}!==undefined&&${field}!==undefined&&!${object.ref}.ro)${field}=${ref};else ${line}setindex(${object.ref},${quote(name)},${ref});`
		}
		const key = this.operand(target.key)
		const setup = pre + (key.pre ? key.pre + ";" : "")
		const kind = this.type(target.key)
		const v = this.temp()
		const body = `${setup}${v}=${code ?? this.expr(value)};`
		if (kind === "num") {
			return `${body}if(${object.ref} instanceof LT&&${v}!==undefined&&${object.ref}.arr[${key.ref}]!==undefined&&!${object.ref}.ro)${object.ref}.arr[${key.ref}]=${v};else ${line}setindex(${object.ref},${key.ref},${v});`
		}
		return `${body}${line}setindex(${object.ref},${key.ref},${v});`
	}

	compound(s) {
		const { target } = s
		if (target.type === "Name") {
			const left = target.ref ? { pre: "", ref: this.local(target.ref) + (this.boxed(target.ref) ? ".v" : ""), type: target.ref.type } : this.hold(this.name(target), "any")
			return this.store(target, this.binary(s.op, left, s.value, s.opLine, target.ref?.type === "num"))
		}
		const object = this.operand(target.object)
		let code = object.pre ? object.pre + ";" : ""
		let key
		if (target.key.type === "String" || target.key.type === "Number") key = { ref: this.expr(target.key) }
		else {
			key = this.operand(target.key)
			if (key.pre) code += key.pre + ";"
		}
		const current = this.temp()
		code += `${current}=${this.lookup(object.ref, target.key, key.ref, target.opLine)};`
		const result = this.temp()
		code += `${result}=${this.binary(s.op, { pre: "", ref: current, type: "any" }, s.value, s.opLine)};`
		if (target.key.type === "String" && !target.key.value.startsWith("__")) {
			const field = `${object.ref}.h${property(target.key.value)}`
			return `${code}if(${object.ref} instanceof LT&&${result}!==undefined&&${field}!==undefined&&!${object.ref}.ro)${field}=${result};else ${at(target.opLine)}setindex(${object.ref},${key.ref},${result});`
		}
		return `${code}${at(target.opLine)}setindex(${object.ref},${key.ref},${result});`
	}

	// ---- expressions ----

	func(node) {
		const info = node.info
		const own = [...info.upvalues].find((u) => u.kind === "function" && u.writes === 0 && u.values[0] === node)
		return `P${info.id}(${[...info.upvalues].filter((u) => u !== own).map((u) => this.local(u)).join(",")})`
	}

	isSimple(e) {
		e = strip(e)
		if (e.type === "Name") return !!e.ref && !this.boxed(e.ref)
		return e.type === "Number" || e.type === "String" || e.type === "Nil" || e.type === "True" || e.type === "False"
	}

	hold(code, type) {
		const ref = this.temp()
		return { pre: `${ref}=${code}`, ref, type }
	}
	// Something that can be mentioned twice: `pre` evaluates it, `ref` reads it.
	operand(e) {
		if (this.isSimple(e)) return { pre: "", ref: this.expr(e), type: this.type(e) }
		const ref = this.temp()
		return { pre: `${ref}=${this.expr(e)}`, ref, type: this.type(e) }
	}

	// Exactly one value.
	expr(e) {
		return this.scoped(() => this.single(e))
	}

	single(e) {
		switch (e.type) {
			case "Nil": return NIL
			case "True": return "true"
			case "False": return "false"
			case "Number": return String(e.value)
			case "String": return quote(e.value)
			case "Interpolated":
				return "(" + e.parts.map((p) => (typeof p === "string" ? quote(p) : this.type(p) === "str" ? this.expr(p) : `tostring(${this.expr(p)})`)).join("+") + ")"
			case "Paren": case "Cast": return this.single(e.expr)
			case "Name": return this.name(e)
			case "Function": return this.func(e)
			case "Vararg": return "va[0]"
			case "Index": return this.indexed(e)
			case "Call": {
				const name = builtinName(e.func, this.written)
				return name && SINGLE.has(name) ? this.multi(e) : `first(${this.multi(e)})`
			}
			case "MethodCall": return `first(${this.multi(e)})`
			case "Table": return this.table(e)
			case "Unary": return this.unary(e)
			case "Binary": {
				if (e.op in SLOW_OPS || e.op === "..") return this.binary(e.op, this.operand(e.left), e.right, e.line)
				return this.compare(e)
			}
			case "And": {
				const l = this.type(e.left)
				if (l === "bool") return this.type(e.right) === "bool" ? `(${this.expr(e.left)}&&${this.expr(e.right)})` : `(${this.expr(e.left)}?${this.expr(e.right)}:false)`
				const a = this.operand(e.left)
				return `(${a.pre ? a.pre + "," : ""}${a.ref}===undefined||${a.ref}===false?${a.ref}:${this.expr(e.right)})`
			}
			case "Or": {
				const l = this.type(e.left)
				if (l === "bool" && this.type(e.right) === "bool") return `(${this.expr(e.left)}||${this.expr(e.right)})`
				const a = this.operand(e.left)
				return `(${a.pre ? a.pre + "," : ""}${a.ref}!==undefined&&${a.ref}!==false?${a.ref}:${this.expr(e.right)})`
			}
			case "IfExpr": return `(${this.cond(e.cond)}?${this.expr(e.yes)}:${this.expr(e.no)})`
		}
		throw new Error("cannot compile " + e.type)
	}

	// A JS boolean with Luau truthiness.
	cond(e) {
		e = strip(e)
		switch (e.type) {
			case "Nil": case "False": return "false"
			case "True": case "Number": case "String": return "true"
			case "And": return `(${this.cond(e.left)}&&${this.cond(e.right)})`
			case "Or": return `(${this.cond(e.left)}||${this.cond(e.right)})`
			case "Unary": if (e.op === "not") return `!${this.cond(e.operand)}`
		}
		if (this.type(e) === "bool") return this.expr(e)
		return this.scoped(() => {
			const a = this.operand(e)
			return `(${a.pre ? a.pre + "," : ""}${a.ref}!==undefined&&${a.ref}!==false)`
		})
	}

	name(e) {
		if (e.ref) return this.local(e.ref) + (this.boxed(e.ref) ? ".v" : "")
		return `gg(${quote(e.name)})`
	}

	importPath(e) {
		const path = []
		let base = e
		while (base.type === "Index" && base.key.type === "String" && base.dotted) {
			path.unshift(base.key.value)
			base = base.object
		}
		if (base.type !== "Name" || base.ref || path.length === 0 || path.length > 2) return null
		if (MUTABLE_GLOBALS.has(base.name) || this.written.has(base.name)) return null
		return [base.name, ...path]
	}

	indexed(e) {
		const constant = builtinName(e, this.written)
		if (constant in CONSTANTS) return CONSTANTS[constant]
		const path = this.importPath(e)
		if (path) {
			const key = path.join(".")
			if (!this.imports.has(key)) this.imports.set(key, `I${this.imports.size}`)
			const cache = this.imports.get(key)
			// `imp` returns the value; it is only cached when it can never change (see createVM).
			return `(${cache}!==undefined?${cache}:(${cache}=${at(e.opLine)}imp(${path.map(quote).join(",")}))!==undefined?${cache}:${at(e.opLine)}index(${this.expr(e.object)},${quote(e.key.value)}))`
		}
		const object = this.operand(e.object)
		const key = e.key.type === "String" ? { pre: "", ref: quote(e.key.value) } : this.type(e.key) === "num" ? this.operand(e.key) : { pre: "", ref: this.expr(e.key) }
		const pre = (object.pre ? object.pre + "," : "") + (key.pre ? key.pre + "," : "")
		const look = this.lookup(object.ref, e.key, key.ref, e.opLine)
		return pre ? `(${pre}${look})` : look
	}

	lookup(object, keyNode, key, line) {
		const slow = `${at(line)}index(${object},${key})`
		if (keyNode.type === "String") {
			if (keyNode.value.startsWith("__")) return slow
			const p = property(keyNode.value)
			const v = this.temp()
			return `(${object} instanceof LT&&((${v}=${object}.h${p})!==undefined||(${v}=${object}.mt.ix.h${p})!==undefined)?${v}:${slow})`
		}
		if (this.type(keyNode) === "num") {
			const v = this.temp()
			return `(${object} instanceof LT&&(${v}=${object}.arr[${key}])!==undefined?${v}:${slow})`
		}
		return slow
	}

	unary(e) {
		if (e.op === "not") return `!${this.cond(e.operand)}`
		if (e.op === "#") return `${at(e.line)}len(${this.expr(e.operand)})`
		const operand = strip(e.operand)
		if (this.type(operand) === "num") return `(-(${this.expr(operand)}))`
		return `${at(e.line)}unm(${this.expr(e.operand)})`
	}

	binary(op, left, right, line, safeLeft = false) {
		const l = left.type
		const r = this.type(right)
		const pre = left.pre ? left.pre + "," : ""
		if (op === "..") {
			if (l === "str" && r === "str") return `(${pre}${left.ref}+${this.expr(right)})`
			const b = this.operand(right)
			const tests = []
			if (l !== "str") tests.push(`typeof ${left.ref}==="string"`)
			if (r !== "str") tests.push(`typeof ${b.ref}==="string"`)
			return `(${pre}${b.pre ? b.pre + "," : ""}${tests.join("&&")}?${left.ref}+${b.ref}:${at(line)}concat(${left.ref},${b.ref}))`
		}
		const both = (l === "num" || safeLeft) && r === "num"
		const raw = (a, b) => {
			if (op in JS_OPS) return `${a}${op}${/^-/.test(b) ? `(${b})` : b}`
			if (op === "%") return `nmod(${a},${b})`
			if (op === "//") return `Math.floor(${a}/${b})`
			return `Math.pow(${a},${b})`
		}
		if (both) return `(${pre}${raw(left.ref, this.expr(right))})`
		const b = this.operand(right)
		const tests = []
		if (l !== "num") tests.push(`typeof ${left.ref}==="number"`)
		if (r !== "num") tests.push(`typeof ${b.ref}==="number"`)
		return `(${pre}${b.pre ? b.pre + "," : ""}${tests.join("&&")}?${raw(left.ref, b.ref)}:${at(line)}${SLOW_OPS[op]}(${left.ref},${b.ref}))`
	}

	compare(e) {
		const l = this.type(e.left)
		const r = this.type(e.right)
		const primitive = (t) => t === "num" || t === "str" || t === "bool" || t === "nil"
		if (e.op === "==" || e.op === "~=") {
			const js = e.op === "==" ? "===" : "!=="
			if (primitive(l) || primitive(r)) return `(${this.expr(e.left)}${js}${this.expr(e.right)})`
			const a = this.operand(e.left)
			const b = this.operand(e.right)
			const pre = (a.pre ? a.pre + "," : "") + (b.pre ? b.pre + "," : "")
			return `(${pre}${e.op === "==" ? "" : "!"}(${a.ref}===${b.ref}||(typeof ${a.ref}==="object"&&typeof ${b.ref}==="object"&&${at(e.line)}eq(${a.ref},${b.ref}))))`
		}
		if ((l === "num" && r === "num") || (l === "str" && r === "str")) return `(${this.expr(e.left)}${e.op}${this.expr(e.right)})`
		const a = this.operand(e.left)
		const b = this.operand(e.right)
		const pre = (a.pre ? a.pre + "," : "") + (b.pre ? b.pre + "," : "")
		const tests = []
		if (l !== "num") tests.push(`typeof ${a.ref}==="number"`)
		if (r !== "num") tests.push(`typeof ${b.ref}==="number"`)
		const slow = e.op === "<" ? `lt(${a.ref},${b.ref})` : e.op === "<=" ? `le(${a.ref},${b.ref})` : e.op === ">" ? `lt(${b.ref},${a.ref})` : `le(${b.ref},${a.ref})`
		return `(${pre}${tests.join("&&")}?${a.ref}${e.op}${b.ref}:${at(e.line)}${slow})`
	}

	// A JS array literal holding every value of an expression list.
	listArray(exprs) {
		return `[${this.listItems(exprs)}]`
	}
	listItems(exprs) {
		return exprs
			.map((e, i) => (i === exprs.length - 1 && isMulti(e) ? (e.type === "Vararg" ? "...va" : `...list(${this.scoped(() => this.multi(e))})`) : this.expr(e)))
			.join(",")
	}

	// A call or `...` with all its results, in the VM's return convention.
	multi(e) {
		return this.scoped(() => {
			if (e.type === "Vararg") return "pack(va)"
			const line = at(e.opLine)
			if (e.type === "MethodCall") {
				const object = this.operand(e.object)
				const look = this.lookup(object.ref, { type: "String", value: e.name }, quote(e.name), e.opLine)
				const target = `method(${look},${object.ref},${quote(e.name)})`
				if (!this.gen) return `(${object.pre ? object.pre + "," : ""}${line}${target}${line}.s(${[object.ref, ...(e.args.length ? [this.listItems(e.args)] : [])].join(",")}))`
				return this.yielding(object.pre, target, [object.ref], e.args, line)
			}
			const name = builtinName(e.func, this.written)
			if (name && !(name in CONSTANTS)) {
				if (name === "select" && e.args.length === 2 && e.args[1].type === "Vararg") {
					const what = e.args[0]
					if (what.type === "String" && what.value === "#") return "va.length"
				}
				return `${line}${this.lib(name)}(${this.listItems(e.args)})`
			}
			const callee = strip(e.func)
			const known = callee.type === "Name" && callee.ref && callee.ref.type === "fn"
			const target = known ? this.expr(callee) : `${line}fn(${this.expr(e.func)})`
			if (!this.gen) return `${target}${line}.s(${this.listItems(e.args)})`
			return this.yielding("", target, [], e.args, line)
		})
	}

	// Inside a generator: take the plain call when the callee cannot yield, otherwise delegate to its generator.
	yielding(pre, target, leading, args, line) {
		const f = this.temp()
		let code = pre ? pre + "," : ""
		code += `${f}=${target},`
		const refs = [...leading]
		args.forEach((e, i) => {
			if (i === args.length - 1 && isMulti(e)) {
				if (e.type === "Vararg") {
					refs.push("...va")
					return
				}
				const r = this.temp()
				code += `${r}=list(${this.scoped(() => this.multi(e))}),`
				refs.push("..." + r)
				return
			}
			const a = this.operand(e)
			if (a.pre) code += a.pre + ","
			refs.push(a.ref)
		})
		const r = this.temp()
		const list = refs.join(",")
		return `(${code}${f}.p.fast?(${r}=${line}${f}.h(${list}))===YIELD?(yield YIELD):${r}:(yield* ${line}${f}.g(${list})))`
	}

	table(e) {
		const { items } = e
		if (items.length === 0) return "new LT()"
		const last = items[items.length - 1]
		if (items.every((i) => i.kind === "list")) return `makeList([undefined,${this.listItems(items.map((i) => i.value))}])`
		const names = new Set()
		const inline = items.every((i) => {
			if (i.kind === "keyed") return false
			if (i.kind === "list") return true
			if (i.key.value.startsWith("__") || names.has(i.key.value)) return false
			names.add(i.key.value)
			return true
		})
		const lists = items.some((i) => i.kind === "list")
		const t = this.temp()
		const parts = []
		const arr = lists ? this.temp() : null
		if (arr) parts.push(`${arr}=[undefined]`)
		parts.push(inline ? `${t}=new Fields()` : `${t}=new LT()`)
		for (const item of items) {
			if (item.kind === "list") {
				if (item === last && isMulti(item.value)) parts.push(`${arr}.push(...${item.value.type === "Vararg" ? "va" : `list(${this.scoped(() => this.multi(item.value))})`})`)
				else parts.push(`${arr}.push(${this.expr(item.value)})`)
			} else if (inline) parts.push(`${t}${property(item.key.value)}=${this.expr(item.value)}`)
			else parts.push(`${at(item.line)}rawset(${t},${this.expr(item.key)},${this.expr(item.value)})`)
		}
		const done = inline ? `withFields(${t})` : t
		parts.push(lists ? `addList(${done},${arr})` : done)
		return `(${parts.join(",")})`
	}
}

const libName = (name) => "L_" + name.replace(".", "_")

function constantNumber(e) {
	e = strip(e)
	if (e.type === "Number") return e.value
	if (e.type === "Unary" && e.op === "-") {
		const n = constantNumber(e.operand)
		return n === null ? null : -n
	}
	return null
}
