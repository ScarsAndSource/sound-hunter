// The real client scripts against the real server.
import { createWorld, Walker, actorOf, phase, module, noErrors, check, FRAME } from "./harness.mjs";
import { isShown } from "../../tools/roblox/index.mjs";

const LIVE = ["Hunt", "Silence", "Overtime"];
const state = (client) => module(client.world, "src/client/State", client);

// Plays with keys, mouse and whatever is on the screen.
function player(client, seed) {
	let s = seed * 104729;
	const random = () => { s = (Math.imul(s, 1103515245) + 12345) & 0x7fffffff; return s / 0x7fffffff; };
	let next = 0, held = [];
	return () => {
		const { world } = client;
		client.mouseMove((random() - 0.5) * 30, (random() - 0.5) * 6);
		if (world.time < next) return;
		next = world.time + 0.4 + random() * 1.5;
		for (const key of held) client.keyUp(key);
		held = [["W"], ["W", "A"], ["W", "D"], ["S"], ["W", "LeftShift"], [], ["W", "LeftControl"]][Math.floor(random() * 7)];
		for (const key of held) client.keyDown(key);
		const act = random();
		if (act < 0.15) client.press("Q"); else if (act < 0.3) client.press("E"); else if (act < 0.4) client.press("F"); else if (act < 0.5) client.press("R"); else if (act < 0.7) { client.mouseButton(1, true); client.mouseButton(1, false); } else if (act < 0.8) { client.mouseButton(2, true); client.mouseButton(2, false); }
	};
}
const texts = (client) => client.playerGui.allDescendants().filter((d) => d.isA("TextLabel") && d.p.Text !== "" && isShown(d)).map((d) => d.p.Text);

function wholeRound(options, seed) {
	const world = createWorld({ seed, ...options.world });
	const client = world.join({ name: "Real", ...options.client });
	const other = new Walker(world, world.join({ name: "Other", scripted: true }), { seed });
	const act = player(client, seed);
	const seen = new Set();
	let moved = 0, last = null;
	const end = world.time + 480;
	while (other.results.length < 1 || !seen.has("Results")) {
		check(world.time < end, `the round never ended (${phase(world)})`);
		other.step(FRAME);
		if (LIVE.includes(phase(world))) act();
		world.step(FRAME);
		seen.add(state(client).get("Round").get("phase"));
		const me = actorOf(world, client);
		if (me?.state === "Alive" && LIVE.includes(phase(world))) { if (last) moved += Math.hypot(me.pos.x - last.x, me.pos.z - last.z); last = me.pos; }
	}
	world.run(3, FRAME);
	return { world, client, seen, moved };
}

export default {
	"boots into the lobby with something on the screen, on desktop, phone and gamepad": async () => {
		for (const client of [{ viewport: [1280, 720] }, { viewport: [812, 375], device: "Touch" }, { viewport: [1920, 1080], device: "Gamepad" }]) {
			const world = createWorld({ seed: 2 });
			world.join({ name: "Real", ...client });
			world.run(6, 1 / 30);
			noErrors(world);
			check(state(world.clients[0]).get("Me").get("state") === "Lobby", `state is ${state(world.clients[0]).get("Me").get("state")}`);
			check(texts(world.clients[0]).length > 5, `${client.device ?? "Keyboard"}: only ${texts(world.clients[0]).length} texts are visible`);
		}
	},
	"plays a whole round from the keyboard": async () => {
		const { world, client, seen, moved } = wholeRound({ client: {} }, 6);
		noErrors(world);
		for (const name of ["Drop", "Hunt", "Results"]) check(seen.has(name), `the client never saw ${name}`);
		check(moved > 15, `the server saw the client walk only ${moved.toFixed(1)} studs`);
		check(!world.leaks.length, `replicated instances were edited: ${world.leaks[0]?.path}`);
		check(client.connected, "the client was kicked");
	},
	"plays a whole round with deferred signals, lag and packet loss": async () => {
		const { world, moved } = wholeRound({ client: { viewport: [812, 375] }, world: { deferred: true, latency: 0.12, loss: 0.05 } }, 7);
		noErrors(world);
		check(moved > 15, `the server saw the client walk only ${moved.toFixed(1)} studs`);
	},
};
