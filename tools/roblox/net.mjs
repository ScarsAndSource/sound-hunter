// What survives a trip through a remote. Lua values become plain JS data (also what `world.traffic` records), then Lua again.
// Plain data: undefined, boolean, number, string, array, object, Uint8Array for buffers, NetRef for instances, and the immutable datatypes.
import { LuaTable, LuaBuffer, Userdata, fail, luaTypeOf } from "./vm.mjs";
import { Instance } from "./instance.mjs";
import { Vector3, Vector2, CFrame, Color3, EnumItem, listToTable } from "./datatypes.mjs";

export class NetRef { constructor(id, path, className) { this.id = id; this.path = path; this.className = className; } }

export function encode(value, machine, seen = []) {
	if (value === undefined || typeof value !== "object" && typeof value !== "function") return value;
	if (value instanceof LuaTable) {
		if (seen.includes(value)) fail("tables cannot be cyclic");
		seen = [...seen, value];
		const n = value.length();
		if (n > 0) {
			const out = [];
			for (let i = 1; i <= n; i++) {
				const item = value.get(i);
				if (item === undefined) { machine.engineWarn("net", `array with a hole at [${i}] sent through a remote; the rest is lost`); break; }
				out.push(encode(item, machine, seen));
			}
			for (const [k] of value.entries()) if (typeof k !== "number") { machine.engineWarn("net", `mixed table sent through a remote; key "${String(k)}" is lost`); break; }
			return out;
		}
		const out = {};
		for (const [k, v] of value.entries()) {
			if (typeof k !== "string") machine.engineWarn("net", `${luaTypeOf(k)} key sent through a remote arrives as a string`);
			const item = encode(v, machine, seen);
			if (item !== undefined) out[typeof k === "string" ? k : typeof k === "number" ? String(k) : k instanceof Userdata ? k.luaToString() : String(k)] = item;
		}
		return out;
	}
	if (value instanceof LuaBuffer) return value.bytes.slice();
	if (value instanceof Instance) return value.remoteId === undefined ? undefined : new NetRef(value.remoteId, value.fullName(), value.className);
	if (value instanceof Userdata && !/^RBXScript/.test(value.luaTypeName)) return value;
	return undefined; // functions, threads, signals
}

export function decode(value, machine) {
	if (value === null || value === undefined || typeof value === "function") return undefined;
	if (typeof value !== "object") return value;
	if (Array.isArray(value)) return listToTable(value.map((v) => decode(v, machine)));
	if (value instanceof Uint8Array) return new LuaBuffer(value.slice());
	if (value instanceof NetRef) return machine.byRemoteId.get(value.id);
	if (value instanceof Userdata) return value;
	const table = new LuaTable();
	for (const [k, v] of Object.entries(value)) table.set(k, decode(v, machine));
	return table;
}

export function sizeOf(value) {
	if (value === undefined || value === null) return 1;
	switch (typeof value) {
		case "boolean": return 1;
		case "number": return 9;
		case "string": return 2 + Buffer.byteLength(value);
	}
	if (value instanceof Uint8Array) return 3 + value.length;
	if (Array.isArray(value)) return value.reduce((sum, v) => sum + sizeOf(v), 3);
	if (value instanceof Vector3) return 13;
	if (value instanceof Vector2) return 9;
	if (value instanceof Color3) return 13;
	if (value instanceof CFrame) return 20;
	if (value instanceof EnumItem) return 5;
	if (value instanceof NetRef) return 5;
	if (value instanceof Userdata) return 17;
	return Object.entries(value).reduce((sum, [k, v]) => sum + 2 + k.length + sizeOf(v), 3);
}
