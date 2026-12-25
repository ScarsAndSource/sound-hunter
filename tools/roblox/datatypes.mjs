// Roblox value types with the engine's maths. Vector, CFrame and Color3 components are 32-bit floats, as in Roblox.
import { Userdata, LuaTable, hostFn, fail, luaTypeOf } from "./vm.mjs";
import { ENUMS, suggest } from "./api.mjs";

const f32 = Math.fround;
const num = (value) => {
	if (Number.isInteger(value)) return String(value);
	if (value === Infinity) return "inf";
	if (value === -Infinity) return "-inf";
	if (value !== value) return "nan";
	return String(Number(value.toPrecision(9)));
};

export function argError(index, fn, expected, got) {
	const name = got === undefined ? "nil" : luaTypeOf(got);
	fail(`invalid argument #${index} to '${fn}' (${expected} expected, got ${name})`);
}
export function checkNumber(value, index, fn) {
	if (typeof value === "number") return value;
	if (typeof value === "string" && value.trim() !== "" && !Number.isNaN(Number(value))) return Number(value);
	return argError(index, fn, "number", value);
}
// Missing trailing arguments are `fallback`; an explicit nil in the middle is almost always a bug, so it is an error.
export const optNumber = (args, i, fn, fallback = 0) => (i >= args.length ? fallback : checkNumber(args[i], i + 1, fn));
export function check(value, Class, index, fn) {
	if (!(value instanceof Class)) argError(index, fn, Class.typeName, value);
	return value;
}

class Value extends Userdata {
	get luaTypeName() { return this.constructor.typeName; }
	luaIndex(key) {
		const method = this.constructor.methods?.[key];
		if (method) return method;
		if (Object.hasOwn(this.constructor.fields, key)) return this.constructor.fields[key](this);
		return fail(`${key} is not a valid member of ${this.luaTypeName}`);
	}
	luaNewIndex(key) { fail(`${key} cannot be assigned to: ${this.luaTypeName} is immutable`); }
}
const methods = (Class, table) => {
	Class.methods = Object.create(null);
	for (const [name, fn] of Object.entries(table)) {
		Class.methods[name] = hostFn(name, (args, vm, thread) => {
			if (!(args[0] instanceof Class)) argError(1, name, Class.typeName, args[0]);
			return fn(args[0], args, vm, thread);
		});
	}
};

// ---------------------------------------------------------------- Enum

export class EnumItem extends Userdata {
	constructor(type, name, value) { super(); this.type = type; this.name = name; this.value = value; }
	get luaTypeName() { return "EnumItem"; }
	luaIndex(key) {
		if (key === "Name") return this.name;
		if (key === "Value") return this.value;
		if (key === "EnumType") return this.type;
		if (key === "IsA") return enumItemIsA;
		return fail(`${key} is not a valid member of EnumItem "${this.luaToString()}"`);
	}
	luaNewIndex(key) { fail(`${key} cannot be assigned to`); }
	luaToString() { return `Enum.${this.type.name}.${this.name}`; }
}
const enumItemIsA = hostFn("IsA", (args) => args[0].type.name === args[1]);
export class EnumType extends Userdata {
	constructor(name, items) {
		super();
		this.name = name;
		this.items = new Map(Object.entries(items).map(([item, value]) => [item, new EnumItem(this, item, value)]));
		this.byValue = new Map([...this.items.values()].map((item) => [item.value, item]));
	}
	get luaTypeName() { return "Enum"; }
	luaIndex(key) {
		const item = this.items.get(key);
		if (item) return item;
		if (key === "GetEnumItems") return enumTypeItems;
		if (key === "FromName") return enumFromName;
		if (key === "FromValue") return enumFromValue;
		return fail(`${key} is not a valid member of "Enum.${this.name}"${suggest(String(key), this.items.keys())}`);
	}
	luaNewIndex(key) { fail(`${key} cannot be assigned to`); }
	luaToString() { return this.name; }
}
const enumTypeItems = hostFn("GetEnumItems", (args) => listToTable([...args[0].items.values()]));
const enumFromName = hostFn("FromName", (args) => args[0].items.get(args[1]));
const enumFromValue = hostFn("FromValue", (args) => args[0].byValue.get(args[1]));
class Enums extends Userdata {
	constructor() {
		super();
		this.types = new Map(Object.entries(ENUMS).map(([name, items]) => [name, new EnumType(name, items)]));
	}
	get luaTypeName() { return "Enums"; }
	luaIndex(key) {
		const type = this.types.get(key);
		if (type) return type;
		if (key === "GetEnums") return enumsList;
		return fail(`${key} is not a valid member of "Enum"${suggest(String(key), this.types.keys())}`);
	}
	luaNewIndex(key) { fail(`${key} cannot be assigned to`); }
	luaToString() { return "Enums"; }
}
const enumsList = hostFn("GetEnums", (args) => listToTable([...args[0].types.values()]));
export const Enum = new Enums();
export const enumItem = (type, name) => Enum.types.get(type).items.get(name);

export function listToTable(list) {
	const table = new LuaTable();
	for (let i = 0; i < list.length; i++) table.set(i + 1, list[i]);
	return table;
}
export function tableToList(table) {
	const list = [];
	for (let i = 1; ; i++) {
		const value = table.get(i);
		if (value === undefined) return list;
		list.push(value);
	}
}

// ---------------------------------------------------------------- Vector3

export class Vector3 extends Value {
	static typeName = "Vector3";
	constructor(x = 0, y = 0, z = 0) { super(); this.x = f32(x); this.y = f32(y); this.z = f32(z); }
	luaIndex(key) {
		switch (key) {
			case "X": case "x": return this.x;
			case "Y": case "y": return this.y;
			case "Z": case "z": return this.z;
			case "Magnitude": case "magnitude": return this.magnitude();
			case "Unit": case "unit": return this.unit();
		}
		return Vector3.methods[key] ?? fail(`${key} is not a valid member of Vector3`);
	}
	magnitude() { return f32(Math.sqrt(this.x * this.x + this.y * this.y + this.z * this.z)); }
	unit() {
		const m = Math.sqrt(this.x * this.x + this.y * this.y + this.z * this.z);
		return new Vector3(this.x / m, this.y / m, this.z / m); // zero gives NaN, exactly like the engine
	}
	add(o) { return new Vector3(this.x + o.x, this.y + o.y, this.z + o.z); }
	sub(o) { return new Vector3(this.x - o.x, this.y - o.y, this.z - o.z); }
	scale(s) { return new Vector3(this.x * s, this.y * s, this.z * s); }
	dot(o) { return this.x * o.x + this.y * o.y + this.z * o.z; }
	cross(o) { return new Vector3(this.y * o.z - this.z * o.y, this.z * o.x - this.x * o.z, this.x * o.y - this.y * o.x); }
	lerp(o, t) { return new Vector3(this.x + (o.x - this.x) * t, this.y + (o.y - this.y) * t, this.z + (o.z - this.z) * t); }
	equals(o) { return this.x === o.x && this.y === o.y && this.z === o.z; }
	luaAdd(a, b) { return bin(a, b, Vector3, "add") ?? a.add(b); }
	luaSub(a, b) { return bin(a, b, Vector3, "sub") ?? a.sub(b); }
	luaMul(a, b) {
		if (typeof b === "number") return a.scale(b);
		if (typeof a === "number") return b.scale(a);
		return bin(a, b, Vector3, "mul") ?? new Vector3(a.x * b.x, a.y * b.y, a.z * b.z);
	}
	luaDiv(a, b) {
		if (typeof b === "number") return new Vector3(a.x / b, a.y / b, a.z / b);
		if (typeof a === "number") return new Vector3(a / b.x, a / b.y, a / b.z);
		return bin(a, b, Vector3, "div") ?? new Vector3(a.x / b.x, a.y / b.y, a.z / b.z);
	}
	luaIDiv(a, b) { const d = this.luaDiv(a, b); return new Vector3(Math.floor(d.x), Math.floor(d.y), Math.floor(d.z)); }
	luaUnm() { return new Vector3(-this.x, -this.y, -this.z); }
	luaEq(a, b) { return a instanceof Vector3 && b instanceof Vector3 && a.equals(b); }
	luaToString() { return `${num(this.x)}, ${num(this.y)}, ${num(this.z)}`; }
}
function bin(a, b, Class, op) {
	if (a instanceof Class && b instanceof Class) return undefined;
	const word = { add: "add", sub: "sub", mul: "mul", div: "div" }[op];
	return fail(`attempt to perform arithmetic (${word}) on ${luaTypeOf(a)} and ${luaTypeOf(b)}`);
}
const map3 = (v, fn) => new Vector3(fn(v.x), fn(v.y), fn(v.z));
const v3arg = (args, i, fn) => check(args[i], Vector3, i + 1, fn);
methods(Vector3, {
	Dot: (v, args) => f32(v.dot(v3arg(args, 1, "Dot"))),
	Cross: (v, args) => v.cross(v3arg(args, 1, "Cross")),
	Lerp: (v, args) => v.lerp(v3arg(args, 1, "Lerp"), checkNumber(args[2], 3, "Lerp")),
	Abs: (v) => map3(v, Math.abs),
	Ceil: (v) => map3(v, Math.ceil),
	Floor: (v) => map3(v, Math.floor),
	Sign: (v) => map3(v, Math.sign),
	Max: (v, args) => args.slice(1).reduce((a, b) => new Vector3(Math.max(a.x, b.x), Math.max(a.y, b.y), Math.max(a.z, b.z)), v),
	Min: (v, args) => args.slice(1).reduce((a, b) => new Vector3(Math.min(a.x, b.x), Math.min(a.y, b.y), Math.min(a.z, b.z)), v),
	FuzzyEq: (v, args) => {
		const o = v3arg(args, 1, "FuzzyEq");
		const e = args[2] ?? 1e-5;
		const near = (a, b) => a === b || Math.abs(a - b) <= e * (Math.abs(a) + 1);
		return near(v.x, o.x) && near(v.y, o.y) && near(v.z, o.z);
	},
	Angle: (v, args) => {
		const o = v3arg(args, 1, "Angle");
		const angle = Math.atan2(v.cross(o).magnitude(), v.dot(o));
		return args[2] && v.cross(o).dot(args[2]) < 0 ? -angle : angle;
	},
});

// ---------------------------------------------------------------- Vector2

export class Vector2 extends Value {
	static typeName = "Vector2";
	constructor(x = 0, y = 0) { super(); this.x = f32(x); this.y = f32(y); }
	luaIndex(key) {
		switch (key) {
			case "X": case "x": return this.x;
			case "Y": case "y": return this.y;
			case "Magnitude": case "magnitude": return f32(Math.hypot(this.x, this.y));
			case "Unit": case "unit": { const m = Math.hypot(this.x, this.y); return new Vector2(this.x / m, this.y / m); }
		}
		return Vector2.methods[key] ?? fail(`${key} is not a valid member of Vector2`);
	}
	luaAdd(a, b) { return bin(a, b, Vector2, "add") ?? new Vector2(a.x + b.x, a.y + b.y); }
	luaSub(a, b) { return bin(a, b, Vector2, "sub") ?? new Vector2(a.x - b.x, a.y - b.y); }
	luaMul(a, b) {
		if (typeof b === "number") return new Vector2(a.x * b, a.y * b);
		if (typeof a === "number") return new Vector2(b.x * a, b.y * a);
		return bin(a, b, Vector2, "mul") ?? new Vector2(a.x * b.x, a.y * b.y);
	}
	luaDiv(a, b) {
		if (typeof b === "number") return new Vector2(a.x / b, a.y / b);
		if (typeof a === "number") return new Vector2(a / b.x, a / b.y);
		return bin(a, b, Vector2, "div") ?? new Vector2(a.x / b.x, a.y / b.y);
	}
	luaIDiv(a, b) { const d = this.luaDiv(a, b); return new Vector2(Math.floor(d.x), Math.floor(d.y)); }
	luaUnm() { return new Vector2(-this.x, -this.y); }
	luaEq(a, b) { return a instanceof Vector2 && b instanceof Vector2 && a.x === b.x && a.y === b.y; }
	luaToString() { return `${num(this.x)}, ${num(this.y)}`; }
}
const v2arg = (args, i, fn) => check(args[i], Vector2, i + 1, fn);
methods(Vector2, {
	Dot: (v, args) => { const o = v2arg(args, 1, "Dot"); return f32(v.x * o.x + v.y * o.y); },
	Cross: (v, args) => { const o = v2arg(args, 1, "Cross"); return f32(v.x * o.y - v.y * o.x); },
	Lerp: (v, args) => { const o = v2arg(args, 1, "Lerp"); const t = checkNumber(args[2], 3, "Lerp"); return new Vector2(v.x + (o.x - v.x) * t, v.y + (o.y - v.y) * t); },
	Abs: (v) => new Vector2(Math.abs(v.x), Math.abs(v.y)),
	Ceil: (v) => new Vector2(Math.ceil(v.x), Math.ceil(v.y)),
	Floor: (v) => new Vector2(Math.floor(v.x), Math.floor(v.y)),
	Sign: (v) => new Vector2(Math.sign(v.x), Math.sign(v.y)),
	Max: (v, args) => args.slice(1).reduce((a, b) => new Vector2(Math.max(a.x, b.x), Math.max(a.y, b.y)), v),
	Min: (v, args) => args.slice(1).reduce((a, b) => new Vector2(Math.min(a.x, b.x), Math.min(a.y, b.y)), v),
	FuzzyEq: (v, args) => { const o = v2arg(args, 1, "FuzzyEq"); const e = args[2] ?? 1e-5; return Math.abs(v.x - o.x) <= e * (Math.abs(v.x) + 1) && Math.abs(v.y - o.y) <= e * (Math.abs(v.y) + 1); },
	Angle: (v, args) => { const o = v2arg(args, 1, "Angle"); const a = Math.atan2(v.x * o.y - v.y * o.x, v.x * o.x + v.y * o.y); return args[2] ? a : Math.abs(a); },
});

// ---------------------------------------------------------------- CFrame

export class CFrame extends Value {
	static typeName = "CFrame";
	// Row-major rotation, the order CFrame:GetComponents() uses. Columns are RightVector, UpVector, and minus LookVector.
	constructor(x = 0, y = 0, z = 0, r00 = 1, r01 = 0, r02 = 0, r10 = 0, r11 = 1, r12 = 0, r20 = 0, r21 = 0, r22 = 1) {
		super();
		this.x = f32(x); this.y = f32(y); this.z = f32(z);
		this.r00 = f32(r00); this.r01 = f32(r01); this.r02 = f32(r02);
		this.r10 = f32(r10); this.r11 = f32(r11); this.r12 = f32(r12);
		this.r20 = f32(r20); this.r21 = f32(r21); this.r22 = f32(r22);
	}
	static fromPosition(p) { return new CFrame(p.x, p.y, p.z); }
	static fromAxes(p, x, y, z) { return new CFrame(p.x, p.y, p.z, x.x, y.x, z.x, x.y, y.y, z.y, x.z, y.z, z.z); }
	static eulerXYZ(rx, ry, rz) { return rotX(rx).mul(rotY(ry)).mul(rotZ(rz)); }
	static eulerYXZ(rx, ry, rz) { return rotY(ry).mul(rotX(rx)).mul(rotZ(rz)); }
	static euler(rx, ry, rz, order) {
		const axis = { X: rotX(rx), Y: rotY(ry), Z: rotZ(rz) };
		return axis[order[0]].mul(axis[order[1]]).mul(axis[order[2]]);
	}
	static axisAngle(axis, angle, p = ZERO) {
		const m = Math.hypot(axis.x, axis.y, axis.z);
		if (m === 0) return CFrame.fromPosition(p);
		const [x, y, z] = [axis.x / m, axis.y / m, axis.z / m];
		const c = Math.cos(angle), s = Math.sin(angle), t = 1 - c;
		return new CFrame(p.x, p.y, p.z, t * x * x + c, t * x * y - s * z, t * x * z + s * y, t * x * y + s * z, t * y * y + c, t * y * z - s * x, t * x * z - s * y, t * y * z + s * x, t * z * z + c);
	}
	static quaternion(p, qx, qy, qz, qw) {
		const m = Math.hypot(qx, qy, qz, qw) || 1;
		const x = qx / m, y = qy / m, z = qz / m, w = qw / m;
		return new CFrame(p.x, p.y, p.z, 1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w), 2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w), 2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y));
	}
	static lookAlong(p, direction, up = UP) {
		const m = Math.hypot(direction.x, direction.y, direction.z);
		if (!(m > 0)) return CFrame.fromPosition(p);
		const b = { x: -direction.x / m, y: -direction.y / m, z: -direction.z / m };
		let r = { x: up.y * b.z - up.z * b.y, y: up.z * b.x - up.x * b.z, z: up.x * b.y - up.y * b.x };
		let rm = Math.hypot(r.x, r.y, r.z);
		if (rm < 1e-6) {
			// Looking along the up vector: any right vector works, the engine keeps world X where it can.
			r = Math.abs(b.x) < 0.9 ? { x: 1 - b.x * b.x, y: -b.x * b.y, z: -b.x * b.z } : { x: -b.z * b.x, y: -b.z * b.y, z: 1 - b.z * b.z };
			rm = Math.hypot(r.x, r.y, r.z);
		}
		r = { x: r.x / rm, y: r.y / rm, z: r.z / rm };
		const u = { x: b.y * r.z - b.z * r.y, y: b.z * r.x - b.x * r.z, z: b.x * r.y - b.y * r.x };
		return CFrame.fromAxes(p, r, u, b);
	}
	static lookAt(p, target, up) { return CFrame.lookAlong(p, { x: target.x - p.x, y: target.y - p.y, z: target.z - p.z }, up); }

	position() { return new Vector3(this.x, this.y, this.z); }
	right() { return new Vector3(this.r00, this.r10, this.r20); }
	up() { return new Vector3(this.r01, this.r11, this.r21); }
	back() { return new Vector3(this.r02, this.r12, this.r22); }
	look() { return new Vector3(-this.r02, -this.r12, -this.r22); }
	withPosition(p) { return new CFrame(p.x, p.y, p.z, this.r00, this.r01, this.r02, this.r10, this.r11, this.r12, this.r20, this.r21, this.r22); }
	mul(o) {
		const a = this;
		return new CFrame(
			a.r00 * o.x + a.r01 * o.y + a.r02 * o.z + a.x, a.r10 * o.x + a.r11 * o.y + a.r12 * o.z + a.y, a.r20 * o.x + a.r21 * o.y + a.r22 * o.z + a.z,
			a.r00 * o.r00 + a.r01 * o.r10 + a.r02 * o.r20, a.r00 * o.r01 + a.r01 * o.r11 + a.r02 * o.r21, a.r00 * o.r02 + a.r01 * o.r12 + a.r02 * o.r22,
			a.r10 * o.r00 + a.r11 * o.r10 + a.r12 * o.r20, a.r10 * o.r01 + a.r11 * o.r11 + a.r12 * o.r21, a.r10 * o.r02 + a.r11 * o.r12 + a.r12 * o.r22,
			a.r20 * o.r00 + a.r21 * o.r10 + a.r22 * o.r20, a.r20 * o.r01 + a.r21 * o.r11 + a.r22 * o.r21, a.r20 * o.r02 + a.r21 * o.r12 + a.r22 * o.r22,
		);
	}
	point(v) {
		return new Vector3(this.r00 * v.x + this.r01 * v.y + this.r02 * v.z + this.x, this.r10 * v.x + this.r11 * v.y + this.r12 * v.z + this.y, this.r20 * v.x + this.r21 * v.y + this.r22 * v.z + this.z);
	}
	vector(v) {
		return new Vector3(this.r00 * v.x + this.r01 * v.y + this.r02 * v.z, this.r10 * v.x + this.r11 * v.y + this.r12 * v.z, this.r20 * v.x + this.r21 * v.y + this.r22 * v.z);
	}
	pointToLocal(v) { return this.vectorToLocal({ x: v.x - this.x, y: v.y - this.y, z: v.z - this.z }); }
	vectorToLocal(v) {
		return new Vector3(this.r00 * v.x + this.r10 * v.y + this.r20 * v.z, this.r01 * v.x + this.r11 * v.y + this.r21 * v.z, this.r02 * v.x + this.r12 * v.y + this.r22 * v.z);
	}
	inverse() {
		const p = this.vectorToLocal(this);
		return new CFrame(-p.x, -p.y, -p.z, this.r00, this.r10, this.r20, this.r01, this.r11, this.r21, this.r02, this.r12, this.r22);
	}
	components() { return [this.x, this.y, this.z, this.r00, this.r01, this.r02, this.r10, this.r11, this.r12, this.r20, this.r21, this.r22]; }
	toEulerXYZ() {
		const sy = Math.min(1, Math.max(-1, this.r02));
		if (Math.abs(sy) < 0.999999) return [Math.atan2(-this.r12, this.r22), Math.asin(sy), Math.atan2(-this.r01, this.r00)];
		return [Math.atan2(this.r21, this.r11), Math.asin(sy), 0];
	}
	toEulerYXZ() {
		const sx = Math.min(1, Math.max(-1, -this.r12));
		if (Math.abs(sx) < 0.999999) return [Math.asin(sx), Math.atan2(this.r02, this.r22), Math.atan2(this.r10, this.r11)];
		return [Math.asin(sx), Math.atan2(-this.r20, this.r00), 0];
	}
	toQuaternion() {
		const { r00, r01, r02, r10, r11, r12, r20, r21, r22 } = this;
		const trace = r00 + r11 + r22;
		if (trace > 0) {
			const s = Math.sqrt(trace + 1) * 2;
			return [(r21 - r12) / s, (r02 - r20) / s, (r10 - r01) / s, s / 4];
		}
		if (r00 > r11 && r00 > r22) {
			const s = Math.sqrt(1 + r00 - r11 - r22) * 2;
			return [s / 4, (r01 + r10) / s, (r02 + r20) / s, (r21 - r12) / s];
		}
		if (r11 > r22) {
			const s = Math.sqrt(1 + r11 - r00 - r22) * 2;
			return [(r01 + r10) / s, s / 4, (r12 + r21) / s, (r02 - r20) / s];
		}
		const s = Math.sqrt(1 + r22 - r00 - r11) * 2;
		return [(r02 + r20) / s, (r12 + r21) / s, s / 4, (r10 - r01) / s];
	}
	toAxisAngle() {
		let [x, y, z, w] = this.toQuaternion();
		if (w < 0) [x, y, z, w] = [-x, -y, -z, -w];
		const s = Math.hypot(x, y, z);
		if (s < 1e-7) return [new Vector3(1, 0, 0), 0];
		return [new Vector3(x / s, y / s, z / s), 2 * Math.atan2(s, w)];
	}
	lerp(o, t) {
		let a = this.toQuaternion();
		const b = o.toQuaternion();
		let dot = a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3];
		if (dot < 0) { a = a.map((v) => -v); dot = -dot; }
		let ka = 1 - t, kb = t;
		if (dot < 0.9999) {
			const theta = Math.acos(Math.min(1, dot));
			ka = Math.sin((1 - t) * theta) / Math.sin(theta);
			kb = Math.sin(t * theta) / Math.sin(theta);
		}
		const q = a.map((v, i) => v * ka + b[i] * kb);
		return CFrame.quaternion({ x: this.x + (o.x - this.x) * t, y: this.y + (o.y - this.y) * t, z: this.z + (o.z - this.z) * t }, ...q);
	}
	orthonormalize() {
		const x = this.right().unit();
		const upRaw = this.up();
		const y = upRaw.sub(x.scale(upRaw.dot(x))).unit();
		return CFrame.fromAxes(this, x, y, x.cross(y));
	}
	equals(o) { return this.components().every((v, i) => v === o.components()[i]); }
	luaIndex(key) {
		switch (key) {
			case "X": case "x": return this.x;
			case "Y": case "y": return this.y;
			case "Z": case "z": return this.z;
			case "Position": case "p": return this.position();
			case "Rotation": return this.withPosition(ZERO);
			case "LookVector": case "lookVector": return this.look();
			case "RightVector": case "rightVector": case "XVector": return this.right();
			case "UpVector": case "upVector": case "YVector": return this.up();
			case "ZVector": return this.back();
		}
		return CFrame.methods[key] ?? fail(`${key} is not a valid member of CFrame`);
	}
	luaMul(a, b) {
		if (a instanceof CFrame && b instanceof CFrame) return a.mul(b);
		if (a instanceof CFrame && b instanceof Vector3) return a.point(b);
		return fail(`attempt to perform arithmetic (mul) on ${luaTypeOf(a)} and ${luaTypeOf(b)}`);
	}
	luaAdd(a, b) {
		if (a instanceof CFrame && b instanceof Vector3) return a.withPosition({ x: a.x + b.x, y: a.y + b.y, z: a.z + b.z });
		return fail(`attempt to perform arithmetic (add) on ${luaTypeOf(a)} and ${luaTypeOf(b)}`);
	}
	luaSub(a, b) {
		if (a instanceof CFrame && b instanceof Vector3) return a.withPosition({ x: a.x - b.x, y: a.y - b.y, z: a.z - b.z });
		return fail(`attempt to perform arithmetic (sub) on ${luaTypeOf(a)} and ${luaTypeOf(b)}`);
	}
	luaEq(a, b) { return a instanceof CFrame && b instanceof CFrame && a.equals(b); }
	luaToString() { return this.components().map(num).join(", "); }
}
const ZERO = { x: 0, y: 0, z: 0 };
const UP = { x: 0, y: 1, z: 0 };
const rotX = (a) => new CFrame(0, 0, 0, 1, 0, 0, 0, Math.cos(a), -Math.sin(a), 0, Math.sin(a), Math.cos(a));
const rotY = (a) => new CFrame(0, 0, 0, Math.cos(a), 0, Math.sin(a), 0, 1, 0, -Math.sin(a), 0, Math.cos(a));
const rotZ = (a) => new CFrame(0, 0, 0, Math.cos(a), -Math.sin(a), 0, Math.sin(a), Math.cos(a), 0, 0, 0, 1);
const cfArg = (args, i, fn) => check(args[i], CFrame, i + 1, fn);
const mapRest = (args, Class, name, fn) => {
	const out = [];
	for (let i = 1; i < Math.max(2, args.length); i++) out.push(fn(check(args[i], Class, i + 1, name)));
	return out;
};
methods(CFrame, {
	Inverse: (c) => c.inverse(),
	Lerp: (c, args) => c.lerp(cfArg(args, 1, "Lerp"), checkNumber(args[2], 3, "Lerp")),
	Orthonormalize: (c) => c.orthonormalize(),
	ToWorldSpace: (c, args) => mapRest(args, CFrame, "ToWorldSpace", (o) => c.mul(o)),
	ToObjectSpace: (c, args) => mapRest(args, CFrame, "ToObjectSpace", (o) => c.inverse().mul(o)),
	PointToWorldSpace: (c, args) => mapRest(args, Vector3, "PointToWorldSpace", (v) => c.point(v)),
	PointToObjectSpace: (c, args) => mapRest(args, Vector3, "PointToObjectSpace", (v) => c.pointToLocal(v)),
	VectorToWorldSpace: (c, args) => mapRest(args, Vector3, "VectorToWorldSpace", (v) => c.vector(v)),
	VectorToObjectSpace: (c, args) => mapRest(args, Vector3, "VectorToObjectSpace", (v) => c.vectorToLocal(v)),
	GetComponents: (c) => c.components(),
	components: (c) => c.components(),
	ToEulerAngles: (c, args) => {
		const order = args[1]?.name ?? "XYZ";
		if (order === "XYZ") return c.toEulerXYZ();
		if (order === "YXZ") return c.toEulerYXZ();
		return fail(`simulator: ToEulerAngles order ${order} is not supported`);
	},
	ToEulerAnglesXYZ: (c) => c.toEulerXYZ(),
	ToEulerAnglesYXZ: (c) => c.toEulerYXZ(),
	ToOrientation: (c) => c.toEulerYXZ(),
	ToAxisAngle: (c) => c.toAxisAngle(),
	FuzzyEq: (c, args) => { const o = cfArg(args, 1, "FuzzyEq").components(); const e = args[2] ?? 1e-5; return c.components().every((v, i) => Math.abs(v - o[i]) <= e * (Math.abs(v) + 1)); },
	AngleBetween: (c, args) => c.inverse().mul(cfArg(args, 1, "AngleBetween")).toAxisAngle()[1],
});

// ---------------------------------------------------------------- UDim, UDim2, Rect, NumberRange

export class UDim extends Value {
	static typeName = "UDim";
	constructor(scale = 0, offset = 0) { super(); this.scale = f32(scale); this.offset = Math.trunc(offset); }
	static fields = { Scale: (u) => u.scale, Offset: (u) => u.offset };
	luaAdd(a, b) { return bin(a, b, UDim, "add") ?? new UDim(a.scale + b.scale, a.offset + b.offset); }
	luaSub(a, b) { return bin(a, b, UDim, "sub") ?? new UDim(a.scale - b.scale, a.offset - b.offset); }
	luaUnm() { return new UDim(-this.scale, -this.offset); }
	luaEq(a, b) { return a instanceof UDim && b instanceof UDim && a.scale === b.scale && a.offset === b.offset; }
	luaToString() { return `${num(this.scale)}, ${num(this.offset)}`; }
}
export class UDim2 extends Value {
	static typeName = "UDim2";
	constructor(xs = 0, xo = 0, ys = 0, yo = 0) { super(); this.X = new UDim(xs, xo); this.Y = new UDim(ys, yo); }
	luaIndex(key) {
		if (key === "X" || key === "Width") return this.X;
		if (key === "Y" || key === "Height") return this.Y;
		return UDim2.methods[key] ?? fail(`${key} is not a valid member of UDim2`);
	}
	luaAdd(a, b) { return bin(a, b, UDim2, "add") ?? new UDim2(a.X.scale + b.X.scale, a.X.offset + b.X.offset, a.Y.scale + b.Y.scale, a.Y.offset + b.Y.offset); }
	luaSub(a, b) { return bin(a, b, UDim2, "sub") ?? new UDim2(a.X.scale - b.X.scale, a.X.offset - b.X.offset, a.Y.scale - b.Y.scale, a.Y.offset - b.Y.offset); }
	luaUnm() { return new UDim2(-this.X.scale, -this.X.offset, -this.Y.scale, -this.Y.offset); }
	luaEq(a, b) { return a instanceof UDim2 && b instanceof UDim2 && a.X.luaEq(a.X, b.X) && a.Y.luaEq(a.Y, b.Y); }
	lerp(o, t) {
		const mix = (p, q) => p + (q - p) * t;
		return new UDim2(mix(this.X.scale, o.X.scale), Math.round(mix(this.X.offset, o.X.offset)), mix(this.Y.scale, o.Y.scale), Math.round(mix(this.Y.offset, o.Y.offset)));
	}
	luaToString() { return `{${this.X.luaToString()}}, {${this.Y.luaToString()}}`; }
}
methods(UDim2, { Lerp: (u, args) => u.lerp(check(args[1], UDim2, 2, "Lerp"), checkNumber(args[2], 3, "Lerp")) });
export class Rect extends Value {
	static typeName = "Rect";
	constructor(min = new Vector2(), max = new Vector2()) { super(); this.min = min; this.max = max; }
	static fields = { Min: (r) => r.min, Max: (r) => r.max, Width: (r) => r.max.x - r.min.x, Height: (r) => r.max.y - r.min.y };
	luaEq(a, b) { return a instanceof Rect && b instanceof Rect && a.luaToString() === b.luaToString(); }
	luaToString() { return `${this.min.luaToString()}, ${this.max.luaToString()}`; }
}
export class NumberRange extends Value {
	static typeName = "NumberRange";
	constructor(min, max = min) { super(); this.min = f32(min); this.max = f32(max); if (min > max) fail("NumberRange: invalid range"); }
	static fields = { Min: (r) => r.min, Max: (r) => r.max };
	luaEq(a, b) { return a instanceof NumberRange && b instanceof NumberRange && a.min === b.min && a.max === b.max; }
	luaToString() { return `${num(this.min)} ${num(this.max)}`; }
}
export class Ray extends Value {
	static typeName = "Ray";
	constructor(origin, direction) { super(); this.origin = origin; this.direction = direction; }
	static fields = { Origin: (r) => r.origin, Direction: (r) => r.direction, Unit: (r) => new Ray(r.origin, r.direction.unit()) };
	luaToString() { return `{${this.origin.luaToString()}}, {${this.direction.luaToString()}}`; }
}
methods(Ray, {
	ClosestPoint: (r, args) => { const d = r.direction.unit(); const t = Math.max(0, v3arg(args, 1, "ClosestPoint").sub(r.origin).dot(d)); return r.origin.add(d.scale(t)); },
	Distance: (r, args) => { const d = r.direction.unit(); const p = v3arg(args, 1, "Distance"); const t = Math.max(0, p.sub(r.origin).dot(d)); return p.sub(r.origin.add(d.scale(t))).magnitude(); },
});
export class Region3 extends Value {
	static typeName = "Region3";
	constructor(min, max) { super(); this.min = min; this.max = max; }
	static fields = { CFrame: (r) => CFrame.fromPosition(r.min.lerp(r.max, 0.5)), Size: (r) => r.max.sub(r.min) };
	luaToString() { return `${this.min.luaToString()}; ${this.max.luaToString()}`; }
}

// ---------------------------------------------------------------- Color

export class Color3 extends Value {
	static typeName = "Color3";
	constructor(r = 0, g = 0, b = 0) { super(); this.r = f32(r); this.g = f32(g); this.b = f32(b); }
	static fromHSV(h, s, v) {
		const i = Math.floor(h * 6), f = h * 6 - i, p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s);
		return new Color3(...[[v, t, p], [q, v, p], [p, v, t], [p, q, v], [t, p, v], [v, p, q]][((i % 6) + 6) % 6]);
	}
	static fields = { R: (c) => c.r, G: (c) => c.g, B: (c) => c.b, r: (c) => c.r, g: (c) => c.g, b: (c) => c.b };
	lerp(o, t) { return new Color3(this.r + (o.r - this.r) * t, this.g + (o.g - this.g) * t, this.b + (o.b - this.b) * t); }
	toHSV() {
		const max = Math.max(this.r, this.g, this.b), min = Math.min(this.r, this.g, this.b), d = max - min;
		if (d === 0) return [0, 0, max];
		const h = max === this.r ? ((this.g - this.b) / d + 6) % 6 : max === this.g ? (this.b - this.r) / d + 2 : (this.r - this.g) / d + 4;
		return [h / 6, d / max, max];
	}
	toHex() { return [this.r, this.g, this.b].map((v) => Math.round(Math.min(1, Math.max(0, v)) * 255).toString(16).padStart(2, "0")).join(""); }
	luaEq(a, b) { return a instanceof Color3 && b instanceof Color3 && a.r === b.r && a.g === b.g && a.b === b.b; }
	luaToString() { return `${num(this.r)}, ${num(this.g)}, ${num(this.b)}`; }
}
methods(Color3, {
	Lerp: (c, args) => c.lerp(check(args[1], Color3, 2, "Lerp"), checkNumber(args[2], 3, "Lerp")),
	ToHSV: (c) => c.toHSV(),
	ToHex: (c) => c.toHex(),
});
const BRICKS = { "Medium stone grey": [194, 163, 162, 165], White: [1, 242, 243, 243], Black: [26, 27, 42, 53], "Really black": [1003, 17, 17, 17], "Really red": [1004, 255, 0, 0], "Bright red": [21, 196, 40, 28], "Bright blue": [23, 13, 105, 172], "Bright yellow": [24, 245, 205, 48], "Bright green": [37, 75, 151, 75], "Institutional white": [1001, 248, 248, 248], "Dark stone grey": [199, 99, 95, 98], Cyan: [1019, 0, 255, 255], "Lime green": [1020, 0, 255, 0] };
export class BrickColor extends Value {
	static typeName = "BrickColor";
	constructor(name, number, color) { super(); this.name = name; this.number = number; this.color = color; }
	static named(name) {
		const key = name in BRICKS ? name : "Medium stone grey";
		const [number, r, g, b] = BRICKS[key];
		return new BrickColor(key, number, new Color3(r / 255, g / 255, b / 255));
	}
	static nearest(color) {
		let best, bestDistance = Infinity;
		for (const [name, [, r, g, b]] of Object.entries(BRICKS)) {
			const d = (color.r - r / 255) ** 2 + (color.g - g / 255) ** 2 + (color.b - b / 255) ** 2;
			if (d < bestDistance) [best, bestDistance] = [name, d];
		}
		return BrickColor.named(best);
	}
	static fields = { Name: (c) => c.name, Number: (c) => c.number, Color: (c) => c.color, r: (c) => c.color.r, g: (c) => c.color.g, b: (c) => c.color.b };
	luaEq(a, b) { return a instanceof BrickColor && b instanceof BrickColor && a.number === b.number; }
	luaToString() { return this.name; }
}

// ---------------------------------------------------------------- Sequences

export class NumberSequenceKeypoint extends Value {
	static typeName = "NumberSequenceKeypoint";
	constructor(time, value, envelope = 0) { super(); this.time = f32(time); this.value = f32(value); this.envelope = f32(envelope); }
	static fields = { Time: (k) => k.time, Value: (k) => k.value, Envelope: (k) => k.envelope };
	luaToString() { return `${num(this.time)} ${num(this.value)} ${num(this.envelope)}`; }
}
export class ColorSequenceKeypoint extends Value {
	static typeName = "ColorSequenceKeypoint";
	constructor(time, value) { super(); this.time = f32(time); this.value = value; }
	static fields = { Time: (k) => k.time, Value: (k) => k.value };
	luaToString() { return `${num(this.time)} ${this.value.luaToString()}`; }
}
function checkKeypoints(list, type) {
	if (list.length < 2) fail(`${type}: requires at least 2 keypoints`);
	if (list.length > 20) fail(`${type}: too many keypoints (${list.length}, the limit is 20)`);
	if (list[0].time !== 0) fail(`${type}: first keypoint must have a time of 0`);
	if (list.at(-1).time !== 1) fail(`${type}: last keypoint must have a time of 1`);
	for (let i = 1; i < list.length; i++) if (list[i].time < list[i - 1].time) fail(`${type}: keypoints must be ordered by time`);
}
class Sequence extends Value {
	static fields = { Keypoints: (s) => listToTable(s.keypoints) };
	luaEq(a, b) { return a.constructor === b?.constructor && a.luaToString() === b.luaToString(); }
	luaToString() { return this.keypoints.map((k) => k.luaToString()).join(" "); }
}
export class NumberSequence extends Sequence {
	static typeName = "NumberSequence";
	constructor(keypoints) { super(); checkKeypoints(keypoints, "NumberSequence"); this.keypoints = keypoints; }
	static constant(a, b = a) { return new NumberSequence([new NumberSequenceKeypoint(0, a), new NumberSequenceKeypoint(1, b)]); }
}
export class ColorSequence extends Sequence {
	static typeName = "ColorSequence";
	constructor(keypoints) { super(); checkKeypoints(keypoints, "ColorSequence"); this.keypoints = keypoints; }
	static constant(a, b = a) { return new ColorSequence([new ColorSequenceKeypoint(0, a), new ColorSequenceKeypoint(1, b)]); }
}

// ---------------------------------------------------------------- Others

export class TweenInfo extends Value {
	static typeName = "TweenInfo";
	constructor(time = 1, style = enumItem("EasingStyle", "Quad"), direction = enumItem("EasingDirection", "Out"), repeat = 0, reverses = false, delay = 0) {
		super();
		Object.assign(this, { time, style, direction, repeat, reverses, delay });
	}
	static fields = { Time: (t) => t.time, EasingStyle: (t) => t.style, EasingDirection: (t) => t.direction, RepeatCount: (t) => t.repeat, Reverses: (t) => t.reverses, DelayTime: (t) => t.delay };
	luaToString() { return `Time:${num(this.time)} DelayTime:${num(this.delay)} RepeatCount:${this.repeat} Reverses:${this.reverses} EasingDirection:${this.direction.name} EasingStyle:${this.style.name}`; }
}
export class PhysicalProperties extends Value {
	static typeName = "PhysicalProperties";
	constructor(density = 0.7, friction = 0.3, elasticity = 0.5, frictionWeight = 1, elasticityWeight = 1) { super(); Object.assign(this, { density, friction, elasticity, frictionWeight, elasticityWeight }); }
	static fields = { Density: (p) => p.density, Friction: (p) => p.friction, Elasticity: (p) => p.elasticity, FrictionWeight: (p) => p.frictionWeight, ElasticityWeight: (p) => p.elasticityWeight };
	luaToString() { return [this.density, this.friction, this.elasticity, this.frictionWeight, this.elasticityWeight].map(num).join(", "); }
}
export class Path2DControlPoint extends Value {
	static typeName = "Path2DControlPoint";
	constructor(position = new UDim2(), left = new UDim2(), right = new UDim2()) { super(); this.position = position; this.left = left; this.right = right; }
	static fields = { Position: (p) => p.position, LeftTangent: (p) => p.left, RightTangent: (p) => p.right };
	luaNewIndex(key, value) { // the only mutable one here besides the params types
		const field = { Position: "position", LeftTangent: "left", RightTangent: "right" }[key];
		if (!field) fail(`${key} is not a valid member of Path2DControlPoint`);
		this[field] = check(value, UDim2, 3, key);
	}
	luaToString() { return `${this.position.luaToString()}`; }
}
export class Font extends Value {
	static typeName = "Font";
	constructor(family, weight = enumItem("FontWeight", "Regular"), style = enumItem("FontStyle", "Normal")) { super(); this.family = family; this.weight = weight; this.style = style; }
	static fields = { Family: (f) => f.family, Weight: (f) => f.weight, Style: (f) => f.style, Bold: (f) => f.weight.value >= 600 };
	luaEq(a, b) { return a instanceof Font && b instanceof Font && a.luaToString() === b.luaToString(); }
	luaNewIndex(key, value) {
		if (key === "Weight") this.weight = value;
		else if (key === "Style") this.style = value;
		else if (key === "Family") this.family = value;
		else if (key === "Bold") this.weight = enumItem("FontWeight", value ? "Bold" : "Regular");
		else fail(`${key} is not a valid member of Font`);
	}
	luaToString() { return `Font { Family = ${this.family}, Weight = ${this.weight.name}, Style = ${this.style.name} }`; }
}
// The families that ship with the engine; anything else silently falls back in Roblox, so it is an error here.
export const FONT_FAMILIES = new Set(("AccanthisADFStd AmaticSC Arial Arimo Balthazar Bangers BuilderExtended BuilderMono BuilderSans ComicNeueAngular Creepster DenkOne Fondamento FredokaOne GothamSSm GrenzeGotisch Guru HighwayGothic Inconsolata IndieFlower JosefinSans Jura Kalam LegacyArial LegacyArimo LuckiestGuy Merriweather Michroma Montserrat NotoSansBR NotoSansMono NotoSansTC Nunito Oswald PatrickHand PermanentMarker PressStart2P Roboto RobotoCondensed RobotoMono RomanAntique Sarpanch SourceSansPro SpecialElite TitilliumWeb Ubuntu Zekton").split(" "));
export function checkFamily(family) {
	if (typeof family !== "string") argError(1, "new", "string", family);
	const match = /^rbxasset:\/\/fonts\/families\/(\w+)\.json$/.exec(family);
	if (match && !FONT_FAMILIES.has(match[1])) fail(`Font family ${family} does not exist in the engine`);
	if (!match && !/^rbxassetid:\/\/\d+$/.test(family)) fail(`Font family ${family} is not a valid font asset`);
	return family;
}
const ENUM_FONT = { Legacy: ["LegacyArial"], Arial: ["Arial"], ArialBold: ["Arial", "Bold"], SourceSans: ["SourceSansPro"], SourceSansBold: ["SourceSansPro", "Bold"], SourceSansLight: ["SourceSansPro", "Light"], SourceSansItalic: ["SourceSansPro", "Regular", "Italic"], SourceSansSemibold: ["SourceSansPro", "SemiBold"], Bodoni: ["AccanthisADFStd"], Garamond: ["Guru"], Cartoon: ["ComicNeueAngular"], Code: ["Inconsolata"], Highway: ["HighwayGothic"], SciFi: ["Zekton"], Arcade: ["PressStart2P"], Fantasy: ["Balthazar"], Antique: ["RomanAntique"], Gotham: ["GothamSSm"], GothamMedium: ["GothamSSm", "Medium"], GothamBold: ["GothamSSm", "Bold"], GothamBlack: ["GothamSSm", "Heavy"], BuilderSansMedium: ["BuilderSans", "Medium"], BuilderSansBold: ["BuilderSans", "Bold"], BuilderSansExtraBold: ["BuilderSans", "ExtraBold"], ArimoBold: ["Arimo", "Bold"] };
export function fontFromEnum(item) {
	const [family, weight = "Regular", style = "Normal"] = ENUM_FONT[item.name] ?? [item.name];
	return new Font(`rbxasset://fonts/families/${family}.json`, enumItem("FontWeight", weight), enumItem("FontStyle", style));
}

export class RaycastResult extends Value {
	static typeName = "RaycastResult";
	constructor(instance, position, normal, distance, material) { super(); Object.assign(this, { instance, position, normal, distance, material }); }
	static fields = { Instance: (r) => r.instance, Position: (r) => r.position, Normal: (r) => r.normal, Distance: (r) => r.distance, Material: (r) => r.material };
	luaToString() { return `RaycastResult{${this.instance?.name} @ ${this.position.luaToString()}; normal = ${this.normal.luaToString()}; material = ${this.material.name}}`; }
}

const PARAM_FIELDS = {
	FilterDescendantsInstances: ["filter", (v) => (v instanceof LuaTable ? tableToList(v) : fail("FilterDescendantsInstances must be a table")), (v) => listToTable(v)],
	FilterType: ["filterType", (v) => (v?.type?.name === "RaycastFilterType" ? v : fail("FilterType must be an Enum.RaycastFilterType"))],
	CollisionGroup: ["collisionGroup", (v) => (typeof v === "string" ? v : fail("CollisionGroup must be a string"))],
	RespectCanCollide: ["respectCanCollide", (v) => (typeof v === "boolean" ? v : fail("RespectCanCollide must be a boolean"))],
};
class Params extends Userdata {
	constructor() {
		super();
		this.filter = [];
		this.filterType = enumItem("RaycastFilterType", "Exclude");
		this.collisionGroup = "Default";
		this.respectCanCollide = false;
		this.filterSet = null; // cached by the physics module
	}
	get luaTypeName() { return this.constructor.typeName; }
	luaIndex(key) {
		const field = this.constructor.fields[key];
		if (field) return field[2] ? field[2](this[field[0]]) : this[field[0]];
		if (key === "AddToFilter") return addToFilter;
		return fail(`${key} is not a valid member of ${this.luaTypeName}`);
	}
	luaNewIndex(key, value) {
		const field = this.constructor.fields[key];
		if (!field) fail(`${key} is not a valid member of ${this.luaTypeName}`);
		this[field[0]] = field[1](value);
		this.filterSet = null;
	}
	luaToString() { return this.luaTypeName; }
}
const addToFilter = hostFn("AddToFilter", (args) => {
	args[0].filter.push(...(args[1] instanceof LuaTable ? tableToList(args[1]) : [args[1]]));
	args[0].filterSet = null;
	return [];
});
const bool = (v) => (typeof v === "boolean" ? v : fail("expected a boolean"));
export class RaycastParams extends Params {
	static typeName = "RaycastParams";
	static fields = { ...PARAM_FIELDS, IgnoreWater: ["ignoreWater", bool], BruteForceAllSlow: ["bruteForce", bool] };
	ignoreWater = false;
	bruteForce = false;
}
export class OverlapParams extends Params {
	static typeName = "OverlapParams";
	static fields = { ...PARAM_FIELDS, MaxParts: ["maxParts", (v) => checkNumber(v, 3, "MaxParts")], Tolerance: ["tolerance", (v) => checkNumber(v, 3, "Tolerance")], BruteForceAllSlow: ["bruteForce", bool] };
	maxParts = 0;
	tolerance = 0;
	bruteForce = false;
}

export class DateTime extends Value {
	static typeName = "DateTime";
	constructor(ms) { super(); this.ms = ms; }
	static fields = { UnixTimestamp: (d) => Math.floor(d.ms / 1000), UnixTimestampMillis: (d) => d.ms };
	luaToString() { return String(this.ms); }
	luaEq(a, b) { return a instanceof DateTime && b instanceof DateTime && a.ms === b.ms; }
}
const dateParts = (d) => ({ Year: d.getUTCFullYear(), Month: d.getUTCMonth() + 1, Day: d.getUTCDate(), Hour: d.getUTCHours(), Minute: d.getUTCMinutes(), Second: d.getUTCSeconds(), Millisecond: d.getUTCMilliseconds() });
const dateTable = (d) => { const t = new LuaTable(); for (const [k, v] of Object.entries(dateParts(new Date(d.ms)))) t.set(k, v); return t; };
const DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
const formatDate = (d, args) => {
	const p = dateParts(new Date(d.ms));
	const pad = (v, n = 2) => String(v).padStart(n, "0");
	const day = DAYS[new Date(d.ms).getUTCDay()];
	const month = MONTHS[p.Month - 1];
	const map = { YYYY: p.Year, YY: pad(p.Year % 100), MMMM: month, MMM: month.slice(0, 3), MM: pad(p.Month), M: p.Month, dddd: day, ddd: day.slice(0, 3), DD: pad(p.Day), D: p.Day, HH: pad(p.Hour), H: p.Hour, hh: pad(p.Hour % 12 || 12), h: p.Hour % 12 || 12, mm: pad(p.Minute), m: p.Minute, ss: pad(p.Second), s: p.Second, SSS: pad(p.Millisecond, 3), A: p.Hour < 12 ? "AM" : "PM" };
	return String(args[1]).replace(/YYYY|YY|MMMM|MMM|MM|M|dddd|ddd|DD|D|HH|H|hh|h|mm|m|ss|s|SSS|A/g, (t) => map[t]);
};
methods(DateTime, { ToUniversalTime: dateTable, ToLocalTime: dateTable, ToIsoDate: (d) => new Date(d.ms).toISOString().replace(/\.\d+Z/, "Z"), FormatUniversalTime: formatDate, FormatLocalTime: formatDate });

// A small fast generator (sfc32). Same seed, same sequence; the sequence is not Roblox's own.
export class RandomState {
	constructor(seed) {
		let h = (Math.trunc(seed) ^ 0x9e3779b9) >>> 0;
		const mix = () => { h = Math.imul(h ^ (h >>> 16), 0x85ebca6b) + 0x6d2b79f5; h ^= h >>> 13; return h >>> 0; };
		[this.a, this.b, this.c, this.d] = [mix(), mix(), mix(), 1];
		for (let i = 0; i < 12; i++) this.next();
	}
	next() {
		const t = (((this.a + this.b) | 0) + this.d) | 0;
		this.d = (this.d + 1) | 0;
		this.a = this.b ^ (this.b >>> 9);
		this.b = (this.c + (this.c << 3)) | 0;
		this.c = (this.c << 21) | (this.c >>> 11);
		this.c = (this.c + t) | 0;
		return (t >>> 0) / 4294967296;
	}
	integer(min, max) { return Math.floor(this.next() * (max - min + 1)) + min; }
}
export class Random extends Value {
	static typeName = "Random";
	constructor(state) { super(); this.state = state; }
	luaToString() { return "Random"; }
}
methods(Random, {
	NextNumber: (r, args) => {
		if (args.length < 2) return r.state.next();
		const min = checkNumber(args[1], 2, "NextNumber"), max = checkNumber(args[2], 3, "NextNumber");
		if (min > max) fail("invalid argument #3 to 'NextNumber' (interval is empty)");
		return min + r.state.next() * (max - min);
	},
	NextInteger: (r, args) => {
		const min = checkNumber(args[1], 2, "NextInteger"), max = checkNumber(args[2], 3, "NextInteger");
		if (min > max) fail("invalid argument #3 to 'NextInteger' (interval is empty)");
		return r.state.integer(Math.trunc(min), Math.trunc(max));
	},
	NextUnitVector: (r) => {
		const z = r.state.next() * 2 - 1, a = r.state.next() * Math.PI * 2, s = Math.sqrt(1 - z * z);
		return new Vector3(s * Math.cos(a), s * Math.sin(a), z);
	},
	Shuffle: (r, args) => {
		const table = args[1] instanceof LuaTable ? args[1] : argError(2, "Shuffle", "table", args[1]);
		for (let i = table.length(); i > 1; i--) {
			const j = r.state.integer(1, i), a = table.get(i);
			table.set(i, table.get(j));
			table.set(j, a);
		}
		return [];
	},
	Clone: (r) => { const s = Object.assign(Object.create(RandomState.prototype), r.state); return new Random(s); },
});

// ---------------------------------------------------------------- Constructors as Lua globals

const library = (entries) => {
	const table = new LuaTable();
	for (const [name, value] of Object.entries(entries)) table.set(name, typeof value === "function" ? hostFn(name, value) : value);
	return table;
};

// `now` returns Unix seconds; `freshSeed` seeds Random.new() without arguments.
export function datatypeGlobals({ now, freshSeed }) {
	const cfNew = (args) => {
		const n = args.length;
		if (n === 0) return new CFrame();
		if (args[0] instanceof Vector3) {
			if (n >= 2 && args[1] !== undefined) return CFrame.lookAt(args[0], v3arg(args, 1, "new"));
			return CFrame.fromPosition(args[0]);
		}
		const v = args.map((a, i) => checkNumber(a, i + 1, "new"));
		if (n === 3) return new CFrame(...v);
		if (n === 7) return CFrame.quaternion({ x: v[0], y: v[1], z: v[2] }, v[3], v[4], v[5], v[6]);
		if (n === 12) return new CFrame(...v);
		return fail(`Invalid number of arguments: ${n}`);
	};
	const angles = (fn, name) => (args) => fn(optNumber(args, 0, name), optNumber(args, 1, name), optNumber(args, 2, name));
	const v3 = (x, y, z) => new Vector3(x, y, z);
	const enumArg = (args, i, type, fn) => (args[i] === undefined ? undefined : args[i]?.type?.name === type ? args[i] : argError(i + 1, fn, `Enum.${type}`, args[i]));
	return {
		Enum,
		Vector3: library({
			new: (args) => new Vector3(optNumber(args, 0, "new"), optNumber(args, 1, "new"), optNumber(args, 2, "new")),
			zero: v3(0, 0, 0), one: v3(1, 1, 1), xAxis: v3(1, 0, 0), yAxis: v3(0, 1, 0), zAxis: v3(0, 0, 1),
			FromNormalId: (args) => v3(...{ Right: [1, 0, 0], Top: [0, 1, 0], Back: [0, 0, 1], Left: [-1, 0, 0], Bottom: [0, -1, 0], Front: [0, 0, -1] }[args[0].name]),
			FromAxis: (args) => v3(...{ X: [1, 0, 0], Y: [0, 1, 0], Z: [0, 0, 1] }[args[0].name]),
		}),
		Vector2: library({
			new: (args) => new Vector2(optNumber(args, 0, "new"), optNumber(args, 1, "new")),
			zero: new Vector2(0, 0), one: new Vector2(1, 1), xAxis: new Vector2(1, 0), yAxis: new Vector2(0, 1),
		}),
		CFrame: library({
			new: cfNew,
			identity: new CFrame(),
			lookAt: (args) => CFrame.lookAt(v3arg(args, 0, "lookAt"), v3arg(args, 1, "lookAt"), args[2] === undefined ? undefined : v3arg(args, 2, "lookAt")),
			lookAlong: (args) => CFrame.lookAlong(v3arg(args, 0, "lookAlong"), v3arg(args, 1, "lookAlong"), args[2] === undefined ? undefined : v3arg(args, 2, "lookAlong")),
			Angles: angles(CFrame.eulerXYZ, "Angles"),
			fromEulerAnglesXYZ: angles(CFrame.eulerXYZ, "fromEulerAnglesXYZ"),
			fromEulerAnglesYXZ: angles(CFrame.eulerYXZ, "fromEulerAnglesYXZ"),
			fromOrientation: angles(CFrame.eulerYXZ, "fromOrientation"),
			fromEulerAngles: (args) => CFrame.euler(optNumber(args, 0, "fromEulerAngles"), optNumber(args, 1, "fromEulerAngles"), optNumber(args, 2, "fromEulerAngles"), enumArg(args, 3, "RotationOrder", "fromEulerAngles")?.name ?? "XYZ"),
			fromAxisAngle: (args) => CFrame.axisAngle(v3arg(args, 0, "fromAxisAngle"), checkNumber(args[1], 2, "fromAxisAngle")),
			fromMatrix: (args) => {
				const x = v3arg(args, 1, "fromMatrix"), y = v3arg(args, 2, "fromMatrix");
				return CFrame.fromAxes(v3arg(args, 0, "fromMatrix"), x, y, args[3] === undefined ? x.cross(y).unit() : v3arg(args, 3, "fromMatrix"));
			},
			fromRotationBetweenVectors: (args) => {
				const a = v3arg(args, 0, "fromRotationBetweenVectors").unit(), b = v3arg(args, 1, "fromRotationBetweenVectors").unit();
				const axis = a.cross(b);
				if (axis.magnitude() < 1e-6) return a.dot(b) > 0 ? new CFrame() : CFrame.axisAngle(Math.abs(a.x) < 0.9 ? a.cross(v3(1, 0, 0)) : a.cross(v3(0, 1, 0)), Math.PI);
				return CFrame.axisAngle(axis, Math.atan2(axis.magnitude(), a.dot(b)));
			},
		}),
		UDim: library({ new: (args) => new UDim(optNumber(args, 0, "new"), optNumber(args, 1, "new")) }),
		UDim2: library({
			new: (args) => {
				if (args[0] instanceof UDim) return new UDim2(args[0].scale, args[0].offset, args[1]?.scale ?? 0, args[1]?.offset ?? 0);
				return new UDim2(optNumber(args, 0, "new"), optNumber(args, 1, "new"), optNumber(args, 2, "new"), optNumber(args, 3, "new"));
			},
			fromScale: (args) => new UDim2(optNumber(args, 0, "fromScale"), 0, optNumber(args, 1, "fromScale"), 0),
			fromOffset: (args) => new UDim2(0, optNumber(args, 0, "fromOffset"), 0, optNumber(args, 1, "fromOffset")),
		}),
		Color3: library({
			new: (args) => new Color3(optNumber(args, 0, "new"), optNumber(args, 1, "new"), optNumber(args, 2, "new")),
			fromRGB: (args) => new Color3(...[0, 1, 2].map((i) => Math.min(255, Math.max(0, Math.trunc(optNumber(args, i, "fromRGB")))) / 255)),
			fromHSV: (args) => Color3.fromHSV(...[0, 1, 2].map((i) => checkNumber(args[i], i + 1, "fromHSV"))),
			toHSV: (args) => check(args[0], Color3, 1, "toHSV").toHSV(),
			fromHex: (args) => {
				let hex = String(args[0]).replace(/^#/, "");
				if (hex.length === 3) hex = [...hex].map((c) => c + c).join("");
				if (!/^[0-9a-f]{6}$/i.test(hex)) fail("Unable to convert characters to hex value");
				return new Color3(...[0, 2, 4].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255));
			},
		}),
		ColorSequence: library({
			new: (args) => {
				if (args[0] instanceof LuaTable) return new ColorSequence(tableToList(args[0]).map((k) => check(k, ColorSequenceKeypoint, 1, "new")));
				return ColorSequence.constant(check(args[0], Color3, 1, "new"), args[1] === undefined ? undefined : check(args[1], Color3, 2, "new"));
			},
		}),
		ColorSequenceKeypoint: library({ new: (args) => new ColorSequenceKeypoint(checkNumber(args[0], 1, "new"), check(args[1], Color3, 2, "new")) }),
		NumberSequence: library({
			new: (args) => {
				if (args[0] instanceof LuaTable) return new NumberSequence(tableToList(args[0]).map((k) => check(k, NumberSequenceKeypoint, 1, "new")));
				return NumberSequence.constant(checkNumber(args[0], 1, "new"), args[1] === undefined ? undefined : checkNumber(args[1], 2, "new"));
			},
		}),
		NumberSequenceKeypoint: library({ new: (args) => new NumberSequenceKeypoint(checkNumber(args[0], 1, "new"), checkNumber(args[1], 2, "new"), args[2] === undefined ? 0 : checkNumber(args[2], 3, "new")) }),
		NumberRange: library({ new: (args) => new NumberRange(checkNumber(args[0], 1, "new"), args[1] === undefined ? undefined : checkNumber(args[1], 2, "new")) }),
		Rect: library({
			new: (args) => {
				if (args[0] instanceof Vector2) return new Rect(args[0], v2arg(args, 1, "new"));
				const n = [0, 1, 2, 3].map((i) => optNumber(args, i, "new"));
				return new Rect(new Vector2(n[0], n[1]), new Vector2(n[2], n[3]));
			},
		}),
		Ray: library({ new: (args) => new Ray(v3arg(args, 0, "new"), v3arg(args, 1, "new")) }),
		Region3: library({ new: (args) => new Region3(v3arg(args, 0, "new"), v3arg(args, 1, "new")) }),
		TweenInfo: library({
			new: (args) => new TweenInfo(
				args[0] === undefined ? undefined : checkNumber(args[0], 1, "new"), enumArg(args, 1, "EasingStyle", "new"), enumArg(args, 2, "EasingDirection", "new"),
				args[3] === undefined ? undefined : checkNumber(args[3], 4, "new"), args[4], args[5] === undefined ? undefined : checkNumber(args[5], 6, "new")),
		}),
		Random: library({ new: (args) => new Random(new RandomState(args[0] === undefined ? freshSeed() : checkNumber(args[0], 1, "new"))) }),
		DateTime: library({
			now: () => new DateTime(Math.floor(now() * 1000)),
			fromUnixTimestamp: (args) => new DateTime(checkNumber(args[0], 1, "fromUnixTimestamp") * 1000),
			fromUnixTimestampMillis: (args) => new DateTime(checkNumber(args[0], 1, "fromUnixTimestampMillis")),
			fromUniversalTime: (args) => new DateTime(Date.UTC(args[0] ?? 1970, (args[1] ?? 1) - 1, args[2] ?? 1, args[3] ?? 0, args[4] ?? 0, args[5] ?? 0, args[6] ?? 0)),
			fromLocalTime: (args) => new DateTime(Date.UTC(args[0] ?? 1970, (args[1] ?? 1) - 1, args[2] ?? 1, args[3] ?? 0, args[4] ?? 0, args[5] ?? 0, args[6] ?? 0)),
			fromIsoDate: (args) => { const ms = Date.parse(args[0]); return Number.isNaN(ms) ? undefined : new DateTime(ms); },
		}),
		Font: library({
			new: (args) => new Font(checkFamily(args[0]), enumArg(args, 1, "FontWeight", "new"), enumArg(args, 2, "FontStyle", "new")),
			fromEnum: (args) => fontFromEnum(enumArg(args, 0, "Font", "fromEnum")),
			fromName: (args) => new Font(checkFamily(`rbxasset://fonts/families/${args[0]}.json`), enumArg(args, 1, "FontWeight", "fromName"), enumArg(args, 2, "FontStyle", "fromName")),
			fromId: (args) => new Font(`rbxassetid://${checkNumber(args[0], 1, "fromId")}`, enumArg(args, 1, "FontWeight", "fromId"), enumArg(args, 2, "FontStyle", "fromId")),
		}),
		BrickColor: library({
			new: (args) => (args[0] instanceof Color3 ? BrickColor.nearest(args[0]) : BrickColor.named(typeof args[0] === "number" ? Object.keys(BRICKS).find((k) => BRICKS[k][0] === args[0]) ?? "" : String(args[0]))),
			random: () => BrickColor.named(Object.keys(BRICKS)[Math.abs(Math.trunc(freshSeed())) % Object.keys(BRICKS).length]),
			White: () => BrickColor.named("White"), Black: () => BrickColor.named("Black"), Red: () => BrickColor.named("Bright red"), Blue: () => BrickColor.named("Bright blue"), Green: () => BrickColor.named("Bright green"), Yellow: () => BrickColor.named("Bright yellow"), Gray: () => BrickColor.named("Medium stone grey"),
		}),
		Path2DControlPoint: library({ new: (args) => new Path2DControlPoint(...[0, 1, 2].map((i) => (args[i] === undefined ? undefined : check(args[i], UDim2, i + 1, "new")))) }),
		PhysicalProperties: library({ new: (args) => (typeof args[0] === "number" ? new PhysicalProperties(...args) : new PhysicalProperties()) }),
		RaycastParams: library({ new: () => new RaycastParams() }),
		OverlapParams: library({ new: () => new OverlapParams() }),
	};
}
