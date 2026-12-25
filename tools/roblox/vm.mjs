// The only file that knows how the Luau VM is laid out.
import { LuaFunction, LuaBuffer, Thread, typeOf, tostring, closeThread, toLuaError } from "../luau/runtime.mjs";
import { createVM } from "../luau/index.mjs";
export { Userdata, LuaTable, LuaFunction, LuaBuffer, LuaError, hostFn, YIELD, throwError as fail, typeOf as luaTypeOf, tostring as luaToString } from "../luau/runtime.mjs";

export const isFunction = (value) => value instanceof LuaFunction;
export const isThread = (value) => value instanceof Thread;
export const isBuffer = (value) => value instanceof LuaBuffer;
export const createThread = (vm, fn) => new Thread(vm, fn);
export const close = (thread) => { if (thread.status === "suspended") closeThread(thread); };
export const errorText = (error) => (error?.value !== undefined ? (typeof error.value === "string" ? error.value : tostring(error.value)) : String(error?.message ?? error));
export const toError = toLuaError;
export function raiseOnResume(thread, error) {
	const { gen } = thread;
	if (thread.status !== "suspended" || !gen) return false;
	thread.gen = { next: () => { thread.gen = gen; return gen.throw(error); }, return: () => gen.return() };
	return true;
}
export { typeOf, createVM };
