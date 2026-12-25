import { parse } from "./parser.mjs"
import { compileChunk } from "./compile.mjs"
import { installGlobals, isLibrary } from "./stdlib.mjs"
import { learnYield } from "./yields.mjs"
import * as rt from "./runtime.mjs"

const { LuaTable, LuaFunction, Userdata, Thread, state } = rt
rt.onYieldInSync(learnYield)

const compiled = new Map() // "chunkname\0source" -> factory, shared by every VM

export class VM {
	constructor({ globals = {}, clock, time, onHostError } = {}) {
		this.globals = new LuaTable()
		this.clock = clock // () => seconds, used by os.clock
		this.time = time // () => unix seconds, used by os.time and os.date
		this.onHostError = onHostError // (jsError, luaError) => void, for bugs in host code that Luau's pcall would hide
		installGlobals(this.globals)
		const entries = globals instanceof Map || globals instanceof LuaTable ? globals.entries() : Object.entries(globals)
		for (const [k, v] of entries) this.globals.setStr(k, v)
		this.main = new Thread(this, null)
		this.main.status = "running"
	}
	// `env` holds globals only this chunk sees, such as `script`.
	compile(source, chunkname = "chunk", env) {
		const id = `${chunkname}\0${source}`
		let factory = compiled.get(id)
		if (!factory) compiled.set(id, (factory = compileChunk(parse(source, chunkname), chunkname)))
		const G = this.globals
		let get = (name) => G.h[name]
		let set = (name, v) => G.setStr(name, v)
		if (env) {
			const own = env instanceof LuaTable ? env : LuaTable.from(env)
			get = (name) => own.h[name] ?? G.h[name]
			set = (name, v) => (own.h[name] !== undefined ? own.setStr(name, v) : G.setStr(name, v))
		}
		// Resolves Vector3.new or Enum.KeyCode.E once. Undefined means "look it up every time".
		const imp = (base, a, b) => {
			let v = get(base)
			if (!(v instanceof Userdata) && !isLibrary(v)) return undefined
			v = rt.index(v, a)
			if (b !== undefined) {
				if (!(v instanceof Userdata)) return undefined
				v = rt.index(v, b)
			}
			return v instanceof LuaFunction || v instanceof Userdata ? v : undefined
		}
		return factory(get, set, imp)
	}
	createThread(fn) {
		if (!(fn instanceof LuaFunction)) rt.throwError(`invalid argument #1 (function expected, got ${rt.typeOf(fn)})`)
		return new Thread(this, fn)
	}
	run(fn, args = []) {
		const thread = fn instanceof Thread ? fn : new Thread(this, fn)
		rt.resume(thread, args)
		return thread
	}
	resume(thread, args = []) {
		return rt.resume(thread, args)
	}
	close(thread) {
		return rt.closeThread(thread)
	}
	call(fn, args = []) {
		const outer = state.vm
		state.vm = this
		try {
			return rt.list(rt.callable(fn).s(...args)).slice()
		} catch (e) {
			throw rt.toLuaError(e)
		} finally {
			state.vm = outer
		}
	}
}

export const createVM = (options) => new VM(options)
export const currentThread = () => state.thread
