// node tools/test.mjs [filter]: runs tests/**/*.test.luau and tests/**/*.test.mjs. The filter matches "path > test name".
import { readFileSync, readdirSync, existsSync, statSync } from "node:fs"
import { join, relative, resolve, dirname } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import { createVM, nativeFn, throwError, LuaTable, LuaError, Userdata, tostring, typeOf, equals, EMPTY, index, toLuaError } from "./luau/index.mjs"
import { sub } from "./luau/runtime.mjs"

const root = resolve(dirname(fileURLToPath(import.meta.url)), "..")
const filter = process.argv.slice(2).join(" ").replaceAll("\\", "/")
const layerPath = join(root, "tools/roblox/index.mjs")
let createTestGlobals = null
if (existsSync(layerPath)) {
	try {
		;({ createTestGlobals } = await import(pathToFileURL(layerPath)))
	} catch (e) {
		console.log(`tools/roblox/index.mjs does not load yet, so only plain Luau tests can pass: ${e.message}`)
	}
}

const files = []
const collect = (dir) => {
	for (const entry of readdirSync(dir)) {
		if (entry.startsWith(".")) continue // scratch folders come and go while tests run
		const path = join(dir, entry)
		if (statSync(path).isDirectory()) collect(path)
		else if (/\.test\.(luau|mjs)$/.test(entry)) files.push(path)
	}
}
if (existsSync(join(root, "tests"))) collect(join(root, "tests"))

const describe = (v, depth = 0) => {
	if (typeof v === "string") return JSON.stringify(v)
	if (!(v instanceof LuaTable) || v.metatable?.get("__tostring") || depth > 2) return tostring(v)
	const parts = []
	for (const [k, e] of v.entries()) {
		if (parts.length >= 12) {
			parts.push("...")
			break
		}
		parts.push(typeof k === "number" && k === parts.length + 1 ? describe(e, depth + 1) : `${typeof k === "string" ? k : `[${describe(k, depth + 1)}]`} = ${describe(e, depth + 1)}`)
	}
	return `{ ${parts.join(", ")} }`
}
const same = (a, b) => {
	if (equals(a, b)) return true
	if (!(a instanceof LuaTable) || !(b instanceof LuaTable)) return false
	for (const [k, v] of a.entries()) if (!same(v, b.get(k))) return false
	for (const [k] of b.entries()) if (a.get(k) === undefined) return false
	return true
}
const suffix = (message) => (message === undefined ? "" : ` (${tostring(message)})`)
const distance = (a, b) => {
	if (typeof a === "number" && typeof b === "number") return a === b ? 0 : Math.abs(a - b)
	if (a instanceof Userdata && b instanceof Userdata) return index(sub(a, b), "Magnitude")
	return NaN
}

const assertions = {
	expect: nativeFn("expect", (value, message) => {
		if (value === undefined || value === false) throwError(message === undefined ? "expectation failed" : tostring(message))
		return EMPTY
	}),
	// Compares tables by content.
	expectEq: nativeFn("expectEq", (a, b, message) => {
		if (!same(a, b)) throwError(`expected ${describe(b)}, got ${describe(a)}${suffix(message)}`)
		return EMPTY
	}),
	expectNear: nativeFn("expectNear", (a, b, epsilon, message) => {
		const d = distance(a, b)
		if (!(d <= (epsilon ?? 1e-6))) throwError(`expected ${describe(b)} within ${epsilon ?? 1e-6}, got ${describe(a)}${typeOf(a) === typeOf(b) ? ` (off by ${tostring(d)})` : ""}${suffix(message)}`)
		return EMPTY
	}),
	expectError: nativeFn("expectError", (fn, text) => {
		let caught
		try {
			fn.s()
		} catch (e) {
			caught = toLuaError(e)
		}
		if (!caught) throwError("expected an error, but nothing was raised")
		if (text !== undefined && !tostring(caught.value).includes(text)) throwError(`expected an error containing ${describe(text)}, got ${describe(caught.value)}`)
		return caught.value
	}),
}

function plainRequire(vm) {
	const cache = new Map()
	return nativeFn("require", (path) => {
		const file = join(root, `${path}.luau`)
		if (!cache.has(file)) {
			if (typeof path !== "string" || !existsSync(file)) throwError(`cannot find module ${tostring(path)}`)
			cache.set(file, vm.call(vm.compile(readFileSync(file, "utf8"), `${path}.luau`))[0])
		}
		return cache.get(file)
	})
}

let passed = 0
const failures = []
const report = (file, name, error, ms) => {
	if (!error) {
		passed++
		console.log(`  ok    ${name}${ms > 500 ? ` (${Math.round(ms)} ms)` : ""}`)
		return
	}
	console.log(`  FAIL  ${name}`)
	let text
	if (error instanceof LuaError) {
		text = tostring(error.value)
		if (error.traceback) text += "\n" + error.traceback
		if (error.cause) text += "\n" + error.cause.stack
	} else text = error?.stack ?? String(error)
	failures.push({ file, name, text })
}

async function luauFile(path, name) {
	const vm = createVM()
	const layer = createTestGlobals ? await createTestGlobals(vm) : null
	const globals = layer ? layer.globals ?? layer : {}
	for (const [k, v] of globals instanceof Map || globals instanceof LuaTable ? globals.entries() : Object.entries(globals)) vm.globals.set(k, v)
	if (!vm.globals.get("require")) vm.globals.set("require", plainRequire(vm))
	for (const [k, v] of Object.entries(assertions)) vm.globals.set(k, v)
	// The layer may drive virtual time until the thread ends; without one a test has to finish on its own.
	const run = async (fn) => {
		const values = layer?.run ? await layer.run(fn, []) : null
		if (values) return values
		if (layer?.run) return EMPTY
		const thread = vm.run(fn)
		if (thread.error) throw thread.error
		if (thread.status !== "dead") throw new Error("the test yielded and nothing resumed it")
		return thread.values
	}
	const tests = (await run(vm.compile(readFileSync(path, "utf8"), name)))[0]
	if (!(tests instanceof LuaTable)) throw new Error("the file must return a table of functions")
	for (const [title, fn] of [...tests.entries()].sort((a, b) => (fn_line(a[1]) - fn_line(b[1])))) {
		if (filter && !`${name} > ${title}`.includes(filter)) continue
		const start = performance.now()
		try {
			await run(fn)
			const stray = layer?.failures?.() ?? []
			if (stray.length) throw new Error("errors in spawned threads:\n" + stray.join("\n"))
			report(name, title, null, performance.now() - start)
		} catch (e) {
			layer?.failures?.()
			report(name, title, e)
		}
	}
	await layer?.dispose?.()
}
const fn_line = (fn) => fn?.p?.line ?? 0

async function hostFile(path, name) {
	const tests = (await import(pathToFileURL(path))).default
	for (const [title, fn] of Object.entries(tests ?? {})) {
		if (filter && !`${name} > ${title}`.includes(filter)) continue
		const start = performance.now()
		try {
			await fn()
			report(name, title, null, performance.now() - start)
		} catch (e) {
			report(name, title, e)
		}
	}
}

for (const path of files.sort()) {
	const name = relative(root, path).replaceAll("\\", "/")
	// "tests/map" selects files; anything else may name a single test, so every file has to be opened.
	if (filter.startsWith("tests/") && !name.includes(filter.split(" > ")[0])) continue
	console.log(name)
	try {
		await (path.endsWith(".mjs") ? hostFile(path, name) : luauFile(path, name))
	} catch (e) {
		report(name, "(loading the file)", e)
	}
}
for (const f of failures) console.log(`\n${f.file} > ${f.name}\n    ${f.text.split("\n").join("\n    ")}`)
console.log(`\n${passed} passed, ${failures.length} failed`)
process.exitCode = failures.length ? 1 : 0
