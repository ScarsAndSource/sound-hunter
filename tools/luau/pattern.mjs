// Lua patterns, a port of the matcher in lstrlib.c. Works on strings holding one byte per character.
import { throwError } from "./runtime.mjs"

const MAX_DEPTH = 200
const POSITION = -2
const UNCLOSED = -1

const code = (s, i) => s.charCodeAt(i)
function classMatches(c, k) {
	const lower = k | 32
	let r
	switch (lower) {
		case 97: r = (c >= 65 && c <= 90) || (c >= 97 && c <= 122); break // a
		case 99: r = c < 32 || c === 127; break // c
		case 100: r = c >= 48 && c <= 57; break // d
		case 103: r = c > 32 && c < 127; break // g
		case 108: r = c >= 97 && c <= 122; break // l
		case 112: r = (c >= 33 && c <= 47) || (c >= 58 && c <= 64) || (c >= 91 && c <= 96) || (c >= 123 && c <= 126); break // p
		case 115: r = c === 32 || (c >= 9 && c <= 13); break // s
		case 117: r = c >= 65 && c <= 90; break // u
		case 119: r = (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122); break // w
		case 120: r = (c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102); break // x
		case 122: r = c === 0; break // z
		default: return k === c
	}
	return k >= 65 && k <= 90 ? !r : r
}

class Matcher {
	constructor(s, p) {
		this.s = s
		this.p = p
		this.depth = 0
		this.caps = []
	}
	classEnd(p) {
		const { p: pat } = this
		if (p >= pat.length) throwError("malformed pattern (missing arguments to '%')")
		const c = code(pat, p++)
		if (c === 37) {
			if (p >= pat.length) throwError("malformed pattern (ends with '%')")
			return p + 1
		}
		if (c === 91) {
			if (code(pat, p) === 94) p++
			do {
				if (p >= pat.length) throwError("malformed pattern (missing ']')")
				if (code(pat, p++) === 37) p++
			} while (code(pat, p) !== 93)
			return p + 1
		}
		return p
	}
	setMatches(c, p, end) {
		const { p: pat } = this
		let positive = true
		if (code(pat, p + 1) === 94) {
			positive = false
			p++
		}
		while (++p < end) {
			const k = code(pat, p)
			if (k === 37) {
				p++
				if (classMatches(c, code(pat, p))) return positive
			} else if (code(pat, p + 1) === 45 && p + 2 < end) {
				p += 2
				if (k <= c && c <= code(pat, p)) return positive
			} else if (k === c) return positive
		}
		return !positive
	}
	single(s, p, ep) {
		if (s >= this.s.length) return false
		const c = code(this.s, s)
		switch (code(this.p, p)) {
			case 46: return true
			case 37: return classMatches(c, code(this.p, p + 1))
			case 91: return this.setMatches(c, p, ep - 1)
			default: return code(this.p, p) === c
		}
	}
	match(s, p) {
		if (++this.depth > MAX_DEPTH) throwError("pattern too complex")
		try {
			for (;;) {
				if (p >= this.p.length) return s
				const c = code(this.p, p)
				if (c === 40) {
					const position = code(this.p, p + 1) === 41
					this.caps.push({ start: s, len: position ? POSITION : UNCLOSED })
					const r = this.match(s, position ? p + 2 : p + 1)
					if (r === -1) this.caps.pop()
					return r
				}
				if (c === 41) {
					let l = this.caps.length - 1
					while (l >= 0 && this.caps[l].len !== UNCLOSED) l--
					if (l < 0) throwError("invalid pattern capture")
					this.caps[l].len = s - this.caps[l].start
					const r = this.match(s, p + 1)
					if (r === -1) this.caps[l].len = UNCLOSED
					return r
				}
				if (c === 36 && p + 1 === this.p.length) return s === this.s.length ? s : -1
				if (c === 37) {
					const n = code(this.p, p + 1)
					if (n === 98) {
						s = this.balance(s, p + 2)
						if (s === -1) return -1
						p += 4
						continue
					}
					if (n === 102) {
						p += 2
						if (code(this.p, p) !== 91) throwError("missing '[' after '%f' in pattern")
						const ep = this.classEnd(p)
						const before = s === 0 ? 0 : code(this.s, s - 1)
						const after = s < this.s.length ? code(this.s, s) : 0
						if (!this.setMatches(before, p, ep - 1) && this.setMatches(after, p, ep - 1)) {
							p = ep
							continue
						}
						return -1
					}
					if (n >= 48 && n <= 57) {
						const cap = this.caps[n - 49]
						if (!cap || cap.len === UNCLOSED) throwError(`invalid capture index %${n - 48}`)
						const text = this.s.substr(cap.start, cap.len)
						if (!this.s.startsWith(text, s)) return -1
						s += text.length
						p += 2
						continue
					}
				}
				const ep = this.classEnd(p)
				const suffix = ep < this.p.length ? code(this.p, ep) : 0
				if (suffix === 63) {
					if (this.single(s, p, ep)) {
						const r = this.match(s + 1, ep + 1)
						if (r !== -1) return r
					}
					p = ep + 1
					continue
				}
				if (suffix === 43 || suffix === 42) {
					let i = 0
					while (this.single(s + i, p, ep)) i++
					for (const least = suffix === 43 ? 1 : 0; i >= least; i--) {
						const r = this.match(s + i, ep + 1)
						if (r !== -1) return r
					}
					return -1
				}
				if (suffix === 45) {
					for (;;) {
						const r = this.match(s, ep + 1)
						if (r !== -1) return r
						if (!this.single(s, p, ep)) return -1
						s++
					}
				}
				if (!this.single(s, p, ep)) return -1
				s++
				p = ep
			}
		} finally {
			this.depth--
		}
	}
	balance(s, p) {
		if (p + 1 >= this.p.length) throwError("malformed pattern (missing arguments to '%b')")
		if (s >= this.s.length || code(this.s, s) !== code(this.p, p)) return -1
		const open = code(this.p, p)
		const close = code(this.p, p + 1)
		let depth = 1
		for (let i = s + 1; i < this.s.length; i++) {
			const c = code(this.s, i)
			if (c === close) {
				if (--depth === 0) return i + 1
			} else if (c === open) depth++
		}
		return -1
	}
	captures(start, end, whole) {
		if (this.caps.length === 0) return whole ? [this.s.slice(start, end)] : []
		return this.caps.map((c) => {
			if (c.len === UNCLOSED) throwError("unfinished capture")
			return c.len === POSITION ? c.start + 1 : this.s.substr(c.start, c.len)
		})
	}
}

function search(s, p, from, whole) {
	const anchor = p[0] === "^"
	const m = new Matcher(s, p)
	do {
		m.caps.length = 0
		const end = m.match(from, anchor ? 1 : 0)
		if (end !== -1) return { start: from, end, captures: m.captures(from, end, whole) }
		from++
	} while (from <= s.length && !anchor)
	return undefined
}

export const patternFind = (s, p, from) => search(s, p, from, false)
export const patternMatch = (s, p, from) => search(s, p, from, true)?.captures

export function patternGmatch(s, p) {
	let at = 0
	let last = -1
	return () => {
		const m = new Matcher(s, p)
		for (; at <= s.length; at++) {
			m.caps.length = 0
			const end = m.match(at, 0)
			if (end !== -1 && end !== last) {
				const start = at
				at = last = end
				return m.captures(start, end, true)
			}
		}
		return undefined
	}
}

export function patternGsub(s, p, replace, max) {
	const anchor = p[0] === "^"
	const m = new Matcher(s, p)
	let at = 0
	let count = 0
	let out = ""
	while (count < max) {
		m.caps.length = 0
		const end = m.match(at, anchor ? 1 : 0)
		if (end !== -1) {
			count++
			out += replace(s.slice(at, end), m.captures(at, end, true))
		}
		if (end !== -1 && end > at) at = end
		else if (at < s.length) out += s[at++]
		else break
		if (anchor) break
	}
	return { text: out + s.slice(at), count }
}
