// Helpers for tests that run the real game: read the server's own state, play as a scripted client, watch the wire.
import { createWorld, Vector3, encode } from "../../tools/roblox/index.mjs";
import { LuaTable, LuaFunction, index } from "../../tools/luau/index.mjs";

export { createWorld, Vector3 };
export const FRAME = 1 / 20; // one server step per frame

export function check(ok, message) { if (!ok) throw new Error(message); }

// The table a module returned, found by its file: module(world, "src/server/Services/Actors").
export function module(world, path, machine = world.server) {
	const inst = world.moduleByPath(machine, path) ?? (machine.localPlayer && [...machine.localPlayer.descendants()].find((d) => d.chunk === `${path}.luau`));
	const loaded = machine.modules.get(inst);
	if (loaded?.status !== "done") throw new Error(`${path} is not loaded`);
	return loaded.value;
}
export const service = (world, name) => module(world, `src/server/Services/${name}`);
export function call(world, target, method, ...args) {
	const { vm } = world.server;
	return vm.call(index(target, method), [target, ...args]);
}
export const tableList = (table) => { const out = []; for (let i = 1; table.get(i) !== undefined; i++) out.push(table.get(i)); return out; };

export function round(world) { return service(world, "Round"); }
export const phase = (world) => round(world).get("Phase");
export function actors(world) {
	return tableList(call(world, service(world, "Actors"), "All")[0]).map((a) => ({
		raw: a, id: a.get("id"), name: a.get("name"), userId: a.get("userId"), state: a.get("state"), pos: a.get("pos"), isBot: a.get("isBot") === true, colour: a.get("colour"),
	}));
}
export const actorOf = (world, client) => actors(world).find((a) => a.userId === client.userId && !a.isBot);
export const runUntilPhase = (world, name, timeout = 400) => world.runUntil(() => phase(world) === name, { timeout, dt: FRAME, what: `phase ${name}` });
export function noErrors(world, { allow = [] } = {}) {
	if (world.errors.length) throw new Error(`${world.errors.length} errors, the first: [${world.errors[0].machine}] ${world.errors[0].message}\n${world.errors[0].traceback}`);
	const bad = world.log.filter((l) => l.level === "warn" || (l.level === "engine" && l.kind !== "infinite-yield" && !allow.includes(l.kind)));
	if (bad.length) throw new Error(`${bad.length} warnings, the first: [${bad[0].machine} ${bad[0].time.toFixed(1)} s] ${bad[0].text}`);
}

// Calls fn(message, recipientClient) for everything the server sends, at the moment it is sent.
export function watch(world, fn) {
	const post = world.post.bind(world);
	world.post = (from, to, remote, args, reliable) => {
		if (from === world.server) fn({ remote: remote.name, args, time: world.time }, to);
		return post(from, to, remote, args, reliable);
	};
}

// A person who walks around, claps, throws, strikes and haunts, with nothing but legal traffic.
export class Walker {
	constructor(world, client, { seed = 1, sprint = 0.25, reckless = 0.5 } = {}) {
		Object.assign(this, { world, client, sprint, reckless, state: "Loading", pos: null, yaw: 0, path: [], results: [], rounds: [], corrections: 0, seed, rejoins: 0 });
		let s = seed * 7919;
		this.random = () => { s = (Math.imul(s, 1103515245) + 12345) & 0x7fffffff; return s / 0x7fffffff; };
		client.on("Place", (m) => { this.id = m.id; this.state = m.state; if (m.pos) { this.pos = m.pos; this.path = []; } if (m.yaw !== undefined) this.yaw = m.yaw; });
		client.on("Correct", (p) => { this.corrections++; this.pos = p; this.path = []; });
		client.on("Round", (r) => { this.round = r; });
		client.on("Results", (r) => { this.results.push(r); });
		client.fire("Act", "Ready");
		this.nextAct = 0;
	}
	step(dt) {
		if (!this.client.connected || !this.pos || !this.round) return;
		const live = ["Hunt", "Silence", "Overtime"].includes(this.round.phase);
		if (this.state === "Alive" && live) this.walk(dt);
		if (this.world.time < this.nextAct) return;
		this.nextAct = this.world.time + 0.8 + this.random() * 3;
		const { client } = this, pick = this.random();
		if (this.round.phase === "Lobby" && pick < 0.2) client.fire("Act", "Clap");
		if (this.state === "Alive" && live && this.random() < this.reckless) {
			if (pick < 0.3) client.fire("Act", "Clap");
			else if (pick < 0.5) client.fire("Act", "Strike", this.yaw);
			else if (pick < 0.75) client.fire("Act", "Throw", new Vector3(-Math.sin(this.yaw), 0.2, -Math.cos(this.yaw)).unit());
			else client.fire("Act", "UseItem");
		}
		if (this.state === "Ghost" && live) {
			if (pick < 0.3) client.fire("Act", "GhostNoise", new Vector3(this.pos.x + pick * 40, 0, this.pos.z));
			else if (pick < 0.5) client.fire("Act", "Predict", this.round.roster[0]?.id ?? 1);
		}
	}
	walk(dt) {
		const { world } = this, nav = service(world, "Map").get("Nav"), data = service(world, "Map").get("Data");
		const kit = module(world, "src/shared/MapKit"), config = module(world, "src/shared/Config");
		if (!this.path.length) {
			if (this.random() < 0.02) this.stance = undefined;
			if (this.wait > world.time) { this.client.fire("Move", this.pos, this.yaw, 0); return; }
			this.wait = world.time + this.random() * 2;
			const goal = call(world, nav, "RandomPoint", world.server.vm.call(world.server.vm.globals.get("Random").get("new"), [this.seed + world.time]).at(0))[0];
			this.path = tableList(call(world, nav, "Path", this.pos.sub(new Vector3(0, 3, 0)), goal)[0]);
			this.stance = this.random() < this.sprint ? 3 : this.random() < 0.3 ? 1 : 2;
		}
		let left = config.get("Move").get("Speed").get(this.stance ?? 2) * dt * 0.97;
		while (left > 0 && this.path.length) {
			const to = this.path[0], dx = to.x - this.pos.x, dz = to.z - this.pos.z, d = Math.hypot(dx, dz);
			if (d < 0.05) { this.path.shift(); continue; }
			const go = Math.min(left, d);
			this.yaw = Math.atan2(-dx, -dz);
			this.pos = new Vector3(this.pos.x + (dx / d) * go, this.pos.y, this.pos.z + (dz / d) * go);
			left -= go;
		}
		const floor = world.server.vm.call(kit.get("FloorAt"), [data, this.pos])[0];
		if (floor !== undefined) this.pos = new Vector3(this.pos.x, floor + 3, this.pos.z);
		this.client.fire("Move", this.pos, this.yaw, this.stance ?? 2);
	}
}
export function play(world, walkers, seconds) { const end = world.time + seconds; while (world.time < end) { for (const w of walkers) w.step(FRAME); world.step(FRAME); } }
export function playUntil(world, walkers, test, timeout, what) {
	const end = world.time + timeout;
	while (!test()) {
		if (world.time > end) throw new Error(`timed out after ${timeout} simulated seconds waiting for ${what} (phase ${phase(world)})`);
		for (const w of walkers) w.step(FRAME);
		world.step(FRAME);
	}
}
export { LuaTable, LuaFunction, encode };
