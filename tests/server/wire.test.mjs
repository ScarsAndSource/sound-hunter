// Plays whole rounds on the real server with cheating-minded clients that only read the wire, and checks what reached them.
import { join } from "node:path";
import { createWorld, Vector3, ROOT } from "../../tools/roblox/index.mjs";
import { loadProject } from "../../tools/rbxlx/project.mjs";

const fail = (message) => { throw new Error(message); };
const plain = (v) => (v && typeof v.entries === "function" && !(v instanceof Map) && !Array.isArray(v) ? Object.fromEntries(v.entries()) : v instanceof Map ? Object.fromEntries(v) : v);
const distance = (a, b) => Math.hypot(a.x - b.x, a.y - b.y, a.z - b.z);

// Everything in a message that is a position, with the path it was found at.
function* positions(value, path = "") {
	if (value instanceof Vector3) { yield [path, value]; return; }
	const table = plain(value);
	if (table && typeof table === "object") for (const [k, v] of Object.entries(table)) yield* positions(v, `${path}.${k}`);
}

class Walker {
	constructor(world, client, seed) {
		Object.assign(this, { world, client, seed, state: "Loading", phase: "", pos: null, heading: seed * 2.1, at: 0, problems: [], counts: {}, track: [], states: new Set(), phases: new Set() });
		for (const name of ["Round", "Place", "Noise", "Elim", "Self", "Correct", "Zone", "Replay", "Results", "Profile", "Toast", "LobbyPing", "Snapshot"]) client.on(name, (...args) => this.receive(name, args));
		client.fire("Act", "Ready");
	}
	receive(name, args) {
		this.counts[name] = (this.counts[name] ?? 0) + 1;
		const first = plain(args[0]);
		if (name === "Place") {
			this.state = first.state;
			this.states.add(first.state);
			if (first.pos) { this.pos = first.pos; this.track = [{ time: this.world.time, pos: first.pos }]; }
		} else if (name === "Round") { this.phase = first.phase; this.phases.add(first.phase); }
		else if (name === "Correct") { this.pos = args[0]; this.heading += 1.3 + this.world.time % 1; this.track.push({ time: this.world.time, pos: args[0] }); }
		if (this.state !== "Alive") return;
		if (name === "Snapshot") this.problems.push("a living player received a snapshot");
		if (name === "Noise") {
			for (const event of Object.values(plain(args[0])).map(plain)) {
				if (event.w) continue;
				// Our own position is a moment old by the time the noise arrives, so any recent place counts.
				const near = Math.min(...this.track.filter((t) => t.time > this.world.time - 0.6).map((t) => distance(t.pos, new Vector3(event.p.x, event.p.y + 3, event.p.z))), this.pos ? distance(this.pos, new Vector3(event.p.x, event.p.y + 3, event.p.z)) : Infinity);
				if (!Number.isFinite(near)) fail("this test cannot measure distances");
				this.others = (this.others ?? 0) + 1;
				if (near > event.r + 1.5) this.problems.push(`heard kind ${event.k} from ${near.toFixed(1)} studs, radius ${event.r}`);
				if (event.e) this.problems.push("somebody else's clap carried echoes");
				for (const key of Object.keys(event)) if (!["k", "p", "r", "c", "y", "s", "f", "st", "t"].includes(key)) this.problems.push(`unexpected field ${key}`);
			}
		} else if (!["Place", "Correct", "Zone"].includes(name)) for (const [path] of positions(args[0])) if (!(name === "Replay")) this.problems.push(`${name}${path} is a position`);
	}
	step() {
		const { world } = this;
		if (this.state !== "Alive" || !this.pos || world.time < this.at || !["Hunt", "Silence", "Overtime"].includes(this.phase)) return;
		this.at = world.time + 0.05;
		const speed = [6, 11, 19][this.seed % 3];
		if (Math.floor(world.time / 3 + this.seed) % 3 !== 0) {
			this.pos = new Vector3(this.pos.x - Math.sin(this.heading) * speed * 0.05, this.pos.y, this.pos.z - Math.cos(this.heading) * speed * 0.05);
			this.track.push({ time: world.time, pos: this.pos });
			if (this.track.length > 40) this.track.shift();
		}
		this.client.fire("Move", this.pos, this.heading, (this.seed % 3) + 1);
		if (Math.floor(world.time * 20) % 140 === this.seed) this.client.fire("Act", "Clap");
		if (Math.floor(world.time * 20) % 210 === this.seed) this.client.fire("Act", "Throw", new Vector3(-Math.sin(this.heading), 0, -Math.cos(this.heading)));
		if (Math.floor(world.time * 20) % 90 === this.seed) this.client.fire("Act", "Strike", this.heading);
	}
}

const play = (seed, options = {}, seconds = 430) => {
	const world = createWorld({ seed, record: false, ...options });
	const walkers = [0, 1, 2].map((i) => new Walker(world, world.join({ name: `Walker${i}`, scripted: true }), i));
	const end = world.time + seconds;
	while (world.time < end && !walkers.every((w) => w.phases.has("Results"))) {
		world.step(1 / 60);
		for (const walker of walkers) walker.step();
	}
	return { world, walkers };
};

export default {
	"a whole round leaks nothing to the living"() {
		for (const seed of [3]) {
			const { world, walkers } = play(seed);
			if (world.errors.length) fail(world.errors[0].message + "\n" + (world.errors[0].traceback ?? ""));
			const warnings = world.log.filter((l) => l.level === "warn" && /\[(\w+)\]/.test(l.text) && !/\[Data\]/.test(l.text));
			if (warnings.length) fail(warnings[0].text);
			if (world.leaks.length) fail(`the server replicated ${world.leaks[0].path}: ${world.leaks[0].what}`);
			for (const walker of walkers) {
				if (walker.problems.length) fail(`${walker.problems.length} problems, first: ${walker.problems[0]}`);
				if (!walker.phases.has("Results")) fail(`the round never finished, last phase ${walker.phase}`);
				if (!walker.counts.Noise || !walker.states.has("Alive")) fail("the walker never took part");
			}
			if (!walkers.some((w) => w.others > 5)) fail("nobody heard anybody else, so nothing was proved");
			if (!walkers.some((w) => w.counts.Snapshot)) fail("no ghost ever saw a snapshot");
		}
	},
	"this test would notice a leak"() {
		const project = loadProject(join(ROOT, "default.project.json"));
		const sabotage = (node) => {
			if (node.name === "Noise" && node.properties.Source) {
				const before = node.properties.Source;
				node.properties.Source = before.replace("Magnitude <= spec.radius", "Magnitude <= spec.radius * 3");
				if (node.properties.Source === before) fail("the line to sabotage has changed");
			}
			node.children?.forEach(sabotage);
		};
		sabotage(project.root);
		const { walkers } = play(3, { project }, 60);
		if (!walkers.some((w) => w.problems.length)) fail("a tripled radius went unnoticed");
	},
	"the round survives packet loss and people leaving"() {
		const world = createWorld({ seed: 5, record: false, loss: 0.2 });
		const walkers = [0, 1, 2].map((i) => new Walker(world, world.join({ name: `Walker${i}`, scripted: true }), i));
		let left = false;
		const end = world.time + 330;
		while (world.time < end && !walkers[0].phases.has("Results")) {
			world.step(1 / 60);
			for (const walker of walkers) walker.step();
			if (!left && walkers[0].phase === "Hunt" && walkers[1].state === "Alive") { left = true; world.leave(walkers[1].client); walkers[1].state = "Gone"; }
		}
		if (world.errors.length) fail(world.errors[0].message + "\n" + (world.errors[0].traceback ?? ""));
		if (!left) fail("nobody left");
		if (!walkers[0].phases.has("Results")) fail(`the round never finished, last phase ${walkers[0].phase}`);
		if (walkers[0].problems.length) fail(walkers[0].problems[0]);
	},
};
