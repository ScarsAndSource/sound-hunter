// Values and operations of the Luau VM.
//
// Calling convention inside the VM: arguments are positional JS arguments. A function returns the bare value when it
// returns exactly one, and a JS array when it returns zero, two or more. Lua values are never JS arrays, so the two
// cannot be confused. `first` and `list` adjust between the forms.
import { stringToBytes } from "./lexer.mjs"

Error.stackTraceLimit = 60

export const YIELD = Symbol("YIELD")
export const EMPTY = []

// String keys live in a plain object so V8 can use hidden classes and inline caches.
export function Fields() {}
Fields.prototype = Object.create(null)
export const NO_FIELDS = Object.freeze(new Fields())
const NO_ARRAY = [undefined]

export class LuaTable {
	constructor() {
		this.h = NO_FIELDS // string keys. A key holding undefined counts as absent
		this.arr = NO_ARRAY // 1-based list part; arr[0] is always undefined
		this.map = null // every other key
		this.mt = NO_META
		this.ix = NO_TABLE // this table's own __index when that is a table, for the inline lookup path
		this.ro = false
		this.dead = 0
		this.numeric = 0 // how many number keys sit in `map`
		this.cursor = null
	}
	static from(source) {
		const t = new LuaTable()
		if (Array.isArray(source)) source.forEach((v, i) => t.set(i + 1, v))
		else if (source instanceof Map) for (const [k, v] of source) t.set(k, v)
		else for (const k of Object.keys(source)) t.setStr(k, source[k])
		return t
	}
	get(k) {
		if (typeof k === "string") return this.h[k]
		if (typeof k === "number") {
			if (k > 0 && k < this.arr.length) {
				const v = this.arr[k]
				if (v !== undefined) return v
			}
			return this.numeric === 0 ? undefined : this.map.get(k)
		}
		return this.map === null || k === undefined ? undefined : this.map.get(k)
	}
	// Raw store: no metamethods and no readonly check.
	set(k, v) {
		if (typeof k === "string") this.setStr(k, v)
		else if (typeof k === "number") this.setNum(k, v)
		else {
			if (k === undefined) throwError("table index is nil")
			if (v === undefined) {
				if (this.map !== null) this.map.delete(k)
			} else {
				if (this.map === null) this.map = new Map()
				this.map.set(k, v)
			}
		}
	}
	setStr(k, v) {
		if (v === undefined) {
			if (this.h[k] !== undefined) {
				this.h[k] = undefined
				if (++this.dead > 32) this.compact()
			}
		} else {
			if (this.h === NO_FIELDS) this.h = new Fields()
			this.h[k] = v
		}
		if (k === "__index") this.ix = v instanceof LuaTable ? v : NO_TABLE
	}
	compact() {
		this.dead = 0
		const keys = Object.keys(this.h)
		let live = 0
		for (const k of keys) if (this.h[k] !== undefined) live++
		if (live * 2 > keys.length) return
		const h = new Fields()
		for (const k of keys) if (this.h[k] !== undefined) h[k] = this.h[k]
		this.h = h
	}
	setNum(k, v) {
		const arr = this.arr
		const n = arr.length
		if (k === n) {
			if (v === undefined) return
			if (n === 1) this.arr = [undefined, v]
			else arr.push(v)
			if (this.numeric > 0) this.migrate()
			return
		}
		if (k > 0 && k < n && Number.isInteger(k)) {
			arr[k] = v
			if (v === undefined && k === n - 1) {
				let last = k
				while (last > 0 && arr[last] === undefined) last--
				arr.length = last + 1
				if (last === 0) this.arr = NO_ARRAY
			}
			return
		}
		if (k !== k) throwError("table index is NaN")
		if (v === undefined) {
			if (this.numeric > 0 && this.map.delete(k)) this.numeric--
			return
		}
		if (this.map === null) this.map = new Map()
		const before = this.map.size
		this.map.set(k, v)
		if (this.map.size !== before) this.numeric++
	}
	migrate() {
		const { map } = this
		let v
		while (this.numeric > 0 && (v = map.get(this.arr.length)) !== undefined) {
			map.delete(this.arr.length)
			this.numeric--
			this.arr.push(v)
		}
	}
	length() {
		return this.arr.length - 1
	}
	*entries() {
		const it = new TableIterator(this)
		while (it.next()) yield [it.k, it.v]
	}
	[Symbol.iterator]() {
		return this.entries()
	}
	get metatable() {
		return this.mt === NO_META ? undefined : this.mt
	}
	set metatable(mt) {
		this.mt = mt === undefined ? NO_META : mt
	}
	get frozen() {
		return this.ro
	}
}
let NO_META
let NO_TABLE
NO_TABLE = new LuaTable()
NO_META = new LuaTable()
NO_TABLE.mt = NO_META
NO_TABLE.ix = NO_TABLE
NO_META.mt = NO_META
NO_META.ix = NO_TABLE
export { NO_META }

// Builders used by compiled table constructors.
export function makeList(arr) {
	const t = new LuaTable()
	let n = arr.length
	while (n > 1 && arr[n - 1] === undefined) n--
	if (n > 1) {
		arr.length = n
		t.arr = arr
	}
	return t
}
export function addList(t, arr) {
	if (t.arr.length === 1 && t.numeric === 0) {
		let n = arr.length
		while (n > 1 && arr[n - 1] === undefined) n--
		if (n > 1) {
			arr.length = n
			t.arr = arr
		}
	} else for (let i = 1; i < arr.length; i++) t.setNum(i, arr[i])
	return t
}
export function withFields(h) {
	const t = new LuaTable()
	t.h = h
	return t
}

export class TableIterator {
	constructor(t) {
		this.t = t
		this.i = 0
		this.phase = 0
		this.keys = null
		this.k = undefined
		this.v = undefined
	}
	next() {
		const t = this.t
		if (this.phase === 0) {
			const arr = t.arr
			let i = this.i
			while (++i < arr.length) {
				const v = arr[i]
				if (v !== undefined) {
					this.i = this.k = i
					this.v = v
					return true
				}
			}
			this.phase = 1
			this.keys = t.h === NO_FIELDS ? EMPTY : Object.keys(t.h)
			this.i = -1
		}
		if (this.phase === 1) {
			const keys = this.keys
			let i = this.i
			while (++i < keys.length) {
				const v = t.h[keys[i]]
				if (v !== undefined) {
					this.i = i
					this.k = keys[i]
					this.v = v
					return true
				}
			}
			this.phase = 2
			this.keys = t.map === null ? null : t.map.entries()
		}
		if (this.keys !== null) {
			const step = this.keys.next()
			if (!step.done) {
				this.k = step.value[0]
				this.v = step.value[1]
				return true
			}
			this.keys = null
		}
		this.k = this.v = undefined
		return false
	}
	rest() {
		return undefined
	}
	get slow() {
		return false
	}
}

class ArrayIterator {
	constructor(t) {
		this.t = t
		this.k = 0
		this.v = undefined
	}
	next() {
		const k = ++this.k
		let v = this.t.arr[k]
		if (v === undefined) v = index(this.t, k)
		this.v = v
		return v !== undefined
	}
	rest() {
		return undefined
	}
	get slow() {
		return false
	}
}

class FunctionIterator {
	constructor(f, s, c) {
		this.f = f
		this.s = s
		this.k = c
		this.v = undefined
		this.r = EMPTY
		this.slow = !f.p.fast
	}
	next() {
		return this.feed(this.f.s(this.s, this.k))
	}
	feed(r) {
		if (r instanceof Array) {
			this.k = r[0]
			this.v = r[1]
			this.r = r
		} else {
			this.k = r
			this.v = undefined
			this.r = EMPTY
		}
		return this.k !== undefined
	}
	rest(i) {
		return this.r[i]
	}
}

class HostIterator {
	constructor(iterable) {
		this.it = iterable[Symbol.iterator]()
		this.k = undefined
		this.v = undefined
		this.r = EMPTY
	}
	next() {
		const step = this.it.next()
		if (step.done) return false
		this.r = Array.isArray(step.value) ? step.value : [step.value]
		this.k = this.r[0]
		this.v = this.r[1]
		return true
	}
	rest(i) {
		return this.r[i]
	}
	get slow() {
		return false
	}
}

const HOST_PROTO = { fast: true, lua: false, name: "", line: -1, chunk: null, arity: 0, vararg: true }

export class LuaFunction {
	// p: prototype. s: call that must not yield. h: call that may return YIELD. g: generator form.
	constructor(p, s, g) {
		this.p = p
		this.s = s
		this.h = s
		this.g = g
	}
	get name() {
		return this.p.name || this.hostName || ""
	}
	luaToString() {
		return address("function", this)
	}
}

const hostGenerator = (raw) =>
	function* (...args) {
		const r = raw(...args)
		return r === YIELD ? yield YIELD : r
	}

let learnYield = () => {}
export const onYieldInSync = (fn) => {
	learnYield = fn
}

// Wraps a JS function that already uses the VM's own calling convention. The fast way to expose host code.
export function nativeFn(name, raw) {
	const f = new LuaFunction(HOST_PROTO, raw, null)
	f.hostName = name
	f.g = hostGenerator(raw)
	return f
}

// The friendly form from INTERFACE.md: impl(args, vm, thread) => results[] | value | YIELD.
export function hostFn(name, impl) {
	const raw = (...args) => {
		const r = impl(args, state.vm, state.thread)
		return r instanceof Array && r.length === 1 ? r[0] : r
	}
	const f = new LuaFunction(HOST_PROTO, raw, hostGenerator(raw))
	f.hostName = name
	f.s = (...args) => {
		const r = raw(...args)
		if (r === YIELD) yieldedInSync(name)
		return r
	}
	return f
}

export function yieldedInSync(name) {
	learnYield(name)
	throwError(`attempt to yield across metamethod/C-call boundary (${name})`)
}

export class Userdata {
	get luaTypeName() {
		return "userdata"
	}
	luaIndex(key) {
		throwError(`attempt to index ${this.luaTypeName} with ${quoteKey(key)}`)
	}
	luaNewIndex(key) {
		throwError(`attempt to modify a readonly ${this.luaTypeName} (${quoteKey(key)})`)
	}
	luaToString() {
		return address(this.luaTypeName, this)
	}
}

export class LuaBuffer {
	constructor(size) {
		this.bytes = size instanceof Uint8Array ? size : new Uint8Array(size)
		this.view = new DataView(this.bytes.buffer, this.bytes.byteOffset, this.bytes.byteLength)
	}
}

// What is running right now. One JS thread, so one record is enough.
export const state = { vm: null, thread: null, handling: null }

// ---- errors ----

export const chunks = new Map() // script filename -> { name, lines, protos }

function captureSites(skip) {
	const holder = {}
	const before = Error.prepareStackTrace
	Error.prepareStackTrace = (_, sites) => sites
	Error.captureStackTrace(holder, skip)
	const sites = holder.stack
	Error.prepareStackTrace = before
	return Array.isArray(sites) ? sites : []
}

function toFrames(sites) {
	const frames = []
	for (const site of sites) {
		if (site.getFunctionName() === "threadBoundary") break
		const file = site.getFileName()
		const chunk = file ? chunks.get(file) : undefined
		if (!chunk) continue
		const match = /^F(\d+)$/.exec(site.getFunctionName() ?? "")
		if (!match) continue
		const proto = chunk.protos[Number(match[1])]
		frames.push({ chunk: chunk.name, line: chunk.lines[site.getLineNumber()] ?? 0, name: proto?.isChunk ? "" : proto?.name ?? "", proto })
	}
	return frames
}

export const currentFrames = (skip) => toFrames(captureSites(skip ?? currentFrames))

export function formatFrames(frames) {
	return frames.map((f) => `${f.chunk}:${f.line}${f.name ? " function " + f.name : ""}`).join("\n")
}

export class LuaError extends Error {
	constructor(value, frames, cause) {
		const limit = Error.stackTraceLimit
		Error.stackTraceLimit = 0
		super(typeof value === "string" ? value : describeError(value))
		Error.stackTraceLimit = limit
		this.name = "LuaError"
		this.value = value
		this.frames = frames ?? []
		if (cause) this.cause = cause
	}
	get traceback() {
		return formatFrames(this.frames)
	}
}

function describeError(value) {
	try {
		return tostring(value)
	} catch {
		return `(${typeOf(value)})`
	}
}

// Raises a runtime error the way the engine does, prefixed with the Luau line that is executing.
export function throwError(message, level = 1) {
	const frames = currentFrames(throwError)
	const at = frames[level - 1]
	throw new LuaError(at && level > 0 ? `${at.chunk}:${at.line}: ${message}` : message, frames)
}

export function throwValue(value, level = 1) {
	const frames = currentFrames(throwValue)
	if (typeof value === "string" && level > 0) {
		const at = frames[level - 1]
		if (at) value = `${at.chunk}:${at.line}: ${value}`
	}
	throw new LuaError(value, frames)
}

// Anything thrown by JS becomes a LuaError; engine bugs keep their JS error in `cause`.
export function toLuaError(e) {
	if (e instanceof LuaError) return e
	if (!(e instanceof Error)) return new LuaError(String(e))
	if (e.luaError) return e.luaError
	const before = Error.prepareStackTrace
	let sites
	Error.prepareStackTrace = (_, s) => s
	try {
		sites = e.stack
	} finally {
		Error.prepareStackTrace = before
	}
	let frames = []
	if (Array.isArray(sites)) {
		frames = toFrames(sites)
		Object.defineProperty(e, "stack", { value: `${e.name}: ${e.message}\n` + sites.map((s) => "    at " + s).join("\n"), configurable: true, writable: true })
	}
	const at = frames[0] ? `${frames[0].chunk}:${frames[0].line}: ` : ""
	let result
	if (e instanceof RangeError && /call stack/.test(e.message)) result = new LuaError(at + "stack overflow", frames)
	else {
		result = new LuaError(`${at}[host ${e.name}] ${e.message}`, frames, e)
		state.vm?.onHostError?.(e, result)
	}
	Object.defineProperty(e, "luaError", { value: result, configurable: true })
	return result
}

// ---- types and conversions ----

export function typeOf(v) {
	switch (typeof v) {
		case "undefined": return "nil"
		case "number": return "number"
		case "string": return "string"
		case "boolean": return "boolean"
	}
	if (v instanceof LuaTable) return "table"
	if (v instanceof LuaFunction) return "function"
	if (v instanceof Userdata) return v.luaTypeName
	if (v instanceof Thread) return "thread"
	if (v instanceof LuaBuffer) return "buffer"
	return "userdata"
}
export function baseType(v) {
	return v instanceof Userdata ? "userdata" : typeOf(v)
}

const addresses = new WeakMap()
let nextAddress = 0x1f3a2c0d40
export function address(kind, v) {
	let a = addresses.get(v)
	if (a === undefined) {
		a = "0x" + nextAddress.toString(16).padStart(16, "0")
		nextAddress += 0x30
		addresses.set(v, a)
	}
	return `${kind}: ${a}`
}

export function num2str(n) {
	if (Number.isInteger(n) && n < 1e21 && n > -1e21) return n === 0 && 1 / n < 0 ? "-0" : String(n)
	if (n !== n) return "nan"
	if (n === Infinity) return "inf"
	if (n === -Infinity) return "-inf"
	const text = String(n)
	return text.includes("e") ? text.replace(/e([+-])(\d)$/, "e$10$2") : text
}

export function tostring(v) {
	switch (typeof v) {
		case "string": return v
		case "number": return num2str(v)
		case "boolean": return v ? "true" : "false"
		case "undefined": return "nil"
	}
	if (v instanceof LuaTable) {
		const meta = v.mt.h.__tostring
		if (meta !== undefined) {
			const text = first(callable(meta).s(v))
			if (typeof text !== "string") throwError("'__tostring' must return a string")
			return text
		}
		return address("table", v)
	}
	if (v instanceof Userdata || v instanceof LuaFunction) return v.luaToString()
	return address(typeOf(v), v)
}

export function str2num(text) {
	const s = text.trim()
	if (/^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$/.test(s)) return Number(s)
	const hex = /^([+-]?)0[xX]([0-9a-fA-F]+)$/.exec(s)
	if (hex) return (hex[1] === "-" ? -1 : 1) * Number("0x" + hex[2])
	const bin = /^([+-]?)0[bB]([01]+)$/.exec(s)
	if (bin) return (bin[1] === "-" ? -1 : 1) * Number("0b" + bin[2])
	if (/^[+-]?(inf|infinity)$/i.test(s)) return s[0] === "-" ? -Infinity : Infinity
	if (/^[+-]?nan$/i.test(s)) return NaN
	return undefined
}

export function byteLength(s) {
	for (let i = 0; i < s.length; i++) if (s.charCodeAt(i) > 127) return stringToBytes(s).length
	return s.length
}

const quoteKey = (k) => (typeof k === "string" ? `'${k}'` : typeOf(k))

// ---- results ----

export const first = (r) => (r instanceof Array ? r[0] : r)
export const list = (r) => (r instanceof Array ? r : [r])
export const pack = (values) => (values.length === 1 ? values[0] : values)

// ---- operations ----

let stringMethods = null
export const setStringMethods = (t) => {
	stringMethods = t
}

export function index(o, k) {
	if (o instanceof LuaTable) {
		const v = o.get(k)
		if (v !== undefined || o.mt === NO_META) return v
		let t = o
		for (let i = 0; i < 100; i++) {
			const handler = t.mt.h.__index
			if (handler === undefined) return undefined
			if (handler instanceof LuaTable) {
				const found = handler.get(k)
				if (found !== undefined || handler.mt === NO_META) return found
				t = handler
				continue
			}
			if (handler instanceof LuaFunction) return first(handler.s(t, k))
			return index(handler, k)
		}
		throwError("'__index' chain too long; possible loop")
	}
	if (o instanceof Userdata) return o.luaIndex(k, state.vm)
	if (typeof o === "string") {
		const v = stringMethods.get(k)
		if (v !== undefined) return v
		throwError(`attempt to index string with ${quoteKey(k)}`)
	}
	throwError(`attempt to index ${typeOf(o)} with ${quoteKey(k)}`)
}

export function setindex(o, k, v) {
	if (o instanceof LuaTable) {
		if (o.mt !== NO_META) {
			const handler = o.mt.h.__newindex
			if (handler !== undefined && o.get(k) === undefined) {
				if (handler instanceof LuaFunction) handler.s(o, k, v)
				else setindex(handler, k, v)
				return v
			}
		}
		if (o.ro) throwError("attempt to modify a readonly table")
		o.set(k, v)
		return v
	}
	if (o instanceof Userdata) {
		o.luaNewIndex(k, v, state.vm)
		return v
	}
	throwError(`attempt to index ${typeOf(o)} with ${quoteKey(k)}`)
}

export function rawset(t, k, v) {
	t.set(k, v)
}

// Returns something with s/h/g call forms, or raises.
export function callable(f, name, object) {
	if (f instanceof LuaFunction) return f
	if (f instanceof LuaTable) {
		const handler = f.mt.h.__call
		if (handler !== undefined) {
			const target = callable(handler)
			const bound = new LuaFunction(target.p, (...a) => target.s(f, ...a), (...a) => target.g(f, ...a))
			bound.h = (...a) => target.h(f, ...a)
			return bound
		}
	}
	if (f instanceof Userdata && f.luaCall) {
		const run = (...a) => {
			const r = f.luaCall(a, state.vm, state.thread)
			return r instanceof Array && r.length === 1 ? r[0] : r
		}
		return new LuaFunction(HOST_PROTO, run, hostGenerator(run))
	}
	if (f === undefined && name !== undefined) throwError(`attempt to call missing method '${name}' of ${typeOf(object)}`)
	return throwError(`attempt to call a ${typeOf(f)} value`)
}
export const fn = (f) => (f instanceof LuaFunction ? f : callable(f))
export const method = (f, object, name) => (f instanceof LuaFunction ? f : callable(f, name, object))

export function* callGenerator(f, args) {
	const target = fn(f)
	if (target.p.fast) {
		const r = target.h(...args)
		return r === YIELD ? yield YIELD : r
	}
	return yield* target.g(...args)
}

const ARITH = {
	add: (a, b) => a + b,
	sub: (a, b) => a - b,
	mul: (a, b) => a * b,
	div: (a, b) => a / b,
	mod: (a, b) => a - Math.floor(a / b) * b,
	pow: (a, b) => Math.pow(a, b),
	idiv: (a, b) => Math.floor(a / b),
}
const HOST_OP = { add: "luaAdd", sub: "luaSub", mul: "luaMul", div: "luaDiv", mod: "luaMod", pow: "luaPow", idiv: "luaIDiv" }

function arithmetic(op, compute) {
	const event = "__" + op
	const host = HOST_OP[op]
	return (a, b) => {
		if (typeof a === "number" && typeof b === "number") return compute(a, b)
		if (a instanceof Userdata && a[host]) {
			const r = a[host](a, b, state.vm)
			if (r !== undefined) return r
		}
		if (b instanceof Userdata && b[host]) {
			const r = b[host](a, b, state.vm)
			if (r !== undefined) return r
		}
		const handler = (a instanceof LuaTable ? a.mt.h[event] : undefined) ?? (b instanceof LuaTable ? b.mt.h[event] : undefined)
		if (handler !== undefined) return first(callable(handler).s(a, b))
		const x = typeof a === "string" ? str2num(a) : a
		const y = typeof b === "string" ? str2num(b) : b
		if (typeof x === "number" && typeof y === "number") return compute(x, y)
		throwError(`attempt to perform arithmetic (${op}) on ${typeOf(a)}${typeOf(a) === typeOf(b) ? "" : " and " + typeOf(b)}`)
	}
}
export const add = arithmetic("add", ARITH.add)
export const sub = arithmetic("sub", ARITH.sub)
export const mul = arithmetic("mul", ARITH.mul)
export const div = arithmetic("div", ARITH.div)
export const mod = arithmetic("mod", ARITH.mod)
export const pow = arithmetic("pow", ARITH.pow)
export const idiv = arithmetic("idiv", ARITH.idiv)
export const nmod = ARITH.mod

export function unm(a) {
	if (typeof a === "number") return -a
	if (a instanceof Userdata && a.luaUnm) return a.luaUnm(a, state.vm)
	if (a instanceof LuaTable && a.mt.h.__unm !== undefined) return first(callable(a.mt.h.__unm).s(a))
	const n = typeof a === "string" ? str2num(a) : undefined
	if (n !== undefined) return -n
	throwError(`attempt to perform arithmetic (unm) on ${typeOf(a)}`)
}

export function len(a) {
	if (typeof a === "string") return byteLength(a)
	if (a instanceof LuaTable) {
		const handler = a.mt.h.__len
		if (handler === undefined) return a.arr.length - 1
		const n = first(callable(handler).s(a))
		if (typeof n !== "number") throwError("'__len' must return a number")
		return n
	}
	if (a instanceof Userdata && a.luaLen) return a.luaLen(a, state.vm)
	throwError(`attempt to get length of a ${typeOf(a)} value`)
}

export function concat(a, b) {
	const x = typeof a === "string" || typeof a === "number"
	const y = typeof b === "string" || typeof b === "number"
	if (x && y) return tostring(a) + tostring(b)
	const handler = (a instanceof LuaTable ? a.mt.h.__concat : undefined) ?? (b instanceof LuaTable ? b.mt.h.__concat : undefined)
	if (handler !== undefined) return first(callable(handler).s(a, b))
	const host = a instanceof Userdata && a.luaConcat ? a : b instanceof Userdata && b.luaConcat ? b : null
	if (host) return host.luaConcat(a, b, state.vm)
	throwError(`attempt to concatenate ${typeOf(a)} with ${typeOf(b)}`)
}

// Only reached for two different objects.
export function eq(a, b) {
	if (a instanceof LuaTable) {
		if (!(b instanceof LuaTable) || a.mt === NO_META || b.mt === NO_META) return false
		const handler = a.mt.h.__eq
		if (handler === undefined || handler !== b.mt.h.__eq) return false
		const r = first(callable(handler).s(a, b))
		return r !== undefined && r !== false
	}
	if (a instanceof Userdata && a.luaEq && b instanceof Userdata) return !!a.luaEq(a, b, state.vm)
	return false
}
export const equals = (a, b) => a === b || (typeof a === "object" && typeof b === "object" && eq(a, b))

function order(event, host, symbol, compute) {
	return (a, b) => {
		if ((typeof a === "number" && typeof b === "number") || (typeof a === "string" && typeof b === "string")) return compute(a, b)
		if (a instanceof LuaTable && b instanceof LuaTable) {
			const handler = a.mt.h[event]
			if (handler !== undefined && handler === b.mt.h[event]) {
				const r = first(callable(handler).s(a, b))
				return r !== undefined && r !== false
			}
		}
		if (a instanceof Userdata && b instanceof Userdata && a[host] && typeOf(a) === typeOf(b)) return !!a[host](a, b, state.vm)
		throwError(`attempt to compare ${typeOf(a)} ${symbol} ${typeOf(b)}`)
	}
}
export const lt = order("__lt", "luaLt", "<", (a, b) => a < b)
export const le = order("__le", "luaLe", "<=", (a, b) => a <= b)

export function forNumber(v, what) {
	if (typeof v === "number") return v
	const n = typeof v === "string" ? str2num(v) : undefined
	if (n !== undefined) return n
	throwError(`invalid 'for' ${what} (number expected, got ${typeOf(v)})`)
}

let nextFunction = null
export const setNextFunction = (f) => {
	nextFunction = f
}

export function iterate(f, s, c) {
	if (f instanceof LuaFunction) {
		if (f === nextFunction && c === undefined && s instanceof LuaTable) return new TableIterator(s)
		return new FunctionIterator(f, s, c)
	}
	if (f instanceof LuaTable) {
		if (f.mt === NO_META) return new TableIterator(f)
		const handler = f.mt.h.__iter
		if (handler !== undefined) {
			const r = list(callable(handler).s(f))
			return iterate(r[0], r[1], r[2])
		}
		if (f.mt.h.__call !== undefined) return new FunctionIterator(callable(f), s, c)
		return new TableIterator(f)
	}
	if (f instanceof Userdata && f.luaIter) return new HostIterator(f.luaIter(state.vm))
	return throwError(`attempt to iterate over a ${typeOf(f)} value`)
}
export const iterateList = (r) => (r instanceof Array ? iterate(r[0], r[1], r[2]) : iterate(r, undefined, undefined))
export function iteratePairs(t) {
	if (t instanceof LuaTable) return new TableIterator(t)
	return throwError(`invalid argument #1 to 'pairs' (table expected, got ${typeOf(t)})`)
}
export function iterateArray(t) {
	if (t instanceof LuaTable) return new ArrayIterator(t)
	return throwError(`invalid argument #1 to 'ipairs' (table expected, got ${typeOf(t)})`)
}

export function next(t, k) {
	if (!(t instanceof LuaTable)) throwError(`invalid argument #1 to 'next' (table expected, got ${typeOf(t)})`)
	let it = t.cursor
	if (k === undefined) it = t.cursor = new TableIterator(t)
	else if (it === null || it.k !== k) {
		it = t.cursor = new TableIterator(t)
		do {
			if (!it.next()) throwError("invalid key to 'next'")
		} while (it.k !== k)
	}
	if (it.next()) return [it.k, it.v]
	t.cursor = null
	return undefined
}

// ---- threads ----

export class Thread {
	constructor(vm, f) {
		this.vm = vm
		this.fn = f
		this.gen = null
		this.started = false
		this.status = "suspended" // suspended | running | normal | dead
		this.yielded = EMPTY // what the last coroutine.yield passed out
		this.error = undefined // LuaError that killed it
		this.values = EMPTY // final return values
		this.result = null // last value returned by resume
	}
	luaToString() {
		return address("thread", this)
	}
}

// Named so stack walks know where one Luau thread ends.
function threadBoundary(thread, args) {
	if (!thread.started) {
		thread.started = true
		const f = callable(thread.fn)
		if (f.p.fast) {
			const r = f.h(...args)
			if (r !== YIELD) return { done: true, value: r }
			thread.gen = passThrough()
			return thread.gen.next()
		}
		thread.gen = f.g(...args)
		return thread.gen.next()
	}
	return thread.gen.next(args.length === 1 ? args[0] : args)
}
function* passThrough() {
	return yield YIELD
}

export function resume(thread, args = EMPTY) {
	if (thread.status !== "suspended") {
		return { status: "error", values: EMPTY, error: new LuaError(`cannot resume ${thread.status === "dead" ? "dead" : "non-suspended"} coroutine`) }
	}
	const outer = state.thread
	const outerVm = state.vm
	if (outer !== null) outer.status = "normal"
	state.thread = thread
	state.vm = thread.vm
	thread.status = "running"
	thread.yielded = EMPTY
	let result
	try {
		const step = threadBoundary(thread, args)
		if (step.done) {
			thread.status = "dead"
			thread.values = list(step.value)
			result = { status: "dead", values: thread.values, error: undefined }
		} else {
			thread.status = "suspended"
			result = { status: "yielded", values: thread.yielded, error: undefined }
		}
	} catch (e) {
		thread.status = "dead"
		thread.error = toLuaError(e)
		result = { status: "error", values: EMPTY, error: thread.error }
	} finally {
		state.thread = outer
		state.vm = outerVm
		if (outer !== null) outer.status = "running"
	}
	if (thread.status === "dead") thread.gen = null
	thread.result = result
	return result
}

export function closeThread(thread) {
	const error = thread.error
	if (thread.gen !== null) {
		const { gen } = thread
		thread.gen = null
		try {
			gen.return()
		} catch {
			// A closed coroutine has nobody left to report to.
		}
	}
	thread.status = "dead"
	thread.error = undefined
	return error
}
