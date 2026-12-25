// What the parser and the linter must reject or accept.
import assert from "node:assert/strict"
import { parse, lint, LuauSyntaxError, createVM, hostFn, YIELD, Userdata, LuaTable } from "../../tools/luau/index.mjs"

const rejects = (source, line, text) => {
	assert.throws(() => parse(source, "t"), (e) => {
		assert.ok(e instanceof LuauSyntaxError, String(e))
		assert.equal(e.line, line, `${source}: ${e.message}`)
		assert.ok(e.message.includes(text), `"${e.message}" should mention "${text}"`)
		return true
	})
}
const rules = (source) => lint(parse(source, "t"), { filename: "t" }).map((d) => `${d.line} ${d.rule}`)
const has = (source, rule) => assert.ok(rules(source).includes(rule), `${rule} missing from ${rules(source)}`)
const clean = (source) => assert.deepEqual(rules(source), [])

export default {
	"syntax errors point at the right line": () => {
		rejects("local x =\nif", 2, "Expected")
		rejects("if x then\n\nlocal y = 1", 3, "to close 'then' at line 1")
		rejects("if x = 1 then end", 1, "did you mean '=='")
		rejects("foo\n(bar)", 2, "Ambiguous syntax")
		rejects("a:b\n('x')", 2, "Ambiguous syntax")
		rejects("local s = 'abc\n", 1, "Malformed string")
		rejects("return 1\nlocal x", 2, "Expected <eof>")
		rejects("break", 1, "inside a loop")
		rejects("for i = 1, 2 do local function f() continue end end", 1, "inside a loop")
		rejects("local function f() return ... end", 1, "outside of a vararg function")
		rejects("x + 1", 1, "Incomplete statement")
		rejects("f() = 1", 1, "must be a variable or a field")
		rejects("local t = { a = 1\nb = 2 }", 2, "forget a comma")
		rejects("local x != 1", 1, "")
		rejects("goto done", 1, "")
		rejects("local a = 0x", 1, "Malformed number")
		rejects("--[[ open", 1, "Malformed comment")
	},
	"accepted syntax": () => {
		for (const source of [
			"local x = foo\n(bar):baz()", "type T = { read x: number, [string]: any }", "export type F<T..., U = number> = (T...) -> ()",
			"local f: <T>(T) -> T = nil", "type A = Map<string, Array<number>>", "@native function f() end", "local a = if b then c else d",
			"local type = 1 type = 2", "return function<T>(x: T): (T, ...T) return x end", "a.b['c']:d { 1 } 'x'", ";", "local x: (number | string)? = 1",
			"type U = | 'a' | 'b'", "for _, x: number in t do continue end", "local function f(cb: () -> ()): () -> () return cb end",
		]) parse(source.replace(/^;$/, ""), "t")
	},
	"undefined and misused globals": () => {
		has("print(foo)", "1 unknown-global")
		has("foo = 1", "1 global-write")
		has("wait(1)", "1 deprecated-global")
		has("local function a() return b() end\nlocal function b() end\na()", "1 use-before-local")
		clean("local type = type print(type(1))")
		clean("print(math.pi, game, workspace, Enum, Vector3.new())")
	},
	"suspicious code": () => {
		has("local x = 1", "1 unused-local")
		has("local a = 1\nlocal a = 2\nprint(a)", "2 shadowed-local")
		has("do return end\nprint(1)", "2 unreachable-code")
		has("while true do end\nprint(1)", "2 unreachable-code")
		has("print({ a = 1, a = 2 })", "1 duplicate-key")
		has("print(not game == 1)", "1 misplaced-not")
		has("repeat if game then continue end local x = 1 until x == 1", "1 continue-skips-local")
		clean("repeat local x = 1 if game then continue end until x == 1")
		clean("while true do if game then break end end print(1)")
		clean("local _unused = 1 for _ = 1, 2 do end")
	},
	"host functions, yields and userdata": () => {
		class Point extends Userdata {
			constructor(x) { super(); this.x = x }
			get luaTypeName() { return "Point" }
			luaIndex(key) { return key === "x" ? this.x : super.luaIndex(key) }
			luaNewIndex(key, value) { this[key] = value }
			luaAdd(a, b) { return new Point(a.x + b.x) }
			luaMul(a, b) { return new Point((a.x ?? a) * (b.x ?? b)) }
			luaEq(a, b) { return a.x === b.x }
			luaToString() { return `<${this.x}>` }
			*luaIter() { yield ["x", this.x] }
		}
		let parked
		const vm = createVM({ globals: {
			point: hostFn("point", ([x]) => new Point(x)),
			two: hostFn("two", () => [1, 2]),
			none: hostFn("none", () => []),
			wait: hostFn("wait", (args, _vm, thread) => { parked = thread; return YIELD }),
			odd: hostFn("odd", () => { throw new TypeError("host bug") }),
		} })
		const run = (source, ...args) => vm.run(vm.compile(source, "t"), args)
		const ok = (source) => {
			const thread = run(source)
			if (thread.error) throw thread.error
			return thread.values
		}
		assert.deepEqual(ok("local a, b = two() return a, b, select('#', none())"), [1, 2, 0])
		assert.deepEqual(ok("local p = point(2) p.x = 5 return (p + point(1)).x, (2 * p).x, p == point(5), tostring(p), typeof(p), type(p)"), [6, 10, true, "<5>", "Point", "userdata"])
		assert.deepEqual(ok("for k, v in point(3) do return k, v end"), ["x", 3])
		const thread = run("local function helper() return wait(1) end\nlocal ok, v = pcall(helper) return ok, v")
		assert.equal(thread.status, "suspended")
		assert.deepEqual(vm.resume(parked, ["back"]), { status: "dead", values: [true, "back"], error: undefined })
		const failed = run("\nlocal x = point(1).nope")
		assert.equal(failed.error.value, "t:2: attempt to index Point with 'nope'")
		assert.match(run("\n\nodd()").error.value, /^t:3: \[host TypeError\] host bug/)
		assert.deepEqual(vm.call(vm.compile("local a = ... return a, script", "t2", { script: "S" }), [4]), [4, "S"])
		assert.throws(() => vm.call(vm.compile("error({ code = 1 })", "t")), (e) => e.value instanceof LuaTable && e.value.get("code") === 1)
	},
	"two machines do not share globals": () => {
		const a = createVM()
		const b = createVM()
		a.call(a.compile("_G.x = 1 shared.y = 2", "t"))
		assert.deepEqual(b.call(b.compile("return _G.x, shared.y", "t")), [undefined, undefined])
	},
}
