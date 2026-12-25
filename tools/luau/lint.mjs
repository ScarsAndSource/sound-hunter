// Single-file checks. Cross-module checks are in modules.mjs.
import { analyze, walk } from "./scope.mjs"

export const LUAU_GLOBALS = new Set((
	"_G _VERSION assert error gcinfo getfenv getmetatable ipairs loadstring newproxy next pairs pcall print rawequal rawget rawlen rawset require select " +
	"setfenv setmetatable tonumber tostring type typeof unpack xpcall bit32 buffer coroutine debug math os string table utf8 vector " +
	"task game workspace script shared plugin warn time tick elapsedTime settings UserSettings version stats " +
	"Axes BrickColor CatalogSearchParams CFrame Color3 ColorSequence ColorSequenceKeypoint Content DateTime DockWidgetPluginGuiInfo Enum Faces FloatCurveKey Font " +
	"Instance NumberRange NumberSequence NumberSequenceKeypoint OverlapParams Path2DControlPoint PathWaypoint PhysicalProperties Random Ray RaycastParams Rect " +
	"Region3 Region3int16 RotationCurveKey Secret SharedTable TweenInfo UDim UDim2 Vector2 Vector2int16 Vector3 Vector3int16"
).split(" "))
const DEPRECATED = { wait: "task.wait", spawn: "task.spawn", delay: "task.delay", Delay: "task.delay", Spawn: "task.spawn", Wait: "task.wait", Game: "game", Workspace: "workspace", ypcall: "pcall" }
export const TEST_GLOBALS = ["expect", "expectEq", "expectNear", "expectError"]

export function lint(ast, { filename = ast.filename, globals = LUAU_GLOBALS } = {}) {
	const analysis = ast.analysis ?? analyze(ast)
	const found = []
	const report = (node, severity, rule, message) => found.push({ filename, line: node.line, column: node.col ?? 1, severity, rule, message })
	const known = globals instanceof Set ? globals : new Set(globals)

	const declaredLater = (g) => {
		for (let s = g.scope; s; s = s.parent) {
			const local = s.all.find((l) => l.name === g.node.name)
			if (local) return local
		}
		return null
	}
	const seen = new Set()
	for (const g of analysis.globals) {
		const { name } = g.node
		const later = declaredLater(g)
		if (later && !known.has(name)) report(g.node, "error", "use-before-local", `'${name}' is used here as a global, but the local with that name is only declared on line ${later.line}`)
		else if (name in DEPRECATED) report(g.node, "error", "deprecated-global", `'${name}' is deprecated, use '${DEPRECATED[name]}'`)
		else if (g.write) report(g.node, "error", "global-write", `assignment to undeclared variable '${name}' creates a global; did you forget 'local'?`)
		else if (!known.has(name) && !seen.has(name)) {
			seen.add(name) // the first use is enough
			report(g.node, "error", "unknown-global", `unknown global '${name}'`)
		}
	}
	for (const { local, before } of analysis.duplicates) report(local, "warning", "shadowed-local", `'${local.name}' is already declared in this scope on line ${before.line}`)
	for (const decl of analysis.maxLocals) report(decl, "error", "too-many-locals", "more than 200 local variables are active in this function; the engine refuses to compile it")
	for (const f of analysis.functions) if (f.upvalues.size > 200) report(f.node, "error", "too-many-upvalues", "this function captures more than 200 outer locals; the engine refuses to compile it")
	for (const l of analysis.locals) {
		if (l.reads > 0 || l.name.startsWith("_") || (l.kind !== "local" && l.kind !== "function")) continue
		report(l, "warning", l.kind === "function" ? "unused-function" : "unused-local", l.writes ? `'${l.name}' is assigned but never read` : `'${l.name}' is never used`)
	}

	const block = (body) => {
		let ended = false
		for (const s of body) {
			if (s.type === "TypeAlias" || s.type === "TypeFunction") continue
			if (ended) {
				report(s, "warning", "unreachable-code", "this code can never run")
				break
			}
			ended = ends(s)
		}
	}
	const repeat = (n) => {
		const jump = firstContinue(n.body)
		if (!jump) return
		walk(n.cond, (c) => {
			const l = c.type === "Name" ? c.ref : null
			if (l && l.scope === n.bodyScope && (l.line > jump.line || (l.line === jump.line && l.col > jump.col))) {
				report(c, "error", "continue-skips-local", `'${c.name}' is declared after the 'continue' on line ${jump.line}, so the engine refuses to compile this condition`)
			}
		})
	}
	walk(ast, (n) => {
		if (n.type === "Repeat") repeat(n)
		switch (n.type) {
			case "Chunk": case "Function": case "Do": case "While": case "Repeat": case "NumericFor": case "GenericFor": block(n.body); break
			case "If":
				for (const c of n.clauses) block(c.body)
				if (n.orelse) block(n.orelse)
				break
			case "Table": {
				const keys = new Map()
				let position = 0
				for (const item of n.items) {
					const key = item.kind === "list" ? ++position : item.key.type === "String" || item.key.type === "Number" ? item.key.value : undefined
					if (key === undefined) continue
					if (keys.has(key)) report(item, "error", "duplicate-key", `key ${JSON.stringify(key)} is already set on line ${keys.get(key)}`)
					else keys.set(key, item.line)
				}
				break
			}
			case "Binary":
				if (/^([<>]=?|[=~]=)$/.test(n.op) && n.left.type === "Unary" && n.left.op === "not" && n.right.type !== "True" && n.right.type !== "False" && !(n.right.type === "Unary" && n.right.op === "not")) {
					report(n, "error", "misplaced-not", `'not a ${n.op} b' means '(not a) ${n.op} b'; write 'not (a ${n.op} b)'`)
				}
				if (/^[=~]=$/.test(n.op) && (n.right.type === "Table" || n.left.type === "Table")) report(n, "error", "table-comparison", "a new table is never equal to anything")
				break
			case "FunctionStat": n.func.selfOf = n.target.type === "Index" ? n.target.object : null
		}
	})
	return found.sort((a, b) => a.line - b.line || a.column - b.column)
}

// Whether control can never continue past this statement.
function ends(s) {
	switch (s.type) {
		case "Return": case "Break": case "Continue": return true
		case "Do": return s.body.some(ends)
		case "If": return !!s.orelse && s.orelse.some(ends) && s.clauses.every((c) => c.body.some(ends))
		case "While": return s.cond.type === "True" && !breaks(s.body)
		case "CallStat": return s.call.type === "Call" && s.call.func.type === "Name" && !s.call.func.ref && s.call.func.name === "error"
	}
	return false
}
function firstContinue(body) {
	let found = null
	for (const s of body) {
		walk(s, (n) => {
			if (n.type === "Continue") found ??= n
			return !["While", "Repeat", "NumericFor", "GenericFor", "Function"].includes(n.type)
		})
	}
	return found
}
function breaks(body) {
	let found = false
	for (const s of body) {
		walk(s, (n) => {
			if (n.type === "Break") found = true
			return !["While", "Repeat", "NumericFor", "GenericFor", "Function"].includes(n.type)
		})
	}
	return found
}
