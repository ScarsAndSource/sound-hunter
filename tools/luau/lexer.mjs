// Turns Luau source into a flat token array. Strings are decoded here, including `interpolated {parts}`.
export class LuauSyntaxError extends Error {
	constructor(message, line, column, filename) {
		super(`${filename ?? "?"}:${line}:${column}: ${message}`)
		this.name = "LuauSyntaxError"
		this.reason = message
		this.line = line
		this.column = column
		this.filename = filename
	}
}

export const KEYWORDS = new Set([
	"and", "break", "do", "else", "elseif", "end", "false", "for", "function", "if", "in", "local",
	"nil", "not", "or", "repeat", "return", "then", "true", "until", "while",
])

const OPERATORS3 = new Set(["...", "..=", "//="])
const OPERATORS2 = new Set(["==", "~=", "<=", ">=", "..", "//", "::", "->", "+=", "-=", "*=", "/=", "%=", "^="])
const OPERATORS1 = "+-*/%^#<>=(){}[];:,.&|?"

const isDigit = (c) => c >= 48 && c <= 57
const isHex = (c) => isDigit(c) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102)
const isStart = (c) => (c >= 97 && c <= 122) || (c >= 65 && c <= 90) || c === 95
const isPart = (c) => isStart(c) || isDigit(c)

// A raw byte above 127 that is not valid UTF-8 is kept as a lone low surrogate, so strings stay ordinary JS strings.
export const BYTE_BASE = 0xdc00

export function tokenize(source, filename) {
	const tokens = []
	const braces = [] // "{" for a plain brace, "`" for one opened by an interpolated string
	let pos = 0
	let line = 1
	let lineStart = 0
	const length = source.length

	const fail = (message, atLine = line, atColumn = pos - lineStart + 1) => {
		throw new LuauSyntaxError(message, atLine, atColumn, filename)
	}
	const newline = () => {
		line++
		lineStart = pos
	}
	// Reads "[==[" at pos and returns its level, or -1.
	const longLevel = () => {
		let at = pos + 1
		while (source.charCodeAt(at) === 61) at++
		return source.charCodeAt(at) === 91 ? at - pos - 1 : -1
	}
	const longBody = (level, what) => {
		const startLine = line
		const startColumn = pos - lineStart + 1
		pos += level + 2
		if (source[pos] === "\r") pos++
		if (source[pos] === "\n") {
			pos++
			newline()
		}
		const close = "]" + "=".repeat(level) + "]"
		const end = source.indexOf(close, pos)
		if (end < 0) fail(`Malformed ${what}; did you forget to close it with '${close}'?`, startLine, startColumn)
		const text = source.slice(pos, end)
		for (let i = pos; i < end; i++) {
			if (source.charCodeAt(i) === 10) {
				line++
				lineStart = i + 1
			}
		}
		pos = end + close.length
		return text.replace(/\r\n/g, "\n")
	}
	const escape = () => {
		// pos is on the backslash
		const at = pos
		pos++
		const c = source[pos]
		pos++
		switch (c) {
			case "a": return "\x07"
			case "b": return "\b"
			case "f": return "\f"
			case "n": return "\n"
			case "r": return "\r"
			case "t": return "\t"
			case "v": return "\v"
			case "\r":
				if (source[pos] === "\n") pos++
				newline()
				return "\n"
			case "\n":
				newline()
				return "\n"
			case "z":
				while (pos < length && /\s/.test(source[pos])) {
					const wasNewline = source[pos] === "\n"
					pos++
					if (wasNewline) newline()
				}
				return ""
			case "x": {
				const hex = source.slice(pos, pos + 2)
				if (!/^[0-9a-fA-F]{2}$/.test(hex)) fail("Invalid escape sequence: \\x needs two hexadecimal digits", line, at - lineStart + 1)
				pos += 2
				return rawByte(parseInt(hex, 16))
			}
			case "u": {
				const match = /^\{([0-9a-fA-F]+)\}/.exec(source.slice(pos, pos + 12))
				if (!match || parseInt(match[1], 16) > 0x10ffff) fail("Invalid escape sequence: \\u needs a code point in braces", line, at - lineStart + 1)
				pos += match[0].length
				return String.fromCodePoint(parseInt(match[1], 16))
			}
			case undefined:
				return fail("Malformed string")
		}
		if (isDigit(c.charCodeAt(0))) {
			pos--
			let digits = ""
			while (digits.length < 3 && isDigit(source.charCodeAt(pos))) digits += source[pos++]
			const code = Number(digits)
			if (code > 255) fail("Invalid escape sequence: decimal escape is larger than 255", line, at - lineStart + 1)
			return rawByte(code)
		}
		return c
	}
	const rawByte = (code) => String.fromCharCode(code < 128 ? code : BYTE_BASE + code)

	const push = (type, value, startLine, startColumn, start) => {
		tokens.push({ type, value, line: startLine, col: startColumn, start, end: pos, endLine: line })
	}

	// Reads string text after "`" or "}" up to the next "{" or "`". Returns true when the string is finished.
	const interpolated = (first, startLine, startColumn, start) => {
		let text = ""
		for (;;) {
			const c = source[pos]
			if (pos >= length || c === "\n") fail("Malformed interpolated string; did you forget to add a '`'?", startLine, startColumn)
			if (c === "`") {
				pos++
				push(first ? "interpWhole" : "interpEnd", normalizeBytes(text), startLine, startColumn, start)
				return
			}
			if (c === "{") {
				if (source[pos + 1] === "{") fail("Double braces are not permitted within interpolated strings; did you mean '\\{'?")
				pos++
				braces.push("`")
				push(first ? "interpBegin" : "interpMid", normalizeBytes(text), startLine, startColumn, start)
				return
			}
			if (c === "\\") text += escape()
			else {
				text += c
				pos++
			}
		}
	}

	if (source.charCodeAt(0) === 0xfeff) {
		pos = 1
		lineStart = 1
	}
	if (source.startsWith("#!", pos)) while (pos < length && source[pos] !== "\n") pos++

	while (pos < length) {
		const code = source.charCodeAt(pos)
		if (code === 10) {
			pos++
			newline()
			continue
		}
		if (code === 32 || code === 9 || code === 13 || code === 11 || code === 12) {
			pos++
			continue
		}
		const startLine = line
		const start = pos
		const startColumn = pos - lineStart + 1

		if (code === 45 && source.charCodeAt(pos + 1) === 45) {
			pos += 2
			const level = source.charCodeAt(pos) === 91 ? longLevel() : -1
			if (level >= 0) longBody(level, "comment")
			else while (pos < length && source.charCodeAt(pos) !== 10) pos++
			continue
		}
		if (isStart(code)) {
			pos++
			while (isPart(source.charCodeAt(pos))) pos++
			const word = source.slice(start, pos)
			push(KEYWORDS.has(word) ? "keyword" : "name", word, startLine, startColumn, start)
			continue
		}
		if (isDigit(code) || (code === 46 && isDigit(source.charCodeAt(pos + 1)))) {
			let value
			const second = source.charCodeAt(pos + 1) | 32
			if (code === 48 && (second === 120 || second === 98)) {
				pos += 2
				while (isPart(source.charCodeAt(pos))) pos++
				const digits = source.slice(start + 2, pos).replace(/_/g, "")
				if (!(second === 120 ? /^[0-9a-fA-F]+$/ : /^[01]+$/).test(digits)) fail("Malformed number", startLine, startColumn)
				value = Number(BigInt((second === 120 ? "0x" : "0b") + digits))
			} else {
				while (isDigit(source.charCodeAt(pos)) || source.charCodeAt(pos) === 46 || source.charCodeAt(pos) === 95) pos++
				if ((source.charCodeAt(pos) | 32) === 101) {
					pos++
					if (source[pos] === "+" || source[pos] === "-") pos++
				}
				while (isPart(source.charCodeAt(pos))) pos++
				const digits = source.slice(start, pos).replace(/_/g, "")
				if (!/^(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$/.test(digits)) fail("Malformed number", startLine, startColumn)
				value = Number(digits)
			}
			push("number", value, startLine, startColumn, start)
			continue
		}
		if (code === 34 || code === 39) {
			pos++
			let text = ""
			let from = pos
			for (;;) {
				const c = source.charCodeAt(pos)
				if (pos >= length || c === 10) fail("Malformed string; did you forget to finish it?", startLine, startColumn)
				if (c === code) break
				if (c === 92) {
					text += source.slice(from, pos) + escape()
					from = pos
				} else pos++
			}
			text += source.slice(from, pos)
			pos++
			push("string", normalizeBytes(text), startLine, startColumn, start)
			continue
		}
		if (code === 96) {
			pos++
			interpolated(true, startLine, startColumn, start)
			continue
		}
		if (code === 91) {
			const level = longLevel()
			if (level >= 0) {
				const text = longBody(level, "string")
				push("string", text, startLine, startColumn, start)
				continue
			}
		}
		if (code === 64) {
			pos++
			if (source[pos] === "[") {
				const end = source.indexOf("]", pos)
				if (end < 0) fail("Malformed attribute list")
				pos = end + 1
			} else {
				if (!isStart(source.charCodeAt(pos))) fail("Attribute name is missing")
				while (isPart(source.charCodeAt(pos))) pos++
			}
			push("attribute", source.slice(start + 1, pos), startLine, startColumn, start)
			continue
		}
		if (code === 125 && braces.length && braces[braces.length - 1] === "`") {
			braces.pop()
			pos++
			interpolated(false, startLine, startColumn, start)
			continue
		}
		const three = source.substr(pos, 3)
		const two = source.substr(pos, 2)
		let op
		if (OPERATORS3.has(three)) op = three
		else if (OPERATORS2.has(two)) op = two
		else if (OPERATORS1.includes(source[pos])) op = source[pos]
		else if (two === "!=") fail("Unexpected '!='; did you mean '~='?")
		else fail(`Unexpected character '${String.fromCodePoint(source.codePointAt(pos))}'`)
		if (op === "{") braces.push("{")
		else if (op === "}") braces.pop()
		pos += op.length
		push("op", op, startLine, startColumn, start)
	}
	push("eof", "<eof>", line, pos - lineStart + 1, pos)
	return tokens
}

// Joins escaped bytes that together form valid UTF-8 ("\xE2\x96\x88") back into real characters.
export function normalizeBytes(text) {
	if (!/[\uDC80-\uDCFF]/.test(text)) return text
	return bytesToString(stringToBytes(text))
}

const encoder = new TextEncoder()

export function stringToBytes(text) {
	let plain = true
	for (let i = 0; i < text.length; i++) {
		const c = text.charCodeAt(i)
		if (c >= 0xdc80 && c <= 0xdcff) {
			const before = i > 0 ? text.charCodeAt(i - 1) : 0
			if (before < 0xd800 || before > 0xdbff) {
				plain = false
				break
			}
		}
	}
	if (plain) return encoder.encode(text)
	const out = []
	for (let i = 0; i < text.length; i++) {
		const c = text.codePointAt(i)
		if (c > 0xffff) i++
		if (c >= 0xdc80 && c <= 0xdcff) out.push(c - BYTE_BASE)
		else if (c < 0x80) out.push(c)
		else out.push(...encoder.encode(String.fromCodePoint(c)))
	}
	return Uint8Array.from(out)
}

export function bytesToString(bytes) {
	let out = ""
	const n = bytes.length
	for (let i = 0; i < n; ) {
		const b = bytes[i]
		if (b < 0x80) {
			out += String.fromCharCode(b)
			i++
			continue
		}
		const size = b >= 0xf0 && b < 0xf5 ? 4 : b >= 0xe0 && b < 0xf0 ? 3 : b >= 0xc2 && b < 0xe0 ? 2 : 0
		let point = size === 4 ? b & 7 : size === 3 ? b & 15 : b & 31
		let ok = size > 0 && i + size <= n
		for (let j = 1; ok && j < size; j++) {
			const next = bytes[i + j]
			if ((next & 0xc0) !== 0x80) ok = false
			point = (point << 6) | (next & 0x3f)
		}
		if (ok && ((size === 3 && (point < 0x800 || (point >= 0xd800 && point < 0xe000))) || (size === 4 && (point < 0x10000 || point > 0x10ffff)))) ok = false
		if (ok) {
			out += String.fromCodePoint(point)
			i += size
		} else {
			out += String.fromCharCode(BYTE_BASE + b)
			i++
		}
	}
	return out
}
