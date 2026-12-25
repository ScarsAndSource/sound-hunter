// RBXScriptSignal and RBXScriptConnection.
import { Userdata, hostFn, fail, YIELD, isFunction } from "./vm.mjs";

export class Connection extends Userdata {
	constructor(signal, handler, once) { super(); this.signal = signal; this.handler = handler; this.once = once; this.connected = true; }
	get luaTypeName() { return "RBXScriptConnection"; }
	luaIndex(key) {
		if (key === "Connected") return this.connected;
		if (key === "Disconnect") return disconnect;
		return fail(`${key} is not a valid member of RBXScriptConnection`);
	}
	luaNewIndex(key) { fail(`${key} cannot be assigned to`); }
	disconnect() {
		if (!this.connected) return;
		this.connected = false;
		const list = this.signal.connections;
		const at = list.indexOf(this);
		if (at >= 0) this.signal.connections = list.filter((c) => c !== this); // a copy, so firing can keep iterating the old list
	}
	luaToString() { return "Connection"; }
}
const disconnect = hostFn("Disconnect", (args) => { args[0].disconnect(); return []; });

export class Signal extends Userdata {
	constructor(machine, name, { queueUntilConnected = false } = {}) {
		super();
		this.machine = machine;
		this.name = name;
		this.connections = [];
		this.waiting = [];
		this.queue = queueUntilConnected ? [] : null;
	}
	get luaTypeName() { return "RBXScriptSignal"; }
	luaIndex(key) {
		switch (key) {
			case "Connect": case "ConnectParallel": case "connect": return connect;
			case "Once": return once;
			case "Wait": case "wait": return wait;
		}
		return fail(`${key} is not a valid member of RBXScriptSignal`);
	}
	luaNewIndex(key) { fail(`${key} cannot be assigned to`); }
	luaToString() { return `Signal ${this.name}`; }

	connect(handler, isOnce = false) {
		const connection = new Connection(this, handler, isOnce);
		this.connections = [...this.connections, connection];
		if (this.queue?.length) {
			const queued = this.queue.splice(0);
			this.machine.scheduler.deferHost(() => { for (const args of queued) this.fire(args); });
		}
		return connection;
	}
	get used() { return this.connections.length > 0 || this.waiting.length > 0; }
	fire(args = []) {
		if (this.queue && !this.used) {
			this.queue.push(args);
			return;
		}
		if (this.machine.deferred) this.machine.scheduler.deferHost(() => this.dispatch(args));
		else this.dispatch(args);
	}
	dispatch(args) {
		for (const connection of this.connections) {
			if (!connection.connected) continue;
			if (connection.once) connection.disconnect();
			if (typeof connection.handler === "function") connection.handler(...args);
			else this.machine.scheduler.spawn(connection.handler, args.slice());
		}
		if (this.waiting.length) for (const thread of this.waiting.splice(0)) this.machine.scheduler.resume(thread, args.slice());
	}
	clear() { for (const connection of [...this.connections]) connection.disconnect(); }
}
const self = (args, name) => (args[0] instanceof Signal ? args[0] : fail(`Expected ':' not '.' calling member function ${name}`));
const handlerOf = (args, name) => (isFunction(args[1]) ? args[1] : fail(`Attempt to connect failed: Passed value is not a function (${name})`));
const connect = hostFn("Connect", (args) => self(args, "Connect").connect(handlerOf(args, "Connect")));
const once = hostFn("Once", (args) => self(args, "Once").connect(handlerOf(args, "Once"), true));
const wait = hostFn("Wait", (args, vm, thread) => { self(args, "Wait").waiting.push(thread); return YIELD; });
