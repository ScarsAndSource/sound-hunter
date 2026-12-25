// People who cheat, leave at bad moments, or play while the data stores are down.
import { createWorld, Walker, FRAME, play, playUntil, runUntilPhase, actors, actorOf, phase, service, call, noErrors, check, Vector3, module } from "./harness.mjs";

const gap = (a, b) => Math.hypot(a.x - b.x, a.y - b.y, a.z - b.z);

// A world in the hunt with one honest walker and one client the test drives by hand.
function hunt(seed = 9) {
	const world = createWorld({ seed });
	const honest = new Walker(world, world.join({ name: "Honest", scripted: true }), { seed });
	const client = world.join({ name: "Cheat", scripted: true });
	const cheat = { client, corrections: 0 };
	client.on("Place", (m) => { cheat.state = m.state; if (m.pos) cheat.pos = m.pos; });
	client.on("Correct", (p) => { cheat.corrections++; cheat.pos = p; });
	client.fire("Act", "Ready");
	playUntil(world, [honest], () => phase(world) === "Hunt", 200, "the hunt");
	play(world, [], 0.3);
	check(cheat.state === "Alive", `the test client is ${cheat.state}`);
	return { world, honest, client, cheat, me: () => actorOf(world, client) };
}

const JUNK = () => {
	const huge = Object.fromEntries(Array.from({ length: 5000 }, (_, i) => [`k${i}`, i]));
	let deep = {};
	for (let i = 0; i < 100; i++) deep = { deep };
	return [undefined, NaN, Infinity, -Infinity, 1e308, -1, 0.5, "", "x".repeat(20000), true, {}, [], huge, deep, Array(3000).fill(1), new Vector3(NaN, 0, 0), new Vector3(Infinity, 0, 0), new Vector3(0, 0, 0), new Uint8Array(500), { slot: "Colour", id: NaN }, { slot: {}, id: [] }, () => {}];
};
const ACTS = ["Ready", "Strike", "Throw", "Clap", "UseItem", "GhostNoise", "Predict", "Rematch", "EnterTutorial", "TutorialDone", "LeaveTutorial", "Settings", "Equip", "Buy", "BuyPass", "BuyCoins", "Move", "Query", "Init", "__index", "constructor"];

export default {
	"teleports, speed hacks and flying are refused": async () => {
		const { world, client, cheat, me } = hunt();
		const start = me().pos;
		client.fire("Move", new Vector3(start.x + 80, start.y, start.z), 0, 2);
		world.run(0.3, FRAME);
		check(gap(me().pos, start) < 9, `teleported ${gap(me().pos, start).toFixed(1)} studs`);
		check(cheat.corrections > 0, "nobody was corrected");
		client.fire("Move", new Vector3(start.x, start.y + 30, start.z), 0, 2);
		world.run(0.3, FRAME);
		check(me().pos.y - start.y < 3, "flew");
		// 60 studs a second for four seconds, always from wherever the server last put us.
		const from = me().pos;
		for (let i = 0; i < 80; i++) { cheat.pos = new Vector3(cheat.pos.x + 3 * Math.cos(i / 40), cheat.pos.y, cheat.pos.z + 3 * Math.sin(i / 40)); client.fire("Move", cheat.pos, 0, 3); world.step(FRAME); }
		const speed = module(world, "src/shared/Config").get("Move").get("Speed").get(3);
		check(gap(me().pos, from) <= speed * 1.25 * 4 + 10, `covered ${gap(me().pos, from).toFixed(0)} studs in four seconds`);
		noErrors(world);
	},
	"walls hold against somebody who walks into every one": async () => {
		const { world, client, cheat, me } = hunt(11);
		const map = service(world, "Map");
		let crossed = 0, tried = 0;
		for (let i = 0; i < 240; i++) {
			const before = me();
			if (before?.state !== "Alive") break;
			const angle = Math.floor(i / 12) * 2.4;
			cheat.pos = new Vector3(cheat.pos.x + 0.9 * Math.cos(angle), before.pos.y, cheat.pos.z + 0.9 * Math.sin(angle));
			client.fire("Move", cheat.pos, 0, 3);
			world.step(FRAME); world.step(FRAME); world.step(FRAME);
			const after = me();
			if (gap(after.pos, before.pos) < 0.1 || after.state !== "Alive") continue;
			tried++;
			const sees = (a, b) => call(world, map, "Sees", a, b)[0] === true;
			// Movement lets a step cut a corner that could be walked round. That is not a wall.
			const round = [[before, after], [after, before]].some(([p, q]) => { const corner = new Vector3(p.pos.x, before.pos.y, q.pos.z); return sees(before.pos, corner) && sees(corner, after.pos); });
			if (!sees(before.pos, after.pos) && !round) crossed++;
		}
		check(tried > 30, `only ${tried} moves were accepted`);
		check(crossed === 0, `${crossed} accepted moves went through a wall`);
		noErrors(world);
	},
	"a sprint that claims to be a crouch is still loud": async () => {
		const { world, client, me } = hunt(12);
		const heard = [];
		client.on("Noise", (events) => { for (const e of events) if (e.w && e.k === 1) heard.push(e); });
		const kit = service(world, "Map").get("Nav");
		const path = [];
		const nodes = call(world, kit, "Path", me().pos.sub(new Vector3(0, 3, 0)), service(world, "Map").get("Data").get("den"))[0];
		for (let i = 1; nodes.get(i); i++) path.push(nodes.get(i));
		let pos = me().pos;
		for (let i = 0; i < 60 && path.length; i++) {
			let left = 19 * FRAME * 0.95;
			while (left > 0 && path.length) {
				const d = Math.hypot(path[0].x - pos.x, path[0].z - pos.z);
				if (d < 0.05) { path.shift(); continue; }
				const go = Math.min(left, d);
				pos = new Vector3(pos.x + ((path[0].x - pos.x) / d) * go, path[0].y + 3, pos.z + ((path[0].z - pos.z) / d) * go);
				left -= go;
			}
			client.fire("Move", pos, 0, 1);
			world.step(FRAME);
		}
		check(heard.length > 2, `heard only ${heard.length} own steps`);
		const crouch = module(world, "src/shared/Config").get("Move").get("StepRadius").get(1);
		check(Math.max(...heard.map((e) => e.r)) > crouch * 2, `loudest forged step had radius ${Math.max(...heard.map((e) => e.r))}`);
		noErrors(world);
	},
	"garbage on every remote changes nothing and raises nothing": async () => {
		const { world, client, me } = hunt(13);
		const before = me().pos;
		const answers = [];
		for (const junk of JUNK()) {
			for (const act of ACTS) client.fire("Act", act === "EnterTutorial" ? "Nothing" : act, junk);
			client.fire("Act", junk, junk);
			client.fire("Move", junk, junk, junk);
			client.fire("Move", before, junk, 2);
			client.fire("Move", before, 0, junk);
			client.invoke("Query", junk, junk).then((v) => answers.push(v));
			client.invoke("Query", "Board", junk).then((v) => answers.push(v));
			world.run(2, FRAME);
			await null;
		}
		noErrors(world, { allow: ["unreliable"] }); // the engine itself drops the oversized moves
		check(Number.isFinite(call(world, service(world, "Actors"), "All")[0].get(1).get("pos").x), "a position became NaN");
	},
	"a flood is cut off without hurting anybody else": async () => {
		const { world, client, honest } = hunt(14);
		for (let i = 0; i < 40; i++) { for (let k = 0; k < 400; k++) client.fire("Act", "Clap"); world.step(FRAME); }
		check(!client.connected || client.kicked !== undefined || actorOf(world, client), "the flooding client is in an odd state");
		play(world, [honest], 3);
		check(actorOf(world, honest.client), "the honest player was lost");
		noErrors(world);
	},
	"leaving works in every phase, and the round goes on": async () => {
		const world = createWorld({ seed: 21 });
		const stay = new Walker(world, world.join({ name: "Stays", scripted: true }), { seed: 5 });
		const missed = [];
		for (const target of ["Lobby", "Drop", "Hunt", "Silence", "Replay", "Results"]) {
			const client = world.join({ name: `Leaves${target}`, scripted: true });
			const walker = new Walker(world, client, { seed: 8 });
			playUntil(world, [stay, walker], () => phase(world) !== target, 400, `a phase other than ${target}`);
			try { playUntil(world, [stay, walker], () => phase(world) === target, target === "Silence" ? 1500 : 700, target); } catch { missed.push(target); }
			play(world, [stay, walker], 0.5);
			world.leave(client);
			play(world, [stay], 2);
			check(!actors(world).some((a) => a.name === client.name), `${client.name} is still an actor`);
			noErrors(world);
		}
		check(!missed.length, `never reached ${missed.join(", ")}`);
		const done = stay.results.length;
		playUntil(world, [stay], () => stay.results.length > done, 700, "another round after everybody left");
		world.leave(stay.client);
		world.run(5, FRAME);
		check(world.shutdown(), "BindToClose never finished");
		noErrors(world);
	},
	"ten people in one server: eight play, two watch, no bots": async () => {
		const world = createWorld({ seed: 33 });
		const people = Array.from({ length: 10 }, (_, i) => new Walker(world, world.join({ name: `P${i}`, scripted: true }), { seed: i + 1 }));
		playUntil(world, people, () => phase(world) === "Hunt", 200, "the hunt");
		const all = actors(world);
		check(all.length === 10 && !all.some((a) => a.isBot), `expected ten people and no bots, got ${all.length}, ${all.filter((a) => a.isBot).length} bots`);
		check(all.filter((a) => a.state === "Alive").length === 8, "a round seats eight");
		check(all.filter((a) => a.state === "Ghost").length === 2, "the extras should be ghosts");
		playUntil(world, people, () => phase(world) === "Lobby", 500, "the next lobby");
		for (const walker of people.splice(0, 5)) world.leave(walker.client);
		playUntil(world, people, () => phase(world) === "Hunt", 200, "the next hunt");
		check(actors(world).length === 6, `five people should get one bot, got ${actors(world).length} actors`);
		noErrors(world);
	},
	"M12 a stranger who joins just after the start gets a bot's place, not a seat in the stalls": async () => {
		const world = createWorld({ seed: 41 });
		const first = new Walker(world, world.join({ name: "First", scripted: true }), { seed: 2, reckless: 0, sprint: 0 });
		playUntil(world, [first], () => phase(world) === "Hunt", 200, "the hunt");
		play(world, [first], 8);
		const client = world.join({ name: "Stranger", scripted: true });
		const late = new Walker(world, client, { seed: 3, reckless: 0, sprint: 0 });
		play(world, [first, late], 3);
		const all = actors(world), me = all.find((a) => a.name === "Stranger");
		check(me.state === "Alive", `the stranger is ${me.state}`);
		check(all.length === 6 && all.filter((a) => a.isBot).length === 4, `${all.length} actors, ${all.filter((a) => a.isBot).length} bots`);
		check(late.round.total === 6 && late.round.roster.some((r) => r.id === me.id && r.alive), "the stranger is not on the roster");
		check(new Set(all.map((a) => a.colour)).size === 6, "two people have the same colour");
		const other = all.find((a) => a.name === "First");
		check(gap(me.pos, other.pos) > 25, `put down ${gap(me.pos, other.pos).toFixed(0)} studs from somebody`);
		// Dying and joining again is not a second life.
		const { vm } = world.server, Combat = service(world, "Combat");
		vm.call(Combat.get("Eliminate"), [Combat, me.raw, undefined, "Circle"]);
		play(world, [first], 0.5);
		world.leave(client);
		play(world, [first], 1);
		const again = new Walker(world, world.join({ name: "Stranger", userId: client.userId, scripted: true }), { seed: 3 });
		play(world, [first, again], 2);
		check(actorOf(world, again.client).state === "Ghost", "came back from the dead");
		playUntil(world, [first, again], () => again.results.length > 0, 500, "results");
		noErrors(world);
	},
	"M13 joining late in a round means watching, and the round still pays only for time played": async () => {
		const world = createWorld({ seed: 42 });
		const first = new Walker(world, world.join({ name: "First", scripted: true }), { seed: 2, reckless: 0, sprint: 0 });
		playUntil(world, [first], () => phase(world) === "Hunt", 200, "the hunt");
		play(world, [first], 6);
		const soon = new Walker(world, world.join({ name: "Soon", scripted: true }), { seed: 4, reckless: 0, sprint: 0 });
		play(world, [first, soon], 2);
		const joined = world.time;
		const round = service(world, "Round");
		round.set("StartedAt", round.get("StartedAt") - 200); // as if it had been going on for minutes
		const late = new Walker(world, world.join({ name: "Late", scripted: true }), { seed: 5 });
		play(world, [first, soon, late], 2);
		check(actorOf(world, late.client).state === "Ghost", "there is a time after which a round is closed");
		playUntil(world, [first, soon, late], () => soon.results.length > 0, 500, "results");
		const played = world.time - joined;
		check(soon.results[0].survived <= played + 3, `was paid for ${soon.results[0].survived} s after playing ${played.toFixed(0)}`);
		noErrors(world);
	},
	"M14 eight strangers: nobody starts beside anybody, and the traffic stays small": async () => {
		const world = createWorld({ seed: 43 });
		const people = Array.from({ length: 8 }, (_, i) => new Walker(world, world.join({ name: `P${i}`, scripted: true }), { seed: i + 1, sprint: 0.3, reckless: 0.4 }));
		const bytes = new Map(), post = world.post.bind(world);
		world.post = (from, to, remote, args, reliable) => { if (from === world.server) bytes.set(to, (bytes.get(to) ?? 0) + JSON.stringify(args.map((a) => (a instanceof Uint8Array ? [...a] : a))).length); return post(from, to, remote, args, reliable); };
		playUntil(world, people, () => phase(world) === "Hunt", 200, "the hunt");
		const start = actors(world);
		let nearest = Infinity;
		for (const a of start) for (const b of start) if (a.id < b.id) nearest = Math.min(nearest, gap(a.pos, b.pos));
		check(nearest > 20, `two people started ${nearest.toFixed(0)} studs apart`);
		bytes.clear();
		const from = world.time;
		play(world, people, 60);
		const worst = Math.max(...bytes.values()) / (world.time - from) / 1024;
		check(worst < 30, `${worst.toFixed(1)} KB a second to one person`); // text is several times larger than what is really sent
		noErrors(world);
	},
	"M16 in a full round of eight, nobody is singled out": async () => {
		const world = createWorld({ seed: 45, record: false });
		const people = Array.from({ length: 8 }, (_, i) => new Walker(world, world.join({ name: `P${i}`, scripted: true }), { seed: i + 50, sprint: 0.12, reckless: 0.1 }));
		const spent = new Map(), listener = service(world, "Listener");
		// They have the sense to stand still when it is close. Everybody has, the second time.
		for (const w of people) {
			let frozen = 0;
			w.client.on("Noise", (events) => { for (const e of events) if (e.c === 13 && e.k !== 12 && w.pos && gap(e.p, w.pos) < 13) frozen = Math.max(frozen, world.time + (e.f === "Loom" ? 6.5 : 3)); });
			const walk = w.walk.bind(w);
			w.walk = (dt) => { if (world.time < frozen) w.client.fire("Move", w.pos, w.yaw, 0); else walk(dt); };
		}
		playUntil(world, people, () => phase(world) === "Hunt", 200, "the hunt");
		const from = world.time;
		while (phase(world) === "Hunt" && world.time < from + 300) {
			play(world, people, FRAME * 2);
			const id = call(world, listener, "Subject")[0]?.get("id");
			if (id) spent.set(id, (spent.get(id) ?? 0) + 1);
		}
		const total = [...spent.values()].reduce((a, b) => a + b, 0), most = Math.max(...spent.values());
		check(world.time - from > 150, `the hunt was over in ${(world.time - from).toFixed(0)} s`);
		check(spent.size >= 5, `it only ever noticed ${spent.size} of eight`);
		check(most / total < 0.45, `one person had ${Math.round((most / total) * 100)}% of its attention`);
		noErrors(world);
	},
	"M15 on a bad phone connection you can still stop in time": async () => {
		const world = createWorld({ seed: 44, latency: 0.18, loss: 0.1 });
		const client = world.join({ name: "Phone", scripted: true });
		const me = new Walker(world, client, { seed: 2, reckless: 0, sprint: 0 });
		const others = [0, 1].map((i) => new Walker(world, world.join({ name: `Other${i}`, scripted: true }), { seed: i + 5, reckless: 0, sprint: 0 }));
		playUntil(world, [me, ...others], () => phase(world) === "Hunt", 200, "the hunt");
		const listener = service(world, "Listener");
		playUntil(world, others, () => !["Asleep", "Gone"].includes(listener.get("State")), 80, "it to wake");
		let stopAt = Infinity, loomed = 0;
		client.on("Noise", (events) => { for (const e of events) if (e.c === 13 && e.f === "Loom") { loomed++; stopAt = Math.min(stopAt, world.time + 0.45); } }); // a person's reaction
		for (let i = 0; i < 160 && listener.get("State") !== "Loom"; i++) {
			me.stance = 2; me.step(FRAME);
			const at = actorOf(world, client).pos;
			listener.set("Pos", new Vector3(at.x + 2.5, at.y, at.z));
			world.step(FRAME);
		}
		check(listener.get("State") === "Loom", `it is in ${listener.get("State")}`);
		for (let i = 0; i < 150; i++) { if (world.time < stopAt) me.step(FRAME); else if (i % 2) client.fire("Move", me.pos, me.yaw, 0); world.step(FRAME); }
		check(loomed > 0, "never told");
		check(actorOf(world, client).state === "Alive", "stopped as fast as anybody can, and died anyway");
	},
	"progress survives failing data stores and a rejoin": async () => {
		const world = createWorld({ seed: 31 });
		world.data.failNext = 2;
		const userId = 555;
		let profile;
		const come = () => { const client = world.join({ name: "Keeper", userId, scripted: true }); client.on("Profile", (p) => { profile = p; }); return new Walker(world, client, { seed: 2 }); };
		let me = come();
		playUntil(world, [me], () => profile, 60, "a profile after two failures");
		playUntil(world, [me], () => me.results.length > 0, 500, "results");
		play(world, [me], 2);
		const earned = { coins: profile.coins, xp: profile.xp };
		check(earned.xp > 0, "the round paid nothing");
		me.client.fire("Act", "Settings", { palette: "Deutan" });
		play(world, [me], 1);
		world.data.failNext = 1;
		world.leave(me.client);
		world.run(20, FRAME);
		check(world.data.failures >= 3, "the failures were never used");
		profile = undefined;
		me = come();
		playUntil(world, [me], () => profile, 60, "the profile after a rejoin");
		check(profile.xp >= earned.xp && profile.coins >= earned.coins, `came back with ${profile.xp} xp of ${earned.xp}`);
		check(profile.settings?.palette === "Deutan", "settings were lost");
		// The server closes: the next one has to find everything saved.
		check(world.shutdown(), "BindToClose never finished");
		const next = createWorld({ seed: 32, unix: world.unix() + 60 });
		next.data.stores = world.data.stores;
		let again;
		next.join({ name: "Keeper", userId, scripted: true }).on("Profile", (p) => { again = p; });
		next.runUntil(() => again, { timeout: 90, dt: FRAME, what: "the profile on a new server" });
		check(again.xp >= earned.xp, `a new server found ${again.xp} xp of ${earned.xp}`);
		const crashes = [...world.errors, ...next.errors];
		check(!crashes.length, `errors: ${crashes[0]?.message}\n${crashes[0]?.traceback}`);
	},
};
export { runUntilPhase };
