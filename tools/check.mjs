// node tools/check.mjs [paths]: syntax, lint, Roblox API and cross-module checks. Prints "file:line:col severity rule message".
import { readFileSync, readdirSync, statSync, existsSync } from "node:fs"
import { resolve, join, relative, dirname } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import { parse, LuauSyntaxError, analyze, lint, LUAU_GLOBALS, TEST_GLOBALS, Project } from "./luau/index.mjs"

const root = resolve(dirname(fileURLToPath(import.meta.url)), "..")
const quiet = process.argv.includes("--errors")
const args = process.argv.slice(2).filter((a) => !a.startsWith("--"))
const collect = (path, into) => {
	if (statSync(path).isDirectory()) {
		for (const entry of readdirSync(path)) if (!entry.startsWith(".")) collect(join(path, entry), into)
	} else if (path.endsWith(".luau")) into.add(path)
	return into
}
const nameOf = (path) => {
	const name = relative(root, path).replaceAll("\\", "/")
	return name.startsWith("..") || /^[A-Za-z]:/.test(name) ? path.replaceAll("\\", "/") : name
}

const wanted = new Set()
for (const p of args.length ? args : [join(root, "src"), join(root, "tests")]) {
	const path = existsSync(resolve(p)) ? resolve(p) : join(root, p)
	if (existsSync(path)) collect(path, wanted)
	else {
		console.error(`no such path: ${p}`)
		process.exitCode = 1
	}
}
// Every source file is loaded, so calls into other modules can be checked even when one file is asked for.
const all = new Set(wanted)
if (existsSync(join(root, "src"))) collect(join(root, "src"), all)

const diagnostics = []
const asts = new Map()
const sources = new Map()
for (const path of all) {
	const name = nameOf(path)
	try {
		const source = readFileSync(path, "utf8")
		sources.set(name, source)
		const ast = parse(source, name)
		analyze(ast)
		asts.set(name, ast)
	} catch (e) {
		if (e.code === "ENOENT") continue // deleted by someone else while we were listing
		if (!(e instanceof LuauSyntaxError)) throw e
		if (wanted.has(path)) diagnostics.push({ filename: name, line: e.line, column: e.column, severity: "error", rule: "syntax", message: e.reason })
		asts.set(name, null)
	}
}
const parsed = new Map([...asts].filter(([, ast]) => ast))
const broken = new Set([...asts].filter(([, ast]) => !ast).map(([name]) => name))

let checkAst = null
const api = join(root, "tools/roblox/api.mjs")
if (existsSync(api)) {
	try {
		;({ checkAst } = await import(pathToFileURL(api)))
	} catch (e) {
		console.error(`tools/roblox/api.mjs does not load, so Roblox API checks are skipped: ${e.message}`)
	}
}
const project = new Project(root, parsed)
for (const path of wanted) {
	const name = nameOf(path)
	const ast = parsed.get(name)
	if (!ast) continue
	const globals = name.startsWith("tests/") || name.endsWith(".test.luau") ? new Set([...LUAU_GLOBALS, ...TEST_GLOBALS]) : LUAU_GLOBALS
	diagnostics.push(...lint(ast, { filename: name, globals }))
	diagnostics.push(...project.check(name).filter((d) => !(d.rule === "unknown-module" && [...broken].some((b) => d.message.includes(b)))))
	// A fresh tree: that checker walks every property, and ours has links back to scopes by now.
	if (checkAst) diagnostics.push(...(checkAst(parse(sources.get(name), name), name) ?? []).map((d) => ({ filename: name, ...d })))
}

diagnostics.sort((a, b) => (a.filename < b.filename ? -1 : a.filename > b.filename ? 1 : a.line - b.line || a.column - b.column))
let errors = 0
let warnings = 0
for (const d of diagnostics) {
	if (d.severity === "error") errors++
	else {
		warnings++
		if (quiet) continue
	}
	console.log(`${d.filename}:${d.line}:${d.column} ${d.severity} ${d.rule} ${d.message}`)
}
console.log(`${wanted.size} files, ${errors} errors, ${warnings} warnings`)
if (errors) process.exitCode = 1
