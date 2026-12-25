// The simulated game: one server, any number of clients, one clock, and the wire between them.
import { join, resolve, dirname, relative } from "node:path";
import { fileURLToPath } from "node:url";
import { loadProject } from "../rbxlx/project.mjs";
import { LuaTable, hostFn, fail, YIELD, LuaError, isFunction } from "./vm.mjs";
import { CLASSES, memberOf } from "./api.mjs";
import { RandomState, Vector3, Color3, enumItem } from "./datatypes.mjs";
import { Instance, behave, coerce } from "./instance.mjs";
import { Machine } from "./machine.mjs";
import { encode, decode, sizeOf } from "./net.mjs";

export const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const REPLICATED = ["Workspace", "ReplicatedStorage", "ReplicatedFirst", "Lighting", "StarterGui", "StarterPack", "StarterPlayer", "SoundService"];
const UNRELIABLE_LIMIT = 1000;
let project = null;
const loadSource = (fresh) => (project = fresh || !project ? loadProject(join(ROOT, "default.project.json")) : project);

export class World {
	constructor({ seed = 1, latency = 0.04, loss = 0, deferred = false, studio = false, unix = 1766620800, record = true, echo = false, log = null, project: tree, strictReplication = true } = {}) {
		Object.assign(this, { seed, latency, loss, deferred, studio, record, strictReplication });
		this.time = 0;
		this.startUnix = unix;
		this.random = new RandomState(seed);
		this.lossRandom = new RandomState(seed + 77);
		this.errors = []; // { time, machine, message, traceback }
		this.log = []; // { time, machine, level: print|warn|error|engine, text, kind }
		this.traffic = []; // { time, from, to, remote, args, bytes }
		this.dropped = [];
		this.leaks = []; // changes the server made to replicated instances after a client had joined
		this.echo = echo;
		this.onLog = log;
		this.clients = [];
		this.names = new Map();
		this.friends = new Map();
		this.badges = [];
		this.memory = new Map();
		this.data = { stores: new Map(), failNext: 0, failures: 0, delay: 0.05, calls: [], budget: 100 };
		this.market = { prompts: [], passes: new Set() };
		this.nextUserId = 1001;
		this.source = tree ?? loadSource();
	}
	unix() { return this.startUnix + this.time; }
	write(machine, level, text, kind) {
		const entry = { time: this.time, machine: machine.name, level, text, kind };
		this.log.push(entry);
		this.onLog?.(entry);
		if (this.echo) console.log(`[${this.time.toFixed(2)} ${machine.name} ${level}] ${text}`);
	}

	// ------------------------------------------------ building DataModels
	load(machine, { only } = {}) {
		for (const node of this.source.root.children) {
			if (only && !only.includes(node.name)) continue;
			this.fill(machine, machine.service(node.className), node);
		}
	}
	fill(machine, inst, node) {
		for (const [name, value] of Object.entries(node.properties)) {
			if (name === "Source") { inst.source = value; inst.chunk = relative(ROOT, node.file).replaceAll("\\", "/"); continue; }
			const member = memberOf(node.className, name);
			if (!member) throw new Error(`default.project.json: ${name} is not a property of ${node.className}`);
			const converted = member.type === "c3" ? new Color3(...value) : member.type === "v3" ? new Vector3(...value) : value;
			inst.p[name] = coerce(member, converted, inst);
		}
		for (const child of node.children) {
			let made = inst.findChild(child.name);
			if (!made) { made = new Instance(machine, child.className); made.name = child.name; this.fill(machine, made, child); made.attach(inst); } else this.fill(machine, made, child);
		}
	}
	moduleByPath(machine, path) {
		const search = (node) => { for (const child of node.children) { if (child.chunk && child.chunk.replace(/(\/init)?\.luau$/, "") === path) return child; const found = search(child); if (found) return found; } return undefined; };
		return search(machine.game);
	}
	startServer({ run = true } = {}) {
		this.server = new Machine(this, "server", "server");
		this.load(this.server);
		if (run) for (const script of this.server.service("ServerScriptService").allDescendants()) if (script.className === "Script") this.server.runScript(script);
		return this.server;
	}

	// ------------------------------------------------ clients
	/*
		A full client has its own DataModel and runs the real client scripts. { scripted: true } gives a bare socket:
		client.fire(remote, ...plainData), client.on(remote, fn), client.received.
	*/
	join({ name = `Player${this.clients.length + 1}`, userId = this.nextUserId++, scripted = false, run = true, ...options } = {}) {
		const { server } = this;
		this.names.set(userId, name);
		const player = new Instance(server, "Player");
		player.name = name;
		Object.assign(player.p, { UserId: userId, DisplayName: name });
		const gui = new Instance(server, "PlayerGui");
		gui.attach(player);
		this.tagReplicated();
		player.remoteId = player.id;
		server.byRemoteId.set(player.id, player);
		const client = scripted ? new ScriptedClient(this, name) : new Machine(this, "client", name, options);
		Object.assign(client, { player, userId, connected: true });
		if (!scripted) { client.fire = (remote, ...args) => fireFrom(client, remote, args); client.on = () => { throw new Error("use the client's own scripts, or join({ scripted: true })"); }; }
		if (!scripted) this.replicate(client);
		this.clients.push(client);
		player.attach(server.service("Players"));
		for (const other of this.clients) if (other !== client && !other.scripted) this.mirrorPlayer(other, player);
		server.service("Players").fireEvent("PlayerAdded", player);
		server.scheduler.flushDeferred();
		if (!scripted && run) this.startClient(client);
		return client;
	}
	tagReplicated() {
		const { server } = this;
		for (const name of REPLICATED) {
			const service = server.service(name);
			for (const inst of [service, ...service.allDescendants()]) if (inst.remoteId === undefined) { inst.remoteId = inst.id; server.byRemoteId.set(inst.id, inst); }
		}
	}
	mirrorPlayer(client, player) {
		const copy = new Instance(client, "Player");
		copy.name = player.name;
		Object.assign(copy.p, player.p);
		copy.remoteId = player.id;
		client.byRemoteId.set(player.id, copy);
		copy.attach(client.service("Players"));
		client.service("Players").fireEvent("PlayerAdded", copy);
		return copy;
	}
	replicate(client) {
		const { server } = this;
		const link = (from, to) => { to.remoteId = from.remoteId; client.byRemoteId.set(from.remoteId, to); };
		for (const name of REPLICATED) {
			const from = server.service(name), to = client.service(name);
			link(from, to);
			for (const key of Object.keys(from.p)) if (key !== "CurrentCamera") to.p[key] = from.p[key];
			for (const child of from.children) {
				if (child.className === "Camera" || child.className === "Terrain") continue;
				const existing = child.className.startsWith("Starter") ? to.findChild(child.name) : undefined;
				const map = new Map();
				if (existing) { link(child, existing); for (const inner of child.children) inner.clone(client, map, true).attach(existing); } else child.clone(client, map).attach(to);
				for (const [a, b] of map) link(a, b);
			}
		}
		for (const player of server.service("Players").children) this.mirrorPlayer(client, player);
		const me = this.mirrorPlayer(client, client.player);
		client.localPlayer = me;
		new Instance(client, "PlayerGui").attach(me);
		const scripts = new Instance(client, "PlayerScripts");
		scripts.attach(me);
		const module = new Instance(client, "ModuleScript");
		module.name = "PlayerModule";
		module.hostModule = playerModule;
		module.attach(scripts);
		for (const child of client.service("StarterPlayer").findChild("StarterPlayerScripts").children) child.clone().attach(scripts);
	}
	startClient(client) {
		for (const script of [...client.service("ReplicatedFirst").allDescendants(), ...client.localPlayer.findChild("PlayerScripts").allDescendants()]) if (script.className === "LocalScript") client.runScript(script);
	}
	leave(client) {
		if (!client.connected) return;
		client.connected = false;
		const { server } = this;
		this.clients = this.clients.filter((c) => c !== client);
		server.service("Players").fireEvent("PlayerRemoving", client.player);
		server.scheduler.flushDeferred();
		for (const other of this.clients) if (!other.scripted) {
			const copy = other.byRemoteId.get(client.player.id);
			if (copy) { other.service("Players").fireEvent("PlayerRemoving", copy); copy.destroy(); }
		}
		client.player.destroy();
	}
	kick(userId, message) { const client = this.clients.find((c) => c.userId === userId); if (client) { client.kicked = message; this.leave(client); } }
	// Removes everyone and waits for BindToClose, at most 30 simulated seconds.
	shutdown() {
		for (const client of [...this.clients]) this.leave(client);
		let open = 0;
		for (const fn of this.server.closeHandlers) { open++; this.server.scheduler.runThen(fn, [enumItem("CloseReason", "ServerEmpty")], () => open--, (error) => { open--; this.server.reportError(error); }); }
		const end = this.time + 30;
		while (open > 0 && this.time < end) this.step(1 / 60);
		return open === 0;
	}

	// ------------------------------------------------ time
	step(dt = 1 / 60) {
		this.time += dt;
		this.server?.frame(dt);
		for (const client of [...this.clients]) client.frame(dt);
	}
	run(seconds, dt = 1 / 60) { const end = this.time + seconds - 1e-9; while (this.time < end) this.step(dt); }
	runUntil(test, { timeout = 60, dt = 1 / 60, what = "condition" } = {}) {
		const end = this.time + timeout;
		for (;;) {
			const value = test();
			if (value) return value;
			if (this.time >= end) throw new Error(`timed out after ${timeout} simulated seconds waiting for ${what}`);
			this.step(dt);
		}
	}

	// ------------------------------------------------ wire
	post(from, to, remote, args, reliable) {
		const bytes = args.reduce((sum, a) => sum + sizeOf(a), 0);
		const message = { time: this.time, from: from.name, to: to.name, remote: remote.name, args, bytes };
		if (this.record) this.traffic.push(message);
		if (!reliable && bytes > UNRELIABLE_LIMIT) {
			(from.engineWarn ? from : this.server).engineWarn("unreliable", `UnreliableRemoteEvent ${remote.name} dropped: ${bytes} bytes is over the ${UNRELIABLE_LIMIT} byte limit`);
			this.dropped.push(message);
			return;
		}
		if (!reliable && this.lossRandom.next() < this.loss) { this.dropped.push(message); return; }
		to.inbox.push({
			at: this.time + this.latency,
			deliver: () => {
				if (to.scripted) { to.receive(remote.name, args); return; }
				const target = to.byRemoteId.get(remote.remoteId);
				if (!target || target.destroyed) return;
				const values = args.map((a) => decode(a, to));
				if (to.kind === "client") target.signal("OnClientEvent").fire(values);
				else if (from.player && !from.player.destroyed) target.signal("OnServerEvent").fire([from.player, ...values]);
			},
		});
	}
	// Records a server edit that Roblox would send to every client by itself.
	replicationCheck(machine, inst, container, what) {
		if (machine !== this.server || !this.strictReplication || !this.clients.length || !container) return;
		let top = container;
		while (top.parent && top.parent !== machine.game) top = top.parent;
		if (!REPLICATED.includes(top.className)) return;
		this.leaks.push({ time: this.time, path: inst.fullName(), what });
		machine.engineWarn("replication", `the server changed ${what} of ${inst.fullName()} after clients joined; that replicates to everybody`);
	}
}

function playerModule(machine) {
	const controls = LuaTable.from({
		GetMoveVector: hostFn("GetMoveVector", () => {
			if (machine.controlsDisabled) return new Vector3();
			if (machine.moveVector) return machine.moveVector;
			const { down, sticks } = machine.input, has = (k) => (down.has(k) ? 1 : 0), stick = sticks.Thumbstick1;
			const v = stick && Math.hypot(stick.x, stick.y) > 0.2 ? new Vector3(stick.x, 0, -stick.y) : new Vector3(has("D") - has("A"), 0, has("S") - has("W"));
			return v.magnitude() > 1 ? v.unit() : v;
		}),
		Enable: hostFn("Enable", (args) => { machine.controlsDisabled = args[1] === false; return []; }),
		Disable: hostFn("Disable", () => { machine.controlsDisabled = true; return []; }),
	});
	return LuaTable.from({ GetControls: hostFn("GetControls", () => controls), GetCameras: hostFn("GetCameras", () => new LuaTable()) });
}

export class ScriptedClient {
	constructor(world, name) { Object.assign(this, { world, name, scripted: true, inbox: [], handlers: new Map(), received: [], keep: false }); }
	on(remote, fn) { const list = this.handlers.get(remote) ?? []; list.push(fn); this.handlers.set(remote, list); return this; }
	receive(remote, args) { if (this.keep) this.received.push({ time: this.world.time, remote, args }); for (const fn of this.handlers.get(remote) ?? []) fn(...args); }
	// Sends plain JS data: arrays, objects, numbers, Vector3...
	fire(remote, ...args) { fireFrom(this, remote, args); }
	invoke(remote, ...args) {
		return new Promise((done, failed) => invokeServer(this, findRemote(this.world, remote), args, (values) => done(values[0]), failed));
	}
	frame() { while (this.inbox.length && this.inbox[0].at <= this.world.time + 1e-9) this.inbox.shift().deliver(); }
}
const findRemote = (world, name) => { for (const d of world.server.service("ReplicatedStorage").descendants()) if (d.name === name && /Remote/.test(d.className)) return d; throw new Error(`no remote named ${name}`); };
function fireFrom(client, name, args) {
	if (!client.connected) return;
	const remote = findRemote(client.world, name);
	client.world.post(client, client.world.server, remote, args, remote.className === "RemoteEvent");
}
function invokeServer(client, remote, args, done, failed) {
	const { world } = client, { server } = world;
	if (world.record) world.traffic.push({ time: world.time, from: client.name, to: "server", remote: remote.name, args, bytes: args.reduce((sum, a) => sum + sizeOf(a), 0) });
	server.inbox.push({
		at: world.time + world.latency,
		deliver: () => {
			const target = server.byRemoteId.get(remote.remoteId);
			const reply = (fn) => client.inbox.push({ at: world.time + world.latency, deliver: fn });
			const run = () => server.scheduler.runThen(target.callbacks.OnServerInvoke, [client.player, ...args.map((a) => decode(a, server))], (values) => {
				const sent = values.map((v) => encode(v, server));
				if (world.record) world.traffic.push({ time: world.time, from: "server", to: client.name, remote: remote.name, args: sent, bytes: sent.reduce((sum, a) => sum + sizeOf(a), 0) });
				reply(() => done(sent));
			}, (error) => { server.reportError(error); reply(() => failed(error)); });
			if (target.callbacks?.OnServerInvoke) run(); else (target.pendingInvokes ??= []).push(run);
		},
	});
}

const onServer = (r, what) => { if (r.machine.kind === "client") fail(`${what} can only be called from the server`); };
const onClient = (r, what) => { if (r.machine.kind === "server") fail(`${what} can only be called from the client`); };
const recipient = (r, player, what) => {
	if (!(player instanceof Instance) || player.className !== "Player") fail(`${what}: player argument must be a Player object`);
	return r.machine.world.clients.find((c) => c.player === player);
};
for (const className of ["RemoteEvent", "UnreliableRemoteEvent"]) {
	const reliable = className === "RemoteEvent";
	behave(className, {
		methods: {
			FireClient: (r, [player, ...args]) => {
				onServer(r, "FireClient");
				const client = recipient(r, player, "FireClient");
				if (client) r.machine.world.post(r.machine, client, r, args.map((a) => encode(a, r.machine)), reliable);
				return [];
			},
			FireAllClients: (r, args) => {
				onServer(r, "FireAllClients");
				const sent = args.map((a) => encode(a, r.machine));
				for (const client of r.machine.world.clients) r.machine.world.post(r.machine, client, r, sent, reliable);
				return [];
			},
			FireServer: (r, args) => {
				onClient(r, "FireServer");
				const { world } = r.machine;
				if (world.server && r.machine.connected) world.post(r.machine, world.server, r, args.map((a) => encode(a, r.machine)), reliable);
				return [];
			},
		},
	});
}
behave("RemoteFunction", {
	changed: { OnServerInvoke: (r, fn) => { if (isFunction(fn)) for (const run of (r.pendingInvokes ?? []).splice(0)) run(); } },
	methods: {
		InvokeServer: (r, args, thread) => {
			onClient(r, "InvokeServer");
			const client = r.machine;
			if (!client.world.server) fail("simulator: no server to invoke");
			invokeServer(client, r, args.map((a) => encode(a, client)), (values) => client.scheduler.resume(thread, values.map((v) => decode(v, client))), (error) => client.failThread(thread, error));
			return YIELD;
		},
		InvokeClient: () => fail("simulator: InvokeClient is not supported (and never safe: a client can stall it forever)"),
	},
});

// ------------------------------------------------ entry points

export function createWorld({ clients = 0, start = true, ...options } = {}) {
	const world = new World(options);
	if (start) world.startServer();
	const list = Array.isArray(clients) ? clients : Array.from({ length: clients }, () => ({}));
	for (const client of list) world.join(client);
	return world;
}

/*
	Globals for a unit test in `vm`: one machine that is server and client at once, with every source folder in place,
	a LocalPlayer and its PlayerGui. No scripts run by themselves. `run` drives virtual time until the function ends.
*/
export function createTestGlobals(vm, options = {}) {
	const world = new World({ strictReplication: false, studio: true, ...options });
	const machine = new Machine(world, "test", "test", { vm, ...options });
	world.server = machine;
	world.load(machine);
	const player = new Instance(machine, "Player");
	player.name = "Tester";
	Object.assign(player.p, { UserId: 1, DisplayName: "Tester" });
	world.names.set(1, "Tester");
	machine.localPlayer = machine.player = player;
	new Instance(machine, "PlayerGui").attach(player);
	const scripts = new Instance(machine, "PlayerScripts");
	scripts.attach(player);
	player.attach(machine.service("Players"));
	const module = new Instance(machine, "ModuleScript");
	module.name = "PlayerModule";
	module.hostModule = playerModule;
	module.attach(scripts);
	const globals = {};
	for (const [k, v] of vm.globals.entries()) if (typeof k === "string") globals[k] = v;
	return {
		world, machine, globals,
		run(fn, args = []) {
			let result, error;
			machine.scheduler.runThen(fn, args, (values) => { result = values; }, (e) => { error = e; });
			machine.scheduler.flushDeferred();
			const end = world.time + (options.timeout ?? 600);
			while (!result && !error) {
				if (world.time > end) throw new Error("the test was still waiting after 600 simulated seconds");
				world.step(1 / 60);
			}
			if (error) throw error instanceof LuaError ? error : new Error(String(error));
			return result;
		},
		failures() { return world.errors.splice(0).map((e) => (e.traceback ? `${e.message}\n${e.traceback}` : e.message)); },
		dispose() {},
	};
}
export { CLASSES };
