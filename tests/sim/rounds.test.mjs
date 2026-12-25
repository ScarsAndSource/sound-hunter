// Ten whole rounds with bots and two scripted people, and a wiretap on everything the server says.
import { createWorld, Walker, playUntil, watch, actors, phase, round, module, noErrors, check, Vector3 } from "./harness.mjs";
import { Userdata } from "../../tools/luau/index.mjs";

const ROUNDS = Number(process.env.SIM_ROUNDS ?? 10);
let shared;

function everyValue(value, visit, path = "") {
	if (value === undefined || value === null) return;
	if (value instanceof Uint8Array || value instanceof Userdata || typeof value !== "object") { visit(value, path); return; }
	for (const [k, v] of Object.entries(value)) everyValue(v, visit, `${path}.${k}`);
}

function runAll() {
	if (shared) return shared;
	const world = createWorld({ seed: 4 });
	const config = module(world, "src/shared/Config");
	const echoRadius = config.get("Clap").get("EchoRadius");
	const circles = [];
	const stats = { noise: 0, snapshots: 0, checked: 0, ghostNoise: 0 };
	const leaks = [];
	watch(world, (message, client) => {
		const everybody = actors(world); // read per message: somebody may die halfway through a server step
		const me = everybody.find((a) => a.userId === client.userId && !a.isBot);
		const live = round(world).get("Live") === true;
		const tell = (text) => leaks.push(`${world.time.toFixed(2)} s, ${phase(world)}: ${message.remote} to ${client.name} (${me?.state ?? "gone"}): ${text}`);
		if (message.remote === "Snapshot") { stats.snapshots++; if (me?.state !== "Ghost") tell("a snapshot reached somebody who is not a ghost"); return; }
		if (message.remote === "Replay") { if (live) tell("a replay during the round"); return; }
		if (!live || me?.state !== "Alive") { if (message.remote === "Noise") stats.ghostNoise++; return; }
		const others = everybody.filter((a) => a !== me && a.state === "Alive");
		if (message.remote === "Noise") {
			for (const event of message.args[0]) {
				stats.noise++;
				const reach = Math.hypot(event.p.x - me.pos.x, event.p.y - (me.pos.y - 3), event.p.z - me.pos.z);
				// One step of movement may lie between hearing and sending.
				if (!event.w && reach > event.r + 1.5) tell(`kind ${event.k} from ${reach.toFixed(1)} studs with radius ${event.r}`);
				if (event.e && !event.w) tell("echoes of somebody else's clap");
				for (const echo of Object.values(event.e ?? {})) if (Math.hypot(echo.p.x - me.pos.x, echo.p.y - me.pos.y, echo.p.z - me.pos.z) > echoRadius + 2.5) tell("an echo from outside the echo radius");
				everyValue({ ...event, p: undefined, e: undefined }, (v, path) => { if (v instanceof Vector3 || v instanceof Uint8Array) tell(`unexpected position in the noise field ${path}`); });
			}
			return;
		}
		if (message.remote === "Zone") { const c = message.args[0]?.c; if (c) circles.push(c); return; }
		stats.checked++;
		everyValue(message.args, (value, path) => {
			if (value instanceof Uint8Array) tell(`a buffer at ${path}`);
			if (value instanceof Vector3) {
				const mine = Math.hypot(value.x - me.pos.x, value.z - me.pos.z);
				const other = others.find((a) => Math.hypot(value.x - a.pos.x, value.z - a.pos.z) < 2);
				if (other && mine > 2) tell(`the position of ${other.name} at ${path}`);
			}
			if (typeof value === "number" && !Number.isInteger(value)) {
				const other = others.find((a) => [a.pos.x, a.pos.z].some((v) => Math.abs(v - value) < 1e-4 && Math.abs(v) > 0.01));
				if (other) tell(`a coordinate of ${other.name} at ${path}`);
			}
		});
	});
	const walkers = ["Ada", "Ben"].map((name, i) => new Walker(world, world.join({ name, scripted: true }), { seed: i + 3 }));
	const ended = [];
	for (let i = 0; i < ROUNDS; i++) {
		playUntil(world, walkers, () => walkers.every((w) => w.results.length > i), 420, `the results of round ${i + 1}`);
		ended.push(walkers.map((w) => w.results[i]));
	}
	return (shared = { world, walkers, ended, leaks, stats, circles });
}

export default {
	[`${ROUNDS} rounds with bots and two people run clean and each has a winner`]: async () => {
		const { world, ended, walkers } = runAll();
		noErrors(world);
		ended.forEach(([a, b], i) => {
			check(a.winner !== undefined, `round ${i + 1} ended without a winner`);
			check(a.winner === b.winner, `round ${i + 1}: two people were told of different winners`);
			check(a.placement >= 1 && a.placement <= a.total, `round ${i + 1}: placement ${a.placement} of ${a.total}`);
		});
		const rejected = walkers.reduce((n, w) => n + w.corrections, 0);
		check(rejected < ended.length * 4, `honest walkers were corrected ${rejected} times in ${ended.length} rounds`);
	},
	"nobody alive is told where an unheard person is": async () => {
		const { leaks, stats, world } = runAll();
		check(!leaks.length, `${leaks.length} leaks:\n${leaks.slice(0, 8).join("\n")}`);
		check(stats.noise > 50 * ROUNDS && stats.snapshots > 50 * ROUNDS && stats.checked > 5 * ROUNDS, `the wiretap saw too little: ${JSON.stringify(stats)}`);
		check(!world.leaks.length, `replicated instances were edited: ${world.leaks.slice(0, 5).map((l) => l.path).join(", ")}`);
	},
	"nothing unreliable was dropped for its size": async () => {
		const { world } = runAll();
		check(!world.dropped.length, `${world.dropped.length} dropped, ${world.dropped[0]?.remote} had ${world.dropped[0]?.bytes} bytes`);
	},
};
