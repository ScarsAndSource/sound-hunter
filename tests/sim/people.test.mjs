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
			if (call(world, map, "Sees", before.pos, after.pos)[0] !== true) crossed++;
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
