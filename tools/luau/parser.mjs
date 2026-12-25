// Recursive descent parser for Luau. Nodes carry `line`/`col` (where they start); index and call nodes also carry
// `opLine`/`opCol`, the line Luau reports when the operation itself fails.
import { tokenize, LuauSyntaxError } from "./lexer.mjs"

const BINARY = {
	or: [1, 1], and: [2, 2],
	"<": [3, 3], ">": [3, 3], "<=": [3, 3], ">=": [3, 3], "~=": [3, 3], "==": [3, 3],
	"..": [5, 4], "+": [6, 6], "-": [6, 6], "*": [7, 7], "/": [7, 7], "//": [7, 7], "%": [7, 7], "^": [10, 9],
}
const UNARY_PRIORITY = 8
const COMPOUND = new Set(["+=", "-=", "*=", "/=", "//=", "%=", "^=", "..="])

export function parse(source, filename = "=stdin") {
	return new Parser(source, filename).chunk()
}

class Parser {
	constructor(source, filename) {
		this.filename = filename
		this.tokens = tokenize(source, filename)
		this.at = 0
		this.tok = this.tokens[0]
		this.prev = this.tok
		this.fn = null // { vararg, loop }
		this.depth = 0
	}

	// token helpers
	next() {
		this.prev = this.tok
		if (this.at < this.tokens.length - 1) this.at++
		this.tok = this.tokens[this.at]
		return this.prev
	}
	peek(n = 1) {
		return this.tokens[Math.min(this.at + n, this.tokens.length - 1)]
	}
	fail(message, token = this.tok) {
		throw new LuauSyntaxError(message, token.line, token.col, this.filename)
	}
	describe(token = this.tok) {
		if (token.type === "eof") return "<eof>"
		if (token.type === "string") return "string"
		if (token.type === "number") return `number '${token.value}'`
		if (token.type.startsWith("interp")) return "interpolated string"
		return `'${token.value}'`
	}
	is(value) {
		const t = this.tok
		return (t.type === "op" || t.type === "keyword") && t.value === value
	}
	accept(value) {
		if (this.is(value)) return this.next()
		return null
	}
	expect(value, context) {
		if (this.is(value)) return this.next()
		if (value === "then" && this.is("=")) this.fail("Expected 'then', got '='; did you mean '==' to compare?")
		return this.fail(`Expected '${value}'${context ? " " + context : ""}, got ${this.describe()}`)
	}
	expectClose(value, open, name) {
		if (this.is(value)) return this.next()
		const where = open.line === this.tok.line ? `at column ${open.col}` : `at line ${open.line}`
		return this.fail(`Expected '${value}' (to close '${name}' ${where}), got ${this.describe()}`)
	}
	name(context) {
		if (this.tok.type === "name") return this.next()
		return this.fail(`Expected identifier${context ? " when parsing " + context : ""}, got ${this.describe()}`)
	}
	node(type, token, fields) {
		return { type, line: token.line, col: token.col, ...fields }
	}
	enter() {
		if (++this.depth > 400) this.fail("Exceeded allowed recursion depth; simplify your expression to make the code compile")
	}

	chunk() {
		const start = this.tok
		this.fn = { vararg: true, loop: 0 }
		const body = this.block()
		if (this.tok.type !== "eof") this.fail(`Expected <eof>, got ${this.describe()}`)
		return { type: "Chunk", filename: this.filename, line: start.line, col: start.col, body, endLine: this.tok.line, vararg: true, params: [] }
	}

	blockEnd() {
		const t = this.tok
		return t.type === "eof" || (t.type === "keyword" && (t.value === "end" || t.value === "else" || t.value === "elseif" || t.value === "until"))
	}

	block() {
		this.enter()
		const body = []
		while (!this.blockEnd()) {
			const statement = this.statement()
			if (statement) body.push(statement)
			while (this.accept(";"));
			if (statement && (statement.type === "Return" || statement.type === "Break" || statement.type === "Continue")) break
		}
		this.depth--
		return body
	}

	statement() {
		const t = this.tok
		if (t.type === "keyword") {
			switch (t.value) {
				case "if": return this.ifStatement()
				case "while": {
					this.next()
					const cond = this.expression()
					const open = this.expect("do", "when parsing while loop")
					const body = this.loopBody()
					this.expectClose("end", open, "do")
					return this.node("While", t, { cond, body })
				}
				case "do": {
					this.next()
					const body = this.block()
					this.expectClose("end", t, "do")
					return this.node("Do", t, { body })
				}
				case "for": return this.forStatement()
				case "repeat": {
					this.next()
					const body = this.loopBody()
					this.expectClose("until", t, "repeat")
					const cond = this.expression()
					return this.node("Repeat", t, { body, cond })
				}
				case "function": return this.functionStatement([])
				case "local": return this.localStatement([])
				case "return": {
					this.next()
					const exprs = this.blockEnd() || this.is(";") ? [] : this.expressionList()
					return this.node("Return", t, { exprs })
				}
				case "break":
					this.next()
					if (!this.fn.loop) this.fail("break statement must be inside a loop", t)
					return this.node("Break", t, {})
			}
		}
		if (t.type === "attribute") {
			const attributes = this.attributes()
			if (this.is("local")) return this.localStatement(attributes)
			if (this.is("function")) return this.functionStatement(attributes)
			this.fail(`Expected 'function', 'local function' or a function expression after attribute, got ${this.describe()}`)
		}
		if (t.type === "name") {
			const after = this.peek()
			if (t.value === "type" && (after.type === "name" || (after.type === "keyword" && after.value === "function"))) return this.typeAlias(t, false)
			if (t.value === "export" && after.type === "name" && after.value === "type") {
				this.next()
				return this.typeAlias(t, true)
			}
			if (t.value === "continue" && !this.continuesExpression(after)) {
				this.next()
				if (!this.fn.loop) this.fail("continue statement must be inside a loop", t)
				return this.node("Continue", t, {})
			}
		}
		return this.expressionStatement()
	}

	continuesExpression(after) {
		if (after.type === "string" || after.type.startsWith("interp")) return true
		if (after.type !== "op") return false
		return after.value !== ";" && after.value !== "}" && after.value !== ")" && after.value !== "]"
	}

	attributes() {
		const list = []
		while (this.tok.type === "attribute") list.push(this.next().value)
		return list
	}

	loopBody() {
		this.fn.loop++
		const body = this.block()
		this.fn.loop--
		return body
	}

	ifStatement() {
		const start = this.tok
		const clauses = []
		let orelse = null
		let open = this.next()
		let cond = this.expression()
		let then = this.expect("then", "when parsing if statement")
		clauses.push({ cond, body: this.block(), line: open.line, col: open.col })
		for (;;) {
			if (this.is("elseif")) {
				open = this.next()
				cond = this.expression()
				then = this.expect("then", "when parsing elseif")
				clauses.push({ cond, body: this.block(), line: open.line, col: open.col })
			} else if (this.is("else")) {
				const token = this.next()
				orelse = this.block()
				this.expectClose("end", token, "else")
				break
			} else {
				this.expectClose("end", then, "then")
				break
			}
		}
		return this.node("If", start, { clauses, orelse })
	}

	binding(context) {
		const token = this.name(context)
		let annotation = null
		if (this.accept(":")) annotation = this.type()
		return { name: token.value, line: token.line, col: token.col, annotation }
	}

	forStatement() {
		const start = this.next()
		const vars = [this.binding("for loop")]
		if (this.accept("=")) {
			const from = this.expression()
			this.expect(",", "when parsing index range")
			const to = this.expression()
			const step = this.accept(",") ? this.expression() : null
			const open = this.expect("do", "when parsing for loop")
			const body = this.loopBody()
			this.expectClose("end", open, "do")
			return this.node("NumericFor", start, { variable: vars[0], from, to, step, body })
		}
		while (this.accept(",")) vars.push(this.binding("for loop"))
		this.expect("in", "when parsing for loop")
		const exprs = this.expressionList()
		const open = this.expect("do", "when parsing for loop")
		const body = this.loopBody()
		this.expectClose("end", open, "do")
		return this.node("GenericFor", start, { vars, exprs, body })
	}

	functionStatement(attributes) {
		const start = this.next()
		const first = this.name("function name")
		let target = this.node("Name", first, { name: first.value })
		let fullName = first.value
		let method = false
		while (this.is(".") || this.is(":")) {
			const colon = this.next().value === ":"
			const key = this.name("field name")
			target = this.index(target, key)
			fullName += (colon ? ":" : ".") + key.value
			if (colon) {
				method = true
				break
			}
		}
		const func = this.functionBody(start, fullName, method, attributes)
		return this.node("FunctionStat", start, { target, method, func })
	}

	index(object, key) {
		return {
			type: "Index", line: object.line, col: object.col, opLine: key.line, opCol: key.col, dotted: true, object,
			key: { type: "String", line: key.line, col: key.col, value: key.value },
		}
	}

	localStatement(attributes) {
		const start = this.next()
		if (this.is("function")) {
			const token = this.next()
			const name = this.name("function name")
			const func = this.functionBody(token, name.value, false, attributes)
			return this.node("LocalFunction", start, { variable: { name: name.value, line: name.line, col: name.col }, func })
		}
		if (attributes.length) this.fail("Expected 'function' after local declaration with attribute")
		const vars = [this.binding("variable name")]
		while (this.accept(",")) vars.push(this.binding("variable name"))
		const exprs = this.accept("=") ? this.expressionList() : []
		if (exprs.length === 1 && exprs[0].type === "Function" && vars.length === 1) exprs[0].name ??= vars[0].name
		return this.node("Local", start, { vars, exprs })
	}

	expressionStatement() {
		const start = this.tok
		const expr = this.primary(true)
		if (expr.type === "Call" || expr.type === "MethodCall") {
			if (!this.is("=") && !this.is(",")) return this.node("CallStat", start, { call: expr })
		}
		const check = (e, token) => {
			if (e.type !== "Name" && e.type !== "Index") this.fail("Assigned expression must be a variable or a field", token)
			return e
		}
		if (this.tok.type === "op" && COMPOUND.has(this.tok.value)) {
			check(expr, start)
			const op = this.next()
			const value = this.expression()
			return this.node("CompoundAssign", start, { op: op.value.slice(0, -1), target: expr, value, opLine: op.line })
		}
		if (this.is("=") || this.is(",")) {
			const targets = [check(expr, start)]
			while (this.accept(",")) {
				const token = this.tok
				targets.push(check(this.primary(true), token))
			}
			this.expect("=", "when parsing assignment")
			const exprs = this.expressionList()
			if (exprs.length === 1 && exprs[0].type === "Function" && targets.length === 1) exprs[0].name ??= pathName(targets[0])
			return this.node("Assign", start, { targets, exprs })
		}
		return this.fail("Incomplete statement: expected assignment or a function call", start)
	}

	functionBody(start, name, method, attributes = []) {
		const generics = this.is("<") ? this.genericList(false) : null
		const open = this.expect("(", "when parsing function")
		const params = []
		if (method) params.push({ name: "self", line: start.line, col: start.col, implicit: true })
		let vararg = false
		if (!this.is(")")) {
			do {
				if (this.is("...")) {
					this.next()
					vararg = true
					if (this.accept(":")) this.typePackTail()
					break
				}
				params.push(this.binding("function parameters"))
			} while (this.accept(","))
		}
		this.expectClose(")", open, "(")
		let returns = null
		if (this.is(":")) {
			this.next()
			returns = this.returnType()
		} else if (this.is("->")) this.fail("Function return type annotations are written after ':' instead of '->'")
		const outer = this.fn
		this.fn = { vararg, loop: 0 }
		const body = this.block()
		this.fn = outer
		const end = this.expectClose("end", start, "function")
		return this.node("Function", start, { name, method, params, vararg, generics, returns, body, attributes, endLine: end.line })
	}

	// expressions
	expressionList() {
		const list = [this.expression()]
		while (this.accept(",")) {
			if (this.is(")")) this.fail("Expected expression after ',' but got ')' instead")
			list.push(this.expression())
		}
		return list
	}

	expression(limit = 0) {
		this.enter()
		const start = this.tok
		let left
		if (this.is("not") || this.is("-") || this.is("#")) {
			const op = this.next()
			const operand = this.expression(UNARY_PRIORITY)
			left = this.node("Unary", start, { op: op.value, operand })
		} else {
			left = this.assertion()
		}
		for (;;) {
			const t = this.tok
			const priority = t.type === "op" || t.type === "keyword" ? BINARY[t.value] : undefined
			if (!priority || priority[0] <= limit) break
			this.next()
			const right = this.expression(priority[1])
			const type = t.value === "and" ? "And" : t.value === "or" ? "Or" : "Binary"
			left = { type, line: left.line, col: left.col, opLine: t.line, opCol: t.col, op: t.value, left, right }
		}
		this.depth--
		return left
	}

	assertion() {
		const start = this.tok
		let expr = this.simple()
		while (this.is("::")) {
			this.next()
			const annotation = this.type()
			expr = this.node("Cast", start, { expr, annotation })
		}
		return expr
	}

	simple() {
		const t = this.tok
		switch (t.type) {
			case "number":
				this.next()
				return this.node("Number", t, { value: t.value })
			case "string":
			case "interpWhole":
				this.next()
				return this.node("String", t, { value: t.value })
			case "interpBegin": return this.interpolated()
			case "attribute": {
				const attributes = this.attributes()
				const start = this.expect("function", "after attribute")
				return this.functionBody(start, undefined, false, attributes)
			}
			case "keyword":
				switch (t.value) {
					case "nil":
						this.next()
						return this.node("Nil", t, {})
					case "true":
						this.next()
						return this.node("True", t, {})
					case "false":
						this.next()
						return this.node("False", t, {})
					case "function":
						this.next()
						return this.functionBody(t, undefined, false)
					case "if": return this.ifExpression()
				}
				break
			case "op":
				if (t.value === "...") {
					this.next()
					if (!this.fn.vararg) this.fail("Cannot use '...' outside of a vararg function", t)
					return this.node("Vararg", t, {})
				}
				if (t.value === "{") return this.table()
		}
		return this.primary(false)
	}

	interpolated() {
		const start = this.next()
		const parts = [start.value]
		for (;;) {
			if (this.tok.type === "interpMid" || this.tok.type === "interpEnd") this.fail("Malformed interpolated string, expected expression inside '{}'")
			parts.push(this.expression())
			const t = this.tok
			if (t.type === "interpMid") {
				this.next()
				parts.push(t.value)
			} else if (t.type === "interpEnd") {
				this.next()
				parts.push(t.value)
				break
			} else this.fail(`Malformed interpolated string, expected '}', got ${this.describe()}`)
		}
		return this.node("Interpolated", start, { parts })
	}

	ifExpression() {
		const start = this.next()
		const cond = this.expression()
		this.expect("then", "when parsing if then else expression")
		const yes = this.expression()
		let no
		if (this.is("elseif")) no = this.ifExpression()
		else {
			this.expect("else", "when parsing if then else expression")
			no = this.expression()
		}
		return this.node("IfExpr", start, { cond, yes, no })
	}

	table() {
		const start = this.next()
		const items = []
		while (!this.is("}")) {
			const t = this.tok
			if (this.is("[")) {
				this.next()
				const key = this.expression()
				this.expectClose("]", t, "[")
				this.expect("=", "when parsing table field")
				items.push({ kind: "keyed", key, value: this.expression(), line: t.line, col: t.col })
			} else if (t.type === "name" && this.peek().type === "op" && this.peek().value === "=") {
				this.next()
				this.next()
				const value = this.expression()
				if (value.type === "Function") value.name ??= t.value
				items.push({ kind: "named", key: this.node("String", t, { value: t.value }), value, line: t.line, col: t.col })
			} else {
				items.push({ kind: "list", value: this.expression(), line: t.line, col: t.col })
			}
			if (!this.accept(",") && !this.accept(";")) {
				if (!this.is("}")) {
					const where = start.line === this.tok.line ? `at column ${start.col}` : `at line ${start.line}`
					this.fail(`Expected '}' (to close '{' ${where}), got ${this.describe()}; did you forget a comma?`)
				}
			}
		}
		const end = this.next()
		return this.node("Table", start, { items, endLine: end.line })
	}

	primary(asStatement) {
		const start = this.tok
		let expr
		if (start.type === "name") {
			this.next()
			expr = this.node("Name", start, { name: start.value })
		} else if (this.is("(")) {
			this.next()
			const inner = this.expression()
			this.expectClose(")", start, "(")
			expr = this.node("Paren", start, { expr: inner })
		} else {
			this.fail(`Expected ${asStatement ? "statement" : "identifier when parsing expression"}, got ${this.describe()}`)
		}
		for (;;) {
			const t = this.tok
			if (t.type === "string" || t.type === "interpWhole" || t.type === "interpBegin") {
				const position = this.prev
				const arg = t.type === "interpBegin" ? this.interpolated() : (this.next(), this.node("String", t, { value: t.value }))
				expr = this.call(expr, [arg], position)
				continue
			}
			if (t.type !== "op") break
			if (t.value === ".") {
				this.next()
				const key = this.name("field access")
				expr = this.index(expr, key)
				expr.endLine = key.line
			} else if (t.value === "[") {
				this.next()
				const key = this.expression()
				const close = this.expectClose("]", t, "[")
				expr = { type: "Index", line: expr.line, col: expr.col, opLine: t.line, opCol: t.col, dotted: false, object: expr, key, endLine: close.line }
			} else if (t.value === ":") {
				this.next()
				const name = this.name("method name")
				const func = expr
				const args = this.callArguments(name.line, true)
				if (!args) this.fail(`Expected '(', '{' or <string> when parsing function call, got ${this.describe()}`)
				expr = { type: "MethodCall", line: func.line, col: func.col, opLine: name.line, opCol: name.col, object: func, name: name.value, args, endLine: this.prev.endLine }
			} else if (t.value === "(") {
				const endLine = this.prev.endLine
				if (t.line !== endLine) {
					if (!asStatement) break
					this.fail("Ambiguous syntax: this looks like an argument list for a function call, but could also be a start of new statement; use ';' to separate statements")
				}
				const position = this.prev
				const args = this.callArguments(endLine, asStatement)
				expr = this.call(expr, args, position)
			} else if (t.value === "{") {
				const position = this.prev
				expr = this.call(expr, [this.table()], position)
			} else break
		}
		return expr
	}

	call(func, args, position) {
		return { type: "Call", line: func.line, col: func.col, opLine: func.opLine ?? func.endLine ?? position.line, opCol: func.opCol ?? func.col, func, args, endLine: this.prev.endLine }
	}

	callArguments(endLine) {
		const t = this.tok
		if (t.type === "string" || t.type === "interpWhole") {
			this.next()
			return [this.node("String", t, { value: t.value })]
		}
		if (t.type === "interpBegin") return [this.interpolated()]
		if (this.is("{")) return [this.table()]
		if (!this.is("(")) return null
		if (t.line !== endLine) this.fail("Ambiguous syntax: this looks like an argument list for a function call, but could also be a start of new statement; use ';' to separate statements")
		this.next()
		const args = this.is(")") ? [] : this.expressionList()
		this.expectClose(")", t, "(")
		return args
	}

	// types: kept as light nodes, they never affect how the code runs
	typeAlias(start, exported) {
		this.next()
		if (this.is("function")) {
			const token = this.next()
			const name = this.name("type function name")
			const func = this.functionBody(token, name.value, false)
			return this.node("TypeFunction", start, { name: name.value, func, exported })
		}
		const name = this.name("type name")
		const generics = this.is("<") ? this.genericList(true) : null
		this.expect("=", "when parsing type alias")
		const value = this.type()
		return this.node("TypeAlias", start, { name: name.value, generics, value, exported })
	}

	genericList(defaults) {
		const open = this.next()
		const list = []
		if (!this.is(">")) {
			do {
				const token = this.name("generic type list")
				const pack = !!this.accept("...")
				let fallback = null
				if (defaults && this.accept("=")) fallback = pack ? this.typeArgument() : this.type()
				list.push({ name: token.value, pack, fallback })
			} while (this.accept(","))
		}
		this.closeAngle(open)
		return list
	}

	closeAngle(open) {
		if (this.is(">=")) {
			// "Foo<T>=" is lexed as ">" "=" here, exactly where it is needed.
			this.tok = { ...this.tok, value: "=", col: this.tok.col + 1 }
			return
		}
		this.expectClose(">", open, "<")
	}

	returnType() {
		if (this.is("(")) return this.parenType(true)
		if (this.is("...")) return this.typePackTail(true)
		const type = this.type()
		if (type.type === "TypeRef" && this.is("...")) {
			this.next()
			return this.node("TypePackRef", type, { name: type.name })
		}
		return type
	}

	typePackTail(consume) {
		const start = this.tok
		if (consume) this.next()
		const type = this.type()
		if (this.accept("...")) return this.node("TypePackRef", start, { name: type.name })
		return this.node("TypeVariadic", start, { of: type })
	}

	typeArgument() {
		if (this.is("...")) return this.typePackTail(true)
		if (this.is("(")) return this.parenType(true)
		const type = this.type()
		if (this.accept("...")) return this.node("TypePackRef", type, { name: type.name })
		return type
	}

	type() {
		this.enter()
		const start = this.tok
		if (!this.accept("|")) this.accept("&")
		const first = this.simpleType()
		const result = this.typeSuffix(first, start)
		this.depth--
		return result
	}

	typeSuffix(first, start) {
		const parts = [first]
		let union = false
		let intersection = false
		for (;;) {
			if (this.accept("?")) {
				parts.push(this.node("TypeRef", start, { name: "nil", args: [] }))
				union = true
			} else if (this.accept("|")) {
				parts.push(this.simpleType())
				union = true
			} else if (this.accept("&")) {
				parts.push(this.simpleType())
				intersection = true
			} else break
			if (union && intersection) this.fail("Mixing union and intersection types is not allowed; consider wrapping in parentheses")
		}
		if (parts.length === 1) return first
		return this.node(union ? "TypeUnion" : "TypeIntersection", start, { parts })
	}

	simpleType() {
		const t = this.tok
		if (t.type === "string" || t.type === "interpWhole") {
			this.next()
			return this.node("TypeLiteral", t, { value: t.value })
		}
		if (this.is("nil") || this.is("true") || this.is("false")) {
			this.next()
			return this.node("TypeRef", t, { name: t.value, args: [] })
		}
		if (t.type === "name") {
			this.next()
			if (t.value === "typeof" && this.is("(")) {
				const open = this.next()
				const expr = this.expression()
				this.expectClose(")", open, "(")
				return this.node("TypeOf", t, { expr })
			}
			let prefix = null
			let name = t.value
			if (this.accept(".")) {
				prefix = name
				name = this.name("type name").value
			}
			const args = []
			if (this.is("<")) {
				const open = this.next()
				if (!this.is(">")) {
					do args.push(this.typeArgument())
					while (this.accept(","))
				}
				this.closeAngle(open)
			}
			return this.node("TypeRef", t, { prefix, name, args })
		}
		if (this.is("{")) return this.tableType()
		if (this.is("(")) return this.parenType(false)
		if (this.is("<")) {
			const generics = this.genericList(false)
			const func = this.parenType(false)
			if (func.type !== "TypeFunctionSig") this.fail("Expected '->' when parsing function type")
			func.generics = generics
			return func
		}
		if (t.type === "keyword" && t.value === "function") this.fail("Using 'function' as a type annotation is not supported, consider replacing with a function type annotation e.g. '(...any) -> ...any'")
		return this.fail(`Expected type, got ${this.describe()}`)
	}

	tableType() {
		const start = this.next()
		const fields = []
		let indexer = null
		let first = true
		while (!this.is("}")) {
			const t = this.tok
			if (t.type === "name" && (t.value === "read" || t.value === "write") && (this.peek().type === "name" || (this.peek().type === "op" && this.peek().value === "["))) this.next()
			if (this.is("[")) {
				const open = this.next()
				const key = this.type()
				this.expectClose("]", open, "[")
				this.expect(":", "when parsing table field")
				const value = this.type()
				if (key.type === "TypeLiteral") fields.push({ name: key.value, value })
				else indexer = { key, value }
			} else if (this.tok.type === "name" && this.peek().type === "op" && this.peek().value === ":") {
				const name = this.next()
				this.next()
				fields.push({ name: name.value, value: this.type() })
			} else if (first) {
				const value = this.type()
				this.expectClose("}", start, "{")
				return this.node("TypeTable", start, { fields, indexer: { key: null, value } })
			} else this.fail(`Expected identifier when parsing table field, got ${this.describe()}`)
			first = false
			if (!this.accept(",") && !this.accept(";") && !this.is("}")) this.expectClose("}", start, "{")
		}
		this.next()
		return this.node("TypeTable", start, { fields, indexer })
	}

	parenType(allowPack) {
		const start = this.next()
		const params = []
		let named = false
		let tail = null
		if (!this.is(")")) {
			do {
				if (this.is("...")) {
					tail = this.typePackTail(true)
					break
				}
				if (this.tok.type === "name" && this.peek().type === "op" && this.peek().value === ":") {
					this.next()
					this.next()
					named = true
				}
				const type = this.type()
				if (this.accept("...")) {
					tail = this.node("TypePackRef", type, { name: type.name })
					break
				}
				params.push(type)
			} while (this.accept(","))
		}
		this.expectClose(")", start, "(")
		if (this.is("->")) {
			this.next()
			const returns = this.returnType()
			const func = this.node("TypeFunctionSig", start, { params, tail, returns })
			return allowPack ? this.typeSuffix(func, start) : func
		}
		if (params.length === 1 && !tail && !named) {
			const group = this.node("TypeGroup", start, { of: params[0] })
			return allowPack ? this.typeSuffix(group, start) : group
		}
		if (allowPack) return this.node("TypePack", start, { params, tail })
		return this.fail(`Expected '->' when parsing function type, got ${this.describe()}`)
	}
}

export function pathName(expr) {
	if (expr.type === "Name") return expr.name
	if (expr.type === "Index" && expr.key.type === "String") {
		const base = pathName(expr.object)
		return base ? `${base}.${expr.key.value}` : expr.key.value
	}
	return undefined
}
