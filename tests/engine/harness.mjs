// Runs a Luau snippet in a fresh simulated client and returns its values as JS.
import { createWorld, encode } from "../../tools/roblox/index.mjs";

export function lua(source, { world = createWorld({ start: false }), machine } = {}) {
	if (!machine) {
		world.startServer({ run: false });
		world.join({ name: "Tester", run: false });
		machine = world.clients[0];
	}
	let result, error;
	machine.scheduler.runThen(machine.vm.compile(source, "snippet"), [], (values) => { result = values; }, (e) => { error = e; });
	for (let i = 0; i < 3600 && !result && !error; i++) world.step(1 / 60);
	if (error) throw error;
	if (!result) throw new Error("the snippet never finished");
	if (world.errors.length) throw new Error(`${world.errors[0].message}\n${world.errors[0].traceback}`);
	return result.map((v) => encode(v, machine));
}
export const near = (a, b, e = 1e-4, what = "") => { if (!(Math.abs(a - b) <= e)) throw new Error(`${what} expected ${b}, got ${a}`); };
export const equal = (a, b, what = "") => { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${what} expected ${JSON.stringify(b)}, got ${JSON.stringify(a)}`); };
export function raises(source, text) {
	try { lua(source); } catch (error) {
		if (String(error.message).includes(text)) return;
		throw new Error(`expected an error with "${text}", got "${error.message}"`);
	}
	throw new Error(`expected an error with "${text}": ${source}`);
}
