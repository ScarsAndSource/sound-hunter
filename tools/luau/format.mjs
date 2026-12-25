// string.format
import { throwError, tostring, typeOf, str2num } from "./runtime.mjs"

// C rounds exact ties to even; toFixed rounds them up.
function fixed(x, digits) {
	if (Math.abs(x) >= 1e21) return BigInt(x).toString() + (digits ? "." + "0".repeat(digits) : "")
	const text = x.toFixed(digits)
	const long = x.toFixed(Math.min(100, digits + 30))
	const cut = long.length - Math.min(100 - digits, 30)
	const tail = long.slice(cut).replace(/^\./, "")
	if (!/^50*$/.test(tail)) return text
	const low = long.slice(0, cut).replace(/\.$/, "")
	return Number(low[low.length - 1]) % 2 === 0 ? low : text
}
const exponent = (text) => text.replace(/e([+-])(\d)$/, "e$10$2")

function general(x, precision, alternate) {
	if (x === 0) return "0"
	const p = precision === 0 ? 1 : precision
	const e = Number(x.toExponential(p - 1).split("e")[1])
	if (e < -4 || e >= p) {
		let text = x.toExponential(p - 1)
		if (!alternate) text = text.replace(/\.?0+e/, "e")
		return exponent(text)
	}
	const text = fixed(x, p - 1 - e)
	return !alternate && text.includes(".") ? text.replace(/\.?0+$/, "") : text
}

export function format(f, args) {
	let out = ""
	let n = 0
	const argument = () => {
		if (n >= args.length) throwError(`missing argument #${n + 2} to 'format'`)
		return args[n++]
	}
	const number = () => {
		const v = argument()
		const x = typeof v === "string" ? str2num(v) : v
		if (typeof x !== "number") throwError(`invalid argument #${n + 1} to 'format' (number expected, got ${typeOf(v)})`)
		return x
	}
	for (let i = 0; i < f.length; i++) {
		if (f[i] !== "%") {
			out += f[i]
			continue
		}
		if (f[i + 1] === "%") {
			out += "%"
			i++
			continue
		}
		if (f[i + 1] === "*") {
			out += tostring(argument())
			i++
			continue
		}
		const spec = /^([-+ #0]*)(\d*)(?:\.(\d*))?(.?)/.exec(f.slice(i + 1, i + 40))
		const [all, flags, width, dot, kind] = spec
		const precision = dot === undefined ? undefined : Number(dot || 0)
		if (flags.length > 5 || width.length > 2 || precision > 99) throwError("invalid format (width or precision too long)")
		i += all.length
		let text
		let numeric = true
		switch (kind) {
			case "d": case "i": {
				const x = Math.trunc(number())
				text = Number.isFinite(x) ? BigInt(x).toString() : "-9223372036854775808"
				break
			}
			case "u": case "x": case "X": case "o": {
				const x = number()
				const big = BigInt.asUintN(64, BigInt(Number.isFinite(x) ? Math.trunc(x) : 0))
				text = big.toString(kind === "u" ? 10 : kind === "o" ? 8 : 16)
				if (flags.includes("#") && big !== 0n) text = kind === "o" ? "0" + text : kind === "u" ? text : "0x" + text
				if (kind === "X") text = text.toUpperCase()
				break
			}
			case "f": case "F": case "e": case "E": case "g": case "G": case "a": case "A": {
				const x = number()
				if (!Number.isFinite(x)) text = Number.isNaN(x) ? "nan" : x > 0 ? "inf" : "-inf"
				else {
					const p = precision ?? 6
					const lower = kind.toLowerCase()
					text = lower === "f" ? fixed(x, p) : lower === "e" ? exponent(x.toExponential(p)) : lower === "g" ? general(x, p, flags.includes("#")) : x.toString(16)
					if (Object.is(x, -0) && text[0] !== "-") text = "-" + text
				}
				if (kind === kind.toUpperCase()) text = text.toUpperCase()
				break
			}
			case "c": text = String.fromCharCode(number()); numeric = false; break
			case "q": {
				const v = argument()
				numeric = false
				text = typeof v === "string" ? `"${v.replace(/["\\\n]/g, "\\$&").replace(/\r/g, "\\r").replace(/\0/g, "\\000")}"` : tostring(v)
				break
			}
			case "s":
				numeric = false
				text = tostring(argument())
				if (precision !== undefined) text = text.slice(0, precision)
				break
			default: throwError(`invalid option '%${all}' to 'format'`)
		}
		if (numeric) {
			if (precision !== undefined && "diuxXo".includes(kind)) text = text.replace(/\d.*$/, (digits) => digits.padStart(precision, "0"))
			if (text[0] !== "-") {
				if (flags.includes("+")) text = "+" + text
				else if (flags.includes(" ")) text = " " + text
			}
		}
		const size = Number(width)
		if (text.length < size) {
			if (flags.includes("-")) text = text.padEnd(size)
			else if (numeric && flags.includes("0") && !/inf|nan/i.test(text) && !("diuxXo".includes(kind) && precision !== undefined)) {
				const sign = /^[+ -]?(0x)?/i.exec(text)[0]
				text = sign + text.slice(sign.length).padStart(size - sign.length, "0")
			} else text = text.padStart(size)
		}
		out += text
	}
	return out
}
