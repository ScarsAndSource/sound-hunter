// The Luau standard library as plain positional JS functions, following the VM's return convention.
import * as rt from "./runtime.mjs"
import { patternFind, patternMatch, patternGmatch, patternGsub } from "./pattern.mjs"
import { stringToBytes, bytesToString } from "./lexer.mjs"
import { format } from "./format.mjs"

const { LuaTable, LuaFunction, LuaBuffer, Userdata, Thread, EMPTY, YIELD, state } = rt
const { throwError, throwValue, toLuaError, typeOf, tostring, first, list, pack, callable, nativeFn } = rt

const wrong = (i, name, expected, got) => throwError(`invalid argument #${i} to '${name}' (${expected} expected, got ${got === undefined ? "nil" : typeOf(got)})`)
export function num(v, i, name) {
	if (typeof v === "number") return v
	const n = typeof v === "string" ? rt.str2num(v) : undefined
	return n === undefined ? wrong(i, name, "number", v) : n
}
const optNum = (v, i, name, fallback) => (v === undefined ? fallback : num(v, i, name))
const int = (v, i, name) => Math.trunc(num(v, i, name))
const optInt = (v, i, name, fallback) => (v === undefined ? fallback : int(v, i, name))
function str(v, i, name) {
	if (typeof v === "string") return v
	return typeof v === "number" ? rt.num2str(v) : wrong(i, name, "string", v)
}
const tbl = (v, i, name) => (v instanceof LuaTable ? v : wrong(i, name, "table", v))
const func = (v, i, name) => (v instanceof LuaFunction ? v : wrong(i, name, "function", v))
const writable = (t) => t.ro && throwError("attempt to modify a readonly table")

// ---- math ----

// xoshiro-like small generator; seeded per process, or by math.randomseed.
let seed = (Date.now() ^ 0x9e3779b9) >>> 0
function nextRandom() {
	const step = () => {
		seed = (seed + 0x6d2b79f5) | 0
		let t = Math.imul(seed ^ (seed >>> 15), 1 | seed)
		t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
		return (t ^ (t >>> 14)) >>> 0
	}
	return (step() * 0x200000 + (step() >>> 11)) / 2 ** 53
}

const PERM = new Uint8Array(512)
{
	const base = [151,160,137,91,90,15,131,13,201,95,96,53,194,233,7,225,140,36,103,30,69,142,8,99,37,240,21,10,23,190,6,148,247,120,234,75,0,26,197,62,94,252,219,203,117,35,11,32,57,177,33,88,237,149,56,87,174,20,125,136,171,168,68,175,74,165,71,134,139,48,27,166,77,146,158,231,83,111,229,122,60,211,133,230,220,105,92,41,55,46,245,40,244,102,143,54,65,25,63,161,1,216,80,73,209,76,132,187,208,89,18,169,200,196,135,130,116,188,159,86,164,100,109,198,173,186,3,64,52,217,226,250,124,123,5,202,38,147,118,126,255,82,85,212,207,206,59,227,47,16,58,17,182,189,28,42,223,183,170,213,119,248,152,2,44,154,163,70,221,153,101,155,167,43,172,9,129,22,39,253,19,98,108,110,79,113,224,232,178,185,112,104,218,246,97,228,251,34,242,193,238,210,144,12,191,179,162,241,81,51,145,235,249,14,239,107,49,192,214,31,181,199,106,157,184,84,204,176,115,121,50,45,127,4,150,254,138,236,205,93,222,114,67,29,24,72,243,141,128,195,78,66,215,61,156,180]
	for (let i = 0; i < 512; i++) PERM[i] = base[i & 255]
}
const fade = (t) => t * t * t * (t * (t * 6 - 15) + 10)
const mix = (t, a, b) => a + t * (b - a)
function gradient(hash, x, y, z) {
	const h = hash & 15
	const u = h < 8 ? x : y
	const v = h < 4 ? y : h === 12 || h === 14 ? x : z
	return ((h & 1) === 0 ? u : -u) + ((h & 2) === 0 ? v : -v)
}
function noise(x, y, z) {
	const xf = Math.floor(x), yf = Math.floor(y), zf = Math.floor(z)
	const xi = xf & 255, yi = yf & 255, zi = zf & 255
	x -= xf
	y -= yf
	z -= zf
	const u = fade(x), v = fade(y), w = fade(z)
	const p = PERM
	const a = p[xi] + yi, aa = p[a] + zi, ab = p[a + 1] + zi
	const b = p[xi + 1] + yi, ba = p[b] + zi, bb = p[b + 1] + zi
	return mix(w,
		mix(v, mix(u, gradient(p[aa], x, y, z), gradient(p[ba], x - 1, y, z)), mix(u, gradient(p[ab], x, y - 1, z), gradient(p[bb], x - 1, y - 1, z))),
		mix(v, mix(u, gradient(p[aa + 1], x, y, z - 1), gradient(p[ba + 1], x - 1, y, z - 1)), mix(u, gradient(p[ab + 1], x, y - 1, z - 1), gradient(p[bb + 1], x - 1, y - 1, z - 1))))
}

const math = {
	random(m, n) {
		if (arguments.length === 0) return nextRandom()
		let low = 1
		let high
		if (arguments.length === 1) high = int(m, 1, "random")
		else {
			low = int(m, 1, "random")
			high = int(n, 2, "random")
		}
		if (low > high) throwError(`invalid argument #${arguments.length} to 'random' (interval is empty)`)
		return low + Math.floor(nextRandom() * (high - low + 1))
	},
	randomseed(n) {
		seed = int(n, 1, "randomseed") | 0
		return EMPTY
	},
	min(a, ...rest) {
		let r = num(a, 1, "min")
		for (let i = 0; i < rest.length; i++) {
			const v = num(rest[i], i + 2, "min")
			if (v < r) r = v
		}
		return r
	},
	max(a, ...rest) {
		let r = num(a, 1, "max")
		for (let i = 0; i < rest.length; i++) {
			const v = num(rest[i], i + 2, "max")
			if (v > r) r = v
		}
		return r
	},
	clamp(v, low, high) {
		v = num(v, 1, "clamp")
		low = num(low, 2, "clamp")
		high = num(high, 3, "clamp")
		if (!(low <= high)) throwError("invalid argument #3 to 'clamp' (max must be greater than or equal to min)")
		return v < low ? low : v > high ? high : v
	},
	round: (v) => {
		v = num(v, 1, "round")
		return v < 0 ? -Math.floor(-v + 0.5) : v - Math.floor(v) === 0.5 ? Math.ceil(v) : Math.round(v)
	},
	sign: (v) => ((v = num(v, 1, "sign")), v > 0 ? 1 : v < 0 ? -1 : 0),
	atan2: (y, x) => Math.atan2(num(y, 1, "atan2"), num(x, 2, "atan2")),
	pow: (a, b) => Math.pow(num(a, 1, "pow"), num(b, 2, "pow")),
	fmod: (a, b) => num(a, 1, "fmod") % num(b, 2, "fmod"),
	ldexp: (a, b) => num(a, 1, "ldexp") * 2 ** int(b, 2, "ldexp"),
	log(v, base) {
		v = num(v, 1, "log")
		if (base === undefined) return Math.log(v)
		if (base === 2) return Math.log2(v)
		return base === 10 ? Math.log10(v) : Math.log(v) / Math.log(num(base, 2, "log"))
	},
	deg: (v) => num(v, 1, "deg") * (180 / Math.PI),
	rad: (v) => num(v, 1, "rad") * (Math.PI / 180),
	modf(v) {
		v = num(v, 1, "modf")
		const whole = Math.trunc(v)
		return [whole, Number.isFinite(v) ? v - whole : 0]
	},
	frexp(v) {
		v = num(v, 1, "frexp")
		if (v === 0 || !Number.isFinite(v)) return [v, 0]
		let e = Math.max(-1023, Math.floor(Math.log2(Math.abs(v))) + 1)
		let m = v * 2 ** -e
		while (Math.abs(m) < 0.5) {
			m *= 2
			e--
		}
		while (Math.abs(m) >= 1) {
			m /= 2
			e++
		}
		return [m, e]
	},
	noise: (x, y, z) => noise(num(x, 1, "noise"), optNum(y, 2, "noise", 0), optNum(z, 3, "noise", 0)),
	lerp(a, b, t) {
		a = num(a, 1, "lerp")
		b = num(b, 2, "lerp")
		t = num(t, 3, "lerp")
		return t === 1 ? b : a + (b - a) * t
	},
	map(x, a, b, c, d) {
		a = num(a, 2, "map")
		c = num(c, 4, "map")
		return c + ((num(x, 1, "map") - a) * (num(d, 5, "map") - c)) / (num(b, 3, "map") - a)
	},
	isnan: (v) => Number.isNaN(num(v, 1, "isnan")),
	isinf: (v) => Math.abs(num(v, 1, "isinf")) === Infinity,
	isfinite: (v) => Number.isFinite(num(v, 1, "isfinite")),
}
for (const name of ["floor", "ceil", "abs", "sqrt", "sin", "cos", "tan", "asin", "acos", "atan", "sinh", "cosh", "tanh", "exp", "log10"]) {
	// Separate closures, so each keeps its own type feedback.
	math[name] = new Function("num", `const f=Math.${name};return function ${name}(v){return typeof v==="number"?f(v):f(num(v,1,"${name}"))}`)(num)
}
export const CONSTANTS = { "math.pi": String(Math.PI), "math.huge": "Infinity" }

// ---- string ----

const isAscii = (s) => {
	for (let i = 0; i < s.length; i++) if (s.charCodeAt(i) > 127) return false
	return true
}
// Text with other characters is handled as one JS character per byte, then converted back.
export const toBinary = (s) => (isAscii(s) ? s : Array.from(stringToBytes(s), (b) => String.fromCharCode(b)).join(""))
export const fromBinary = (s) => (isAscii(s) ? s : bytesToString(Uint8Array.from(s, (c) => c.charCodeAt(0))))
const captures = (r) => (r === undefined ? undefined : pack(r.map((c) => (typeof c === "string" ? fromBinary(c) : c))))

const string = {
	len: (s) => rt.byteLength(str(s, 1, "len")),
	upper: (s) => str(s, 1, "upper").replace(/[a-z]+/g, (m) => m.toUpperCase()),
	lower: (s) => str(s, 1, "lower").replace(/[A-Z]+/g, (m) => m.toLowerCase()),
	sub(s, i, j) {
		s = toBinary(str(s, 1, "sub"))
		const n = s.length
		i = int(i, 2, "sub")
		j = optInt(j, 3, "sub", -1)
		if (i < 0) i = Math.max(n + i + 1, 1)
		else if (i === 0) i = 1
		if (j < 0) j = n + j + 1
		return i > j ? "" : fromBinary(s.slice(i - 1, j))
	},
	rep(s, n, sep) {
		s = str(s, 1, "rep")
		n = int(n, 2, "rep")
		if (n <= 0) return ""
		return sep ? Array(n).fill(s).join(str(sep, 3, "rep")) : s.repeat(n)
	},
	reverse: (s) => fromBinary([...toBinary(str(s, 1, "reverse"))].reverse().join("")),
	byte(s, i, j) {
		s = toBinary(str(s, 1, "byte"))
		i = optInt(i, 2, "byte", 1)
		if (i < 0) i = s.length + i + 1
		j = optInt(j, 3, "byte", i)
		if (j < 0) j = s.length + j + 1
		i = Math.max(i, 1)
		j = Math.min(j, s.length)
		if (i === j) return s.charCodeAt(i - 1)
		const out = []
		for (; i <= j; i++) out.push(s.charCodeAt(i - 1))
		return out
	},
	char(...codes) {
		const text = codes.map((c, i) => {
			c = int(c, i + 1, "char")
			if (c < 0 || c > 255) throwError(`invalid argument #${i + 1} to 'char' (invalid value)`)
			return String.fromCharCode(c)
		})
		return fromBinary(text.join(""))
	},
	format: (f, ...args) => format(str(f, 1, "format"), args),
	split(s, sep) {
		s = str(s, 1, "split")
		sep = sep === undefined ? "," : str(sep, 2, "split")
		return LuaTable.from(sep === "" ? [...toBinary(s)].map(fromBinary) : s.split(sep))
	},
	find(s, p, init, plain) {
		s = toBinary(str(s, 1, "find"))
		p = toBinary(str(p, 2, "find"))
		init = optInt(init, 3, "find", 1)
		if (init < 0) init = Math.max(s.length + init + 1, 1)
		else if (init === 0) init = 1
		if (init > s.length + 1) return undefined
		if ((plain !== undefined && plain !== false) || !/[\^$*+?.()[\]%-]/.test(p)) {
			const at = s.indexOf(p, init - 1)
			return at < 0 ? undefined : [at + 1, at + p.length]
		}
		const r = patternFind(s, p, init - 1)
		return r === undefined ? undefined : [r.start + 1, r.end, ...r.captures.map((c) => (typeof c === "string" ? fromBinary(c) : c))]
	},
	match(s, p, init) {
		s = toBinary(str(s, 1, "match"))
		p = toBinary(str(p, 2, "match"))
		init = optInt(init, 3, "match", 1)
		if (init < 0) init = Math.max(s.length + init + 1, 1)
		else if (init === 0) init = 1
		if (init > s.length + 1) return undefined
		return captures(patternMatch(s, p, init - 1))
	},
	gmatch(s, p) {
		const step = patternGmatch(toBinary(str(s, 1, "gmatch")), toBinary(str(p, 2, "gmatch")))
		return nativeFn("gmatch", () => captures(step()))
	},
	gsub(s, p, repl, limit) {
		s = toBinary(str(s, 1, "gsub"))
		p = toBinary(str(p, 2, "gsub"))
		const max = limit === undefined ? Infinity : int(limit, 4, "gsub")
		let replace
		if (typeof repl === "string" || typeof repl === "number") {
			const template = toBinary(tostring(repl))
			replace = (whole, caps) => {
				if (!template.includes("%")) return template
				let out = ""
				for (let i = 0; i < template.length; i++) {
					const c = template[i]
					if (c !== "%") {
						out += c
						continue
					}
					const d = template[++i]
					if (d === "%") out += "%"
					else if (d >= "0" && d <= "9") {
						if (d === "0") out += whole
						else {
							const cap = caps[Number(d) - 1]
							if (cap === undefined) throwError(`invalid capture index %${d} in replacement string`)
							out += cap
						}
					} else throwError("invalid use of '%' in replacement string")
				}
				return out
			}
		} else if (repl instanceof LuaTable || repl instanceof LuaFunction) {
			replace = (whole, caps) => {
				const args = caps.map((c) => (typeof c === "string" ? fromBinary(c) : c))
				const v = repl instanceof LuaTable ? rt.index(repl, args[0]) : first(repl.s(...args))
				if (v === undefined || v === false) return whole
				if (typeof v !== "string" && typeof v !== "number") throwError(`invalid replacement value (a ${typeOf(v)})`)
				return toBinary(tostring(v))
			}
		} else wrong(3, "gsub", "string/function/table", repl)
		const r = patternGsub(s, p, replace, max)
		return [fromBinary(r.text), r.count]
	},
	pack: (f, ...args) => packValues(str(f, 1, "pack"), args),
	unpack: (f, s, at) => unpackValues(str(f, 1, "unpack"), str(s, 2, "unpack"), optInt(at, 3, "unpack", 1)),
	packsize: (f) => {
		let size = 0
		for (const op of packOps(str(f, 1, "packsize"))) {
			if (op.kind === "s" || op.kind === "z") throwError("invalid argument #1 to 'packsize' (variable-length format)")
			size += padding(op, size) + op.size
		}
		return size
	},
}

function* packOps(text) {
	const re = /([<>=! ])|(!\d*)|([bBhHlLjJTfdnxz])|([iI]\d*)|(s\d*)|(c\d+)|(.)/gy
	const native = { b: 1, B: 1, h: 2, H: 2, l: 8, L: 8, j: 8, J: 8, T: 4, f: 4, d: 8, n: 8, x: 1, z: 0 }
	let little = true
	let max = 1
	for (const m of text.matchAll(re)) {
		const c = m[0][0]
		if (c === "<" || c === "=") little = true
		else if (c === ">") little = false
		else if (c === "!") max = Number(m[0].slice(1)) || 8
		else if (c === " ") continue
		else if (m[7]) throwError(`invalid format option '${c}'`)
		else {
			const size = c === "i" || c === "I" || c === "s" ? Number(m[0].slice(1)) || 4 : c === "c" ? Number(m[0].slice(1)) : native[c]
			const kind = c === "f" ? "f" : c === "d" || c === "n" ? "d" : c === "x" || c === "z" || c === "s" || c === "c" ? c : /[bhlji]/.test(c) ? "int" : "uint"
			yield { kind, size, little, align: kind === "x" || kind === "z" || kind === "c" ? 1 : Math.min(size, max) }
		}
	}
}
const padding = (op, at) => (op.align - (at % op.align)) % op.align
function packValues(f, args) {
	const out = []
	let n = 0
	const integer = (v, size, little) => {
		let big = BigInt.asUintN(size * 8, BigInt(Math.trunc(v)))
		const bytes = []
		for (let i = 0; i < size; i++) {
			bytes.push(Number(big & 255n))
			big >>= 8n
		}
		out.push(...(little ? bytes : bytes.reverse()))
	}
	for (const op of packOps(f)) {
		for (let i = padding(op, out.length); i > 0; i--) out.push(0)
		if (op.kind === "x") {
			out.push(0)
			continue
		}
		const v = args[n++]
		if (op.kind === "int" || op.kind === "uint") integer(num(v, n + 1, "pack"), op.size, op.little)
		else if (op.kind === "f" || op.kind === "d") {
			const view = new DataView(new ArrayBuffer(op.size))
			if (op.kind === "f") view.setFloat32(0, num(v, n + 1, "pack"), op.little)
			else view.setFloat64(0, num(v, n + 1, "pack"), op.little)
			out.push(...new Uint8Array(view.buffer))
		} else {
			const bytes = [...stringToBytes(str(v, n + 1, "pack"))]
			if (op.kind === "s") integer(bytes.length, op.size, op.little)
			if (op.kind === "c") {
				if (bytes.length > op.size) throwError(`invalid argument #${n + 1} to 'pack' (string longer than given size)`)
				while (bytes.length < op.size) bytes.push(0)
			}
			for (const b of bytes) out.push(b)
			if (op.kind === "z") out.push(0)
		}
	}
	return bytesToString(Uint8Array.from(out))
}
function unpackValues(f, s, start) {
	const bytes = stringToBytes(s)
	const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength)
	const out = []
	let at = start < 0 ? bytes.length + start : start - 1
	const need = (n) => at + n > bytes.length && throwError("invalid argument #2 to 'unpack' (data string too short)")
	const integer = (size, little, signed) => {
		need(size)
		let big = 0n
		for (let i = 0; i < size; i++) big = (big << 8n) | BigInt(bytes[little ? at + size - 1 - i : at + i])
		at += size
		return Number(signed ? BigInt.asIntN(size * 8, big) : big)
	}
	for (const op of packOps(f)) {
		at += padding(op, at)
		if (op.kind === "x") at++
		else if (op.kind === "int" || op.kind === "uint") out.push(integer(op.size, op.little, op.kind === "int"))
		else if (op.kind === "f" || op.kind === "d") {
			need(op.size)
			out.push(op.kind === "f" ? view.getFloat32(at, op.little) : view.getFloat64(at, op.little))
			at += op.size
		} else if (op.kind === "z") {
			const end = bytes.indexOf(0, at)
			if (end < 0) throwError("invalid argument #2 to 'unpack' (unfinished string for format 'z')")
			out.push(bytesToString(bytes.subarray(at, end)))
			at = end + 1
		} else {
			const size = op.kind === "s" ? integer(op.size, op.little, false) : op.size
			need(size)
			out.push(bytesToString(bytes.subarray(at, at + size)))
			at += size
		}
	}
	out.push(at + 1)
	return pack(out)
}

// ---- table ----

const table = {
	insert(t, a, b) {
		tbl(t, 1, "insert")
		writable(t)
		const n = t.length()
		if (arguments.length === 2) {
			t.setNum(n + 1, a)
			return EMPTY
		}
		if (arguments.length !== 3) throwError("wrong number of arguments to 'insert'")
		const at = int(a, 2, "insert")
		if (at >= 1 && at <= n) {
			if (b === undefined) {
				for (let i = n; i >= at; i--) t.setNum(i + 1, t.get(i))
				t.setNum(at, undefined)
			} else {
				t.arr.splice(at, 0, b)
				if (t.numeric > 0) t.migrate()
			}
		} else t.setNum(at, b)
		return EMPTY
	},
	remove(t, at) {
		tbl(t, 1, "remove")
		writable(t)
		const n = t.length()
		at = optInt(at, 2, "remove", n)
		if (at < 1 || at > n) return EMPTY
		const v = t.arr[at]
		if (at === n) t.setNum(n, undefined)
		else {
			const { arr } = t
			arr.splice(at, 1)
			while (arr.length > 1 && arr[arr.length - 1] === undefined) arr.pop()
		}
		return v
	},
	concat(t, sep, i, j) {
		tbl(t, 1, "concat")
		sep = sep === undefined ? "" : str(sep, 2, "concat")
		i = optInt(i, 3, "concat", 1)
		j = optInt(j, 4, "concat", t.length())
		let out = ""
		for (let k = i; k <= j; k++) {
			const v = t.get(k)
			if (typeof v !== "string" && typeof v !== "number") throwError(`invalid value (${typeOf(v)}) at index ${k} in table for 'concat'`)
			out += k > i ? sep + tostring(v) : tostring(v)
		}
		return out
	},
	unpack(t, i, j) {
		tbl(t, 1, "unpack")
		if (i === undefined && j === undefined) return pack(t.arr.slice(1))
		i = optInt(i, 2, "unpack", 1)
		j = optInt(j, 3, "unpack", t.length())
		if (j - i >= 1e6) throwError("too many results to unpack")
		const out = []
		for (; i <= j; i++) out.push(t.get(i))
		return pack(out)
	},
	pack(...values) {
		const n = values.length
		values.unshift(undefined)
		const t = rt.makeList(values)
		t.setStr("n", n)
		return t
	},
	create(n, v) {
		n = int(n, 1, "create")
		if (n < 0 || n > 2 ** 26) throwError("invalid argument #1 to 'create' (size out of range)")
		const t = new LuaTable()
		if (v !== undefined && n > 0) {
			t.arr = Array(n + 1).fill(v)
			t.arr[0] = undefined
		}
		return t
	},
	clear(t) {
		tbl(t, 1, "clear")
		writable(t)
		const empty = new LuaTable()
		t.h = empty.h
		t.arr = empty.arr
		t.map = null
		t.numeric = t.dead = 0
		t.ix = empty.ix
		return EMPTY
	},
	clone(t) {
		tbl(t, 1, "clone")
		if (t.mt.h.__metatable !== undefined) throwError("invalid argument #1 to 'clone' (table has a protected metatable)")
		const copy = new LuaTable()
		for (const k of Object.keys(t.h)) if (t.h[k] !== undefined) copy.setStr(k, t.h[k])
		if (t.arr.length > 1) copy.arr = t.arr.slice()
		if (t.map !== null) copy.map = new Map(t.map)
		copy.numeric = t.numeric
		copy.mt = t.mt
		return copy
	},
	freeze(t) {
		tbl(t, 1, "freeze")
		if (t.ro) throwError("table is already frozen")
		if (t.mt.h.__metatable !== undefined) throwError("table has a protected metatable")
		t.ro = true
		return t
	},
	isfrozen: (t) => tbl(t, 1, "isfrozen").ro,
	find(t, v, init) {
		tbl(t, 1, "find")
		init = optInt(init, 3, "find", 1)
		if (init < 1) throwError("invalid argument #3 to 'find' (index out of range)")
		for (let i = init; ; i++) {
			const e = t.get(i)
			if (e === undefined) return undefined
			if (rt.equals(e, v)) return i
		}
	},
	maxn(t) {
		tbl(t, 1, "maxn")
		let n = t.length()
		if (t.map !== null) for (const k of t.map.keys()) if (typeof k === "number" && k > n) n = k
		return n
	},
	move(a, from, to, at, b) {
		tbl(a, 1, "move")
		from = int(from, 2, "move")
		to = int(to, 3, "move")
		at = int(at, 4, "move")
		b = b === undefined ? a : tbl(b, 5, "move")
		writable(b)
		if (to >= from) {
			if (at > to || at <= from || a !== b) for (let i = 0; i <= to - from; i++) b.setNum(at + i, a.get(from + i))
			else for (let i = to - from; i >= 0; i--) b.setNum(at + i, a.get(from + i))
		}
		return b
	},
	sort(t, less) {
		tbl(t, 1, "sort")
		writable(t)
		const items = t.arr.slice(1)
		if (less !== undefined) func(less, 2, "sort")
		if (items.length < 2) return EMPTY
		const compare = less === undefined ? rt.lt : (a, b) => {
			const r = first(less.s(a, b))
			return r !== undefined && r !== false
		}
		if (items.includes(undefined)) compare(undefined, items.find((v) => v !== undefined))
		// A comparator that calls an element smaller than itself (">=" instead of ">") breaks the engine's sort too.
		if (compare(items[0], items[0])) throwError("invalid order function for sorting")
		items.sort((a, b) => (compare(a, b) ? -1 : compare(b, a) ? 1 : 0))
		items.unshift(undefined)
		t.arr = items
		return EMPTY
	},
	foreach(t, f) {
		const it = new rt.TableIterator(tbl(t, 1, "foreach"))
		while (it.next()) {
			const r = func(f, 2, "foreach").s(it.k, it.v)
			if (first(r) !== undefined) return r
		}
		return EMPTY
	},
	foreachi(t, f) {
		for (let i = 1; i <= tbl(t, 1, "foreachi").length(); i++) {
			const r = func(f, 2, "foreachi").s(i, t.get(i))
			if (first(r) !== undefined) return r
		}
		return EMPTY
	},
	getn: (t) => tbl(t, 1, "getn").length(),
}

// ---- bit32 ----

const u32 = (v, i, name) => {
	v = num(v, i, name)
	return v >= 0 && v <= 0xffffffff ? v >>> 0 : Number(BigInt.asUintN(32, BigInt(Math.trunc(v) || 0)))
}
const fold = (name, start, op) => (...values) => {
	let r = start
	for (let i = 0; i < values.length; i++) r = op(r, u32(values[i], i + 1, name))
	return r >>> 0
}
const field = (at, width, name) => {
	if (at < 0) throwError(`invalid argument #2 to '${name}' (field cannot be negative)`)
	if (width < 1) throwError(`invalid argument #3 to '${name}' (width must be positive)`)
	if (at + width > 32) throwError("trying to access non-existent bits")
	return width === 32 ? 0xffffffff : 2 ** width - 1
}
const shiftLeft = (v, n) => (n < 0 ? shiftRight(v, -n) : n > 31 ? 0 : (v << n) >>> 0)
const shiftRight = (v, n) => (n < 0 ? shiftLeft(v, -n) : n > 31 ? 0 : v >>> n)
const bit32 = {
	band: fold("band", 0xffffffff, (a, b) => a & b),
	bor: fold("bor", 0, (a, b) => a | b),
	bxor: fold("bxor", 0, (a, b) => a ^ b),
	btest: (...v) => bit32.band(...v) !== 0,
	bnot: (v) => ~u32(v, 1, "bnot") >>> 0,
	lshift: (v, n) => shiftLeft(u32(v, 1, "lshift"), int(n, 2, "lshift")),
	rshift: (v, n) => shiftRight(u32(v, 1, "rshift"), int(n, 2, "rshift")),
	arshift(v, n) {
		v = u32(v, 1, "arshift")
		n = int(n, 2, "arshift")
		return n < 0 ? shiftLeft(v, -n) : ((v | 0) >> Math.min(n, 31)) >>> 0
	},
	lrotate(v, n) {
		v = u32(v, 1, "lrotate")
		n = int(n, 2, "lrotate") & 31
		return ((v << n) | (n ? v >>> (32 - n) : 0)) >>> 0
	},
	rrotate: (v, n) => bit32.lrotate(u32(v, 1, "rrotate"), -int(n, 2, "rrotate")),
	extract(v, at, width) {
		v = u32(v, 1, "extract")
		at = int(at, 2, "extract")
		const mask = field(at, optInt(width, 3, "extract", 1), "extract")
		return ((v >>> at) & mask) >>> 0
	},
	replace(v, r, at, width) {
		v = u32(v, 1, "replace")
		r = u32(r, 2, "replace")
		at = int(at, 3, "replace")
		const mask = field(at, optInt(width, 4, "replace", 1), "replace")
		return ((v & ~(mask << at)) | ((r & mask) << at)) >>> 0
	},
	countlz: (v) => Math.clz32(u32(v, 1, "countlz")),
	countrz: (v) => ((v = u32(v, 1, "countrz")), v === 0 ? 32 : 31 - Math.clz32(v & -v)),
	byteswap: (v) => ((v = u32(v, 1, "byteswap")), ((v >>> 24) | ((v >>> 8) & 0xff00) | ((v << 8) & 0xff0000) | (v << 24)) >>> 0),
}

// ---- buffer ----

const buf = (v, name) => (v instanceof LuaBuffer ? v : wrong(1, name, "buffer", v))
const range = (b, at, size) => {
	if (at < 0 || size < 0 || at + size > b.bytes.length) throwError("buffer access out of bounds")
}
const buffer = {
	create(n) {
		n = int(n, 1, "create")
		if (n < 0 || n > 2 ** 30) throwError("invalid argument #1 to 'create' (size)")
		return new LuaBuffer(n)
	},
	fromstring: (s) => new LuaBuffer(stringToBytes(str(s, 1, "fromstring")).slice()),
	tostring: (b) => bytesToString(buf(b, "tostring").bytes),
	len: (b) => buf(b, "len").bytes.length,
	copy(target, at, source, from, count) {
		buf(target, "copy")
		at = int(at, 2, "copy")
		if (!(source instanceof LuaBuffer)) wrong(3, "copy", "buffer", source)
		from = optInt(from, 4, "copy", 0)
		count = optInt(count, 5, "copy", source.bytes.length - from)
		range(source, from, count)
		range(target, at, count)
		target.bytes.set(source.bytes.slice(from, from + count), at)
		return EMPTY
	},
	fill(b, at, value, count) {
		buf(b, "fill")
		at = int(at, 2, "fill")
		count = optInt(count, 4, "fill", b.bytes.length - at)
		range(b, at, count)
		b.bytes.fill(int(value, 3, "fill") & 255, at, at + count)
		return EMPTY
	},
	readstring(b, at, count) {
		buf(b, "readstring")
		at = int(at, 2, "readstring")
		count = int(count, 3, "readstring")
		range(b, at, count)
		return bytesToString(b.bytes.subarray(at, at + count))
	},
	writestring(b, at, s, count) {
		buf(b, "writestring")
		at = int(at, 2, "writestring")
		const bytes = stringToBytes(str(s, 3, "writestring"))
		count = optInt(count, 4, "writestring", bytes.length)
		if (count > bytes.length) throwError("string length overflow")
		range(b, at, count)
		b.bytes.set(bytes.subarray(0, count), at)
		return EMPTY
	},
	readbits(b, at, count) {
		buf(b, "readbits")
		at = int(at, 2, "readbits")
		count = int(count, 3, "readbits")
		if (count < 0 || count > 32) throwError("bit count is out of range of [0; 32]")
		if (at < 0 || at + count > b.bytes.length * 8) throwError("buffer access out of bounds")
		let r = 0
		for (let i = 0; i < count; i++) if ((b.bytes[(at + i) >> 3] >> ((at + i) & 7)) & 1) r += 2 ** i
		return r
	},
	writebits(b, at, count, value) {
		buf(b, "writebits")
		at = int(at, 2, "writebits")
		count = int(count, 3, "writebits")
		value = u32(value, 4, "writebits")
		if (count < 0 || count > 32) throwError("bit count is out of range of [0; 32]")
		if (at < 0 || at + count > b.bytes.length * 8) throwError("buffer access out of bounds")
		for (let i = 0; i < count; i++) {
			const bit = 1 << ((at + i) & 7)
			if ((value >>> i) & 1) b.bytes[(at + i) >> 3] |= bit
			else b.bytes[(at + i) >> 3] &= ~bit
		}
		return EMPTY
	},
}
for (const [name, getter, size] of [["i8", "Int8", 1], ["u8", "Uint8", 1], ["i16", "Int16", 2], ["u16", "Uint16", 2], ["i32", "Int32", 4], ["u32", "Uint32", 4], ["f32", "Float32", 4], ["f64", "Float64", 8]]) {
	const get = "get" + getter
	const set = "set" + getter
	buffer["read" + name] = (b, at) => {
		buf(b, "read" + name)
		at = int(at, 2, "read" + name)
		range(b, at, size)
		return b.view[get](at, true)
	}
	buffer["write" + name] = (b, at, v) => {
		buf(b, "write" + name)
		at = int(at, 2, "write" + name)
		v = num(v, 3, "write" + name)
		range(b, at, size)
		b.view[set](at, v, true)
		return EMPTY
	}
}

// ---- utf8 ----

const decodeAt = (bytes, i) => {
	const b = bytes[i]
	if (b < 0x80) return [b, 1]
	const size = b >= 0xf0 && b < 0xf5 ? 4 : b >= 0xe0 ? 3 : b >= 0xc2 && b < 0xe0 ? 2 : 0
	if (!size || i + size > bytes.length || b > 0xf4) return null
	let point = b & (0x7f >> size)
	for (let j = 1; j < size; j++) {
		if ((bytes[i + j] & 0xc0) !== 0x80) return null
		point = point * 64 + (bytes[i + j] & 63)
	}
	return [point, size]
}
const relative = (i, n) => (i >= 0 ? i : i + n + 1)
const segmenter = new Intl.Segmenter("en", { granularity: "grapheme" })
const utf8 = {
	char: (...codes) => codes.map((c, i) => {
		c = int(c, i + 1, "char")
		if (c < 0 || c > 0x10ffff) throwError(`invalid argument #${i + 1} to 'char' (value out of range)`)
		return String.fromCodePoint(c)
	}).join(""),
	len(s, i, j) {
		const bytes = stringToBytes(str(s, 1, "len"))
		let at = relative(optInt(i, 2, "len", 1), bytes.length) - 1
		const end = relative(optInt(j, 3, "len", -1), bytes.length) - 1
		if (at < 0 || at > bytes.length) throwError("invalid argument #2 to 'len' (initial position out of string)")
		let n = 0
		while (at <= end) {
			const r = decodeAt(bytes, at)
			if (!r) return [undefined, at + 1]
			at += r[1]
			n++
		}
		return n
	},
	codepoint(s, i, j) {
		const bytes = stringToBytes(str(s, 1, "codepoint"))
		let at = relative(optInt(i, 2, "codepoint", 1), bytes.length)
		const end = relative(optInt(j, 3, "codepoint", at), bytes.length)
		if (at < 1) throwError("invalid argument #2 to 'codepoint' (out of range)")
		if (end > bytes.length) throwError("invalid argument #3 to 'codepoint' (out of range)")
		const out = []
		for (at--; at < end; ) {
			const r = decodeAt(bytes, at)
			if (!r) throwError("invalid UTF-8 code")
			out.push(r[0])
			at += r[1]
		}
		return pack(out)
	},
	offset(s, n, i) {
		const bytes = stringToBytes(str(s, 1, "offset"))
		n = int(n, 2, "offset")
		let at = relative(optInt(i, 3, "offset", n > 0 ? 1 : bytes.length + 1), bytes.length) - 1
		if (at < 0 || at > bytes.length) throwError("invalid argument #3 to 'offset' (position out of range)")
		const inside = (p) => (bytes[p] & 0xc0) === 0x80
		if (n === 0) {
			while (at > 0 && inside(at)) at--
			return at + 1
		}
		if (inside(at)) throwError("initial position is a continuation byte")
		if (n < 0) {
			while (n < 0 && at > 0) {
				do at--
				while (at > 0 && inside(at))
				n++
			}
		} else {
			n--
			while (n > 0 && at < bytes.length) {
				do at++
				while (inside(at))
				n--
			}
		}
		return n === 0 ? at + 1 : undefined
	},
	codes(s) {
		const bytes = stringToBytes(str(s, 1, "codes"))
		let at = 0
		return nativeFn("codes", () => {
			if (at >= bytes.length) return undefined
			const r = decodeAt(bytes, at)
			if (!r) throwError("invalid UTF-8 code")
			const start = at + 1
			at += r[1]
			return [start, r[0]]
		})
	},
	graphemes(s) {
		const parts = segmenter.segment(str(s, 1, "graphemes"))[Symbol.iterator]()
		let at = 0
		return nativeFn("graphemes", () => {
			const step = parts.next()
			if (step.done) return undefined
			const start = at + 1
			at += rt.byteLength(step.value.segment)
			return [start, at]
		})
	},
	nfcnormalize: (s) => str(s, 1, "nfcnormalize").normalize("NFC"),
	nfdnormalize: (s) => str(s, 1, "nfdnormalize").normalize("NFD"),
}

// ---- os, debug, coroutine ----

const now = () => state.vm?.time?.() ?? Date.now() / 1000
const two = (n) => String(n).padStart(2, "0")
const DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
const os = {
	clock: () => state.vm?.clock?.() ?? performance.now() / 1000,
	time(t) {
		if (t === undefined) return Math.floor(now())
		const get = (k, fallback) => {
			const v = tbl(t, 1, "time").get(k) ?? fallback
			return v === undefined ? throwError(`field '${k}' missing in date table`) : int(v, 1, "time")
		}
		return Date.UTC(get("year"), get("month") - 1, get("day"), get("hour", 12), get("min", 0), get("sec", 0)) / 1000
	},
	difftime: (a, b) => num(a, 1, "difftime") - optNum(b, 2, "difftime", 0),
	date(f, t) {
		f = f === undefined ? "%c" : str(f, 1, "date")
		const d = new Date(Math.floor(optNum(t, 2, "date", now())) * 1000)
		if (f[0] === "!") f = f.slice(1) // the simulated machine runs in UTC, so both forms agree
		const yday = Math.floor((d - Date.UTC(d.getUTCFullYear(), 0, 1)) / 86400000) + 1
		if (f.startsWith("*t")) {
			return LuaTable.from({ year: d.getUTCFullYear(), month: d.getUTCMonth() + 1, day: d.getUTCDate(), hour: d.getUTCHours(), min: d.getUTCMinutes(), sec: d.getUTCSeconds(), wday: d.getUTCDay() + 1, yday, isdst: false })
		}
		const hour = d.getUTCHours()
		const parts = {
			a: () => DAYS[d.getUTCDay()].slice(0, 3), A: () => DAYS[d.getUTCDay()], b: () => MONTHS[d.getUTCMonth()].slice(0, 3), B: () => MONTHS[d.getUTCMonth()],
			d: () => two(d.getUTCDate()), H: () => two(hour), I: () => two(hour % 12 || 12), j: () => String(yday).padStart(3, "0"), m: () => two(d.getUTCMonth() + 1),
			M: () => two(d.getUTCMinutes()), p: () => (hour < 12 ? "AM" : "PM"), S: () => two(d.getUTCSeconds()), w: () => String(d.getUTCDay()),
			x: () => fill("%m/%d/%y"), X: () => fill("%H:%M:%S"), c: () => fill("%a %b ") + String(d.getUTCDate()).padStart(2) + fill(" %H:%M:%S %Y"),
			y: () => two(d.getUTCFullYear() % 100), Y: () => String(d.getUTCFullYear()), Z: () => "UTC", z: () => "+0000", "%": () => "%",
		}
		const fill = (text) => text.replace(/%(.?)/g, (_, c) => (parts[c] ? parts[c]() : throwError("invalid argument #1 to 'date' (invalid conversion specifier)")))
		return fill(f)
	},
}

const debug = {
	traceback(...args) {
		if (args[0] instanceof Thread) args.shift()
		const [message, level] = args
		if (message !== undefined && typeof message !== "string" && typeof message !== "number") return message
		const error = state.handling
		const frames = error ? error.frames : rt.currentFrames(debug.traceback).slice(Math.max(0, optInt(level, 2, "traceback", 1) - 1))
		const text = rt.formatFrames(frames)
		return message === undefined ? text + "\n" : `${message}\n${text}\n`
	},
	info(...args) {
		if (args[0] instanceof Thread) args.shift()
		const [target, options] = args
		let frame
		if (target instanceof LuaFunction) frame = { proto: target.p, chunk: target.p.chunk?.name ?? "[C]", line: target.p.line, name: target.name, fn: target }
		else {
			frame = rt.currentFrames(debug.info)[num(target, 1, "info") - 1]
			if (!frame) return EMPTY
		}
		const out = []
		for (const c of str(options, 2, "info")) {
			if (c === "s") out.push(frame.chunk)
			else if (c === "l") out.push(frame.line)
			else if (c === "n") out.push(frame.name)
			else if (c === "f") out.push(frame.fn)
			else if (c === "a") out.push(frame.proto.arity, frame.proto.vararg)
			else throwError("invalid argument #2 to 'info' (invalid option)")
		}
		return pack(out)
	},
	profilebegin: () => EMPTY,
	profileend: () => EMPTY,
	setmemorycategory: () => EMPTY,
	resetmemorycategory: () => EMPTY,
	getmemorycategory: () => "",
}

const thread = (v, name) => (v instanceof Thread ? v : wrong(1, name, "thread", v))
const coroutine = {
	create: (f) => new Thread(state.vm, func(f, 1, "create")),
	resume(co, ...args) {
		const r = rt.resume(thread(co, "resume"), args)
		return r.status === "error" ? [false, r.error.value] : [true, ...r.values]
	},
	wrap(f) {
		const co = new Thread(state.vm, func(f, 1, "wrap"))
		return nativeFn("wrap", (...args) => {
			const r = rt.resume(co, args)
			if (r.status === "error") throw r.error
			return pack(r.values)
		})
	},
	status: (co) => thread(co, "status").status,
	running: () => state.thread ?? state.vm.main,
	isyieldable: () => state.thread !== null,
	close(co) {
		thread(co, "close")
		if (co.status !== "suspended" && co.status !== "dead") throwError(`cannot close ${co.status} coroutine`)
		const error = rt.closeThread(co)
		return error ? [false, error.value] : true
	},
}

// ---- globals ----

const truthy = (v) => v !== undefined && v !== false
const base = {
	type: rt.baseType,
	typeof: rt.typeOf,
	tostring(v) {
		if (arguments.length === 0) throwError("missing argument #1 to 'tostring'")
		return tostring(v)
	},
	tonumber(v, radix) {
		if (radix === undefined || radix === 10) {
			if (arguments.length === 0) throwError("missing argument #1 to 'tonumber'")
			return typeof v === "number" ? v : typeof v === "string" ? rt.str2num(v) : undefined
		}
		radix = int(radix, 2, "tonumber")
		if (radix < 2 || radix > 36) throwError("invalid argument #2 to 'tonumber' (base out of range)")
		let text = str(v, 1, "tonumber").trim().toLowerCase()
		if (radix === 16) text = text.replace(/^0x/, "")
		let r = 0
		for (const c of text) {
			const d = parseInt(c, 36)
			if (!(d < radix)) return undefined
			r = r * radix + d
		}
		return text === "" ? undefined : r
	},
	select(n, ...rest) {
		if (n === "#") return rest.length
		n = int(n, 1, "select")
		if (n < 0) n = rest.length + n
		else n--
		if (n < 0) throwError("invalid argument #1 to 'select' (index out of range)")
		return pack(rest.slice(n))
	},
	assert(v, message) {
		if (v === undefined || v === false) {
			if (arguments.length === 0) throwError("missing argument #1 to 'assert'")
			throwValue(arguments.length > 1 ? message : "assertion failed!", 0)
		}
		if (arguments.length === 1) return v
		return [...arguments]
	},
	error: (v, level) => throwValue(v, optInt(level, 2, "error", 1)),
	setmetatable(t, mt) {
		tbl(t, 1, "setmetatable")
		if (mt !== undefined && !(mt instanceof LuaTable)) wrong(2, "setmetatable", "nil or table", mt)
		if (t.mt.h.__metatable !== undefined) throwError("cannot change a protected metatable")
		writable(t)
		t.metatable = mt
		return t
	},
	getmetatable(v) {
		if (typeof v === "string") return "The metatable is locked"
		if (v instanceof Userdata) return "The metatable is locked"
		if (!(v instanceof LuaTable) || v.mt === rt.NO_META) return undefined
		return v.mt.h.__metatable ?? v.mt
	},
	rawget: (t, k) => tbl(t, 1, "rawget").get(k),
	rawset(t, k, v) {
		tbl(t, 1, "rawset")
		writable(t)
		t.set(k, v)
		return t
	},
	rawequal: (a, b) => a === b,
	rawlen: (t) => (typeof t === "string" ? rt.byteLength(t) : tbl(t, 1, "rawlen").length()),
	next: rt.next,
	unpack: table.unpack,
	newproxy(meta) {
		const t = new LuaTable()
		if (truthy(meta)) t.metatable = new LuaTable()
		return t
	},
	gcinfo: () => Math.floor(process.memoryUsage().heapUsed / 1024),
}

const LIBRARIES = { math, string, table, bit32, buffer, utf8, os, debug, coroutine }

// Functions compiled code calls directly. The rest go through a table lookup like any other function.
export const implementations = {}
export const DIRECT = new Set()
const direct = (name, f) => {
	implementations[name] = f
	DIRECT.add(name)
}
for (const [lib, members] of Object.entries(LIBRARIES)) {
	if (lib === "coroutine") continue
	for (const [name, f] of Object.entries(members)) direct(`${lib}.${name}`, f)
}
for (const name of ["type", "typeof", "tostring", "tonumber", "select", "assert", "error", "setmetatable", "getmetatable", "rawget", "rawset", "rawequal", "rawlen", "next", "unpack"]) direct(name, base[name])

// Direct functions that always return a number.
export const NUMERIC = new Set([
	...Object.keys(math).filter((n) => !["modf", "frexp", "randomseed", "isnan", "isinf", "isfinite"].includes(n)).map((n) => "math." + n),
	...Object.keys(bit32).filter((n) => n !== "btest").map((n) => "bit32." + n),
	...Object.keys(buffer).filter((n) => /^read[iuf]|^len$|^readbits$/.test(n)).map((n) => "buffer." + n),
	"string.len", "os.clock", "os.time", "os.difftime", "rawlen", "table.maxn", "table.getn",
])
// Direct functions that always return exactly one value.
export const SINGLE = new Set([
	...NUMERIC,
	"math.isnan", "math.isinf", "math.isfinite", "bit32.btest",
	"string.upper", "string.lower", "string.sub", "string.rep", "string.reverse", "string.char", "string.format", "string.split", "string.gmatch", "string.pack",
	"table.concat", "table.pack", "table.create", "table.clone", "table.freeze", "table.isfrozen", "table.find", "table.move",
	"buffer.create", "buffer.fromstring", "buffer.tostring", "buffer.readstring", "utf8.char", "utf8.offset", "utf8.codes", "utf8.graphemes",
	"os.date", "type", "typeof", "tostring", "tonumber", "setmetatable", "getmetatable", "rawget", "rawset", "rawequal",
])
// Used only to recognise `for ... in pairs(t)`.
DIRECT.add("pairs")
DIRECT.add("ipairs")

const libraryTables = {}
for (const [lib, members] of Object.entries(LIBRARIES)) {
	const t = new LuaTable()
	for (const [name, f] of Object.entries(members)) t.setStr(name, nativeFn(name, f))
	libraryTables[lib] = t
}
{
	const yieldFn = nativeFn("yield", null)
	yieldFn.h = (...args) => {
		if (state.thread === null) throwError("attempt to yield from outside a coroutine")
		state.thread.yielded = args
		return YIELD
	}
	yieldFn.s = () => rt.yieldedInSync("yield")
	yieldFn.g = function* (...args) {
		yieldFn.h(...args)
		return yield YIELD
	}
	libraryTables.coroutine.setStr("yield", yieldFn)
}
libraryTables.math.setStr("pi", Math.PI)
libraryTables.math.setStr("huge", Infinity)
libraryTables.utf8.setStr("charpattern", "[\0-\x7F\uDCC2-\uDCF4][\uDC80-\uDCBF]*")
for (const t of Object.values(libraryTables)) t.ro = true
rt.setStringMethods(libraryTables.string)

const baseFunctions = {}
for (const [name, f] of Object.entries(base)) baseFunctions[name] = nativeFn(name, f)
rt.setNextFunction(baseFunctions.next)
baseFunctions.pairs = nativeFn("pairs", (t) => [baseFunctions.next, tbl(t, 1, "pairs"), undefined])
{
	const step = nativeFn("ipairs", (t, i) => {
		const v = rt.index(t, i + 1)
		return v === undefined ? undefined : [i + 1, v]
	})
	baseFunctions.ipairs = nativeFn("ipairs", (t) => [step, tbl(t, 1, "ipairs"), 0])
}
implementations.pairs = baseFunctions.pairs.s
implementations.ipairs = baseFunctions.ipairs.s

const succeeded = (r) => (r instanceof Array ? [true, ...r] : [true, r])
const failed = (e) => [false, toLuaError(e).value]
function handled(e, handler) {
	const error = toLuaError(e)
	const outer = state.handling
	state.handling = error // debug.traceback inside the handler describes the place that failed
	try {
		return [false, ...list(callable(handler).s(error.value))]
	} finally {
		state.handling = outer
	}
}
const SLOW = { fast: false, lua: false, name: "", line: -1, chunk: null, arity: 0, vararg: true }
const guarded = (name, s, g) => {
	const f = new LuaFunction(SLOW, s, g)
	f.hostName = name
	return f
}
baseFunctions.pcall = guarded("pcall", (f, ...args) => {
	try {
		return succeeded(callable(f).s(...args))
	} catch (e) {
		return failed(e)
	}
}, function* (f, ...args) {
	try {
		return succeeded(yield* rt.callGenerator(f, args))
	} catch (e) {
		return failed(e)
	}
})
baseFunctions.xpcall = guarded("xpcall", (f, handler, ...args) => {
	try {
		return succeeded(callable(f).s(...args))
	} catch (e) {
		return handled(e, handler)
	}
}, function* (f, handler, ...args) {
	try {
		return succeeded(yield* rt.callGenerator(f, args))
	} catch (e) {
		return handled(e, handler)
	}
})

// Fills a fresh globals table. Library tables are frozen and shared by every VM.
export function installGlobals(globals) {
	for (const [name, t] of Object.entries(libraryTables)) globals.setStr(name, t)
	for (const [name, f] of Object.entries(baseFunctions)) globals.setStr(name, f)
	globals.setStr("_VERSION", "Luau")
	globals.setStr("_G", new LuaTable())
	globals.setStr("shared", new LuaTable())
	globals.setStr("print", nativeFn("print", (...args) => {
		console.log(args.map(tostring).join(" "))
		return EMPTY
	}))
	globals.setStr("warn", nativeFn("warn", (...args) => {
		console.warn(args.map(tostring).join(" "))
		return EMPTY
	}))
}
export const isLibrary = (t) => t instanceof LuaTable && t.ro && Object.values(libraryTables).includes(t)
