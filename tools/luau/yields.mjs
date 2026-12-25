// Works out which functions can never yield, so compiled code may call their plain JS form instead of a generator.
// The analysis is by name over everything compiled so far: `x:Foo()` may reach any function ever stored under "Foo".
// It only ever errs towards "may yield". New code can flip a function from fast to slow, never back.
const YIELDING = /^(Wait|wait|yield|require|Invoke\w*|WaitForChild|\w+Async|PromptInput)$/
const learned = new Set()
const UNKNOWN = { unknown: true }

const names = new Map() // field name -> { slow, targets: [item] }
const protos = []

export const LIBRARIES = new Set(["math", "string", "table", "coroutine", "bit32", "utf8", "os", "debug", "buffer", "task"])

function record(name) {
	let r = names.get(name)
	if (!r) names.set(name, (r = { slow: YIELDING.test(name.replace("global ", "")) || learned.has(name), targets: [] }))
	return r
}

// What a callee expression may refer to: a list of protos, name records or UNKNOWN.
function describe(e, seen = new Set()) {
	if (!e) return [UNKNOWN]
	switch (e.type) {
		case "Function": return e.proto ? [e.proto] : [UNKNOWN]
		case "Paren": case "Cast": return describe(e.expr, seen)
		case "Name": {
			if (!e.ref) return [record("global " + e.name)]
			if (seen.has(e.ref)) return []
			seen.add(e.ref)
			return e.ref.values.flatMap((v) => describe(v, seen))
		}
		case "Index":
			if (e.key.type !== "String") return [UNKNOWN]
			if (e.object.type === "Name" && !e.object.ref && LIBRARIES.has(e.object.name)) {
				const slow = (e.object.name === "coroutine" && e.key.value === "yield") || (e.object.name === "task" && e.key.value === "wait")
				return slow ? [UNKNOWN] : []
			}
			return [record(e.key.value)]
		case "And": case "Or": return [...describe(e.left, seen), ...describe(e.right, seen)]
		case "IfExpr": return [...describe(e.yes, seen), ...describe(e.no, seen)]
		case "Call": case "MethodCall": case "Vararg": return [UNKNOWN]
	}
	return []
}

export function register(analysis) {
	for (const info of analysis.functions) protos.push(info.node.proto)
	const store = (name, value) => {
		const r = record(name)
		for (const item of describe(value)) r.targets.push(item)
	}
	for (const info of analysis.functions) {
		const proto = info.node.proto
		// Iterators are assumed not to yield unless the function is in plain sight; anything else would slow every loop down.
		for (const e of info.iterates) proto.edges.push(...describe(e).filter((item) => item.edges))
		for (const call of info.calls) {
			if (call.type === "MethodCall") {
				proto.edges.push(record(call.name))
				continue
			}
			proto.edges.push(...describe(call.func))
			// pcall runs its argument in the same thread.
			if (call.func.type === "Name" && !call.func.ref && (call.func.name === "pcall" || call.func.name === "xpcall")) proto.edges.push(...describe(call.args[0]))
		}
	}
	for (const s of analysis.stores) store(s.name, s.value)
	solve()
}

const isSlow = (item) => (item.unknown ? true : item.edges ? !item.fast : item.slow)

function solve() {
	let changed = true
	while (changed) {
		changed = false
		for (const r of names.values()) {
			if (!r.slow && r.targets.some(isSlow)) r.slow = changed = true
		}
		for (const p of protos) {
			if (p.fast && p.edges.some(isSlow)) {
				p.fast = false
				changed = true
			}
		}
	}
}

export function learnYield(hostName) {
	const name = /\w+$/.exec(hostName)?.[0]
	if (!name || learned.has(name)) return
	learned.add(name)
	record(name).slow = true
	solve()
}

export const statistics = () => ({ functions: protos.length, fast: protos.filter((p) => p.fast).length })
