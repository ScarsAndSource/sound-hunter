/*
	Roblox engine simulator.

	const world = createWorld({ seed, clients: 2 | [{ name, device: "Touch", viewport: [812, 375], scripted }], latency, loss, deferred })
	world.step(dt) / run(seconds) / runUntil(fn)      one virtual clock
	world.server, world.clients                       Machine: .game .workspace .service(name) .vm .playerGui
	world.join(options) / leave(client) / shutdown()
	world.errors, world.log, world.traffic, world.leaks, world.data, world.market
	client.keyDown("W") keyUp press mouseMove mouseTo mouseButton touch stick simulateClick(button) moveVector
	instance.get(name) set(name, value) find("A.B") children descendants() ; geometry(gui) -> { x, y, w, h, scale }
*/
import "./layout.mjs";
import "./services.mjs";
export { createWorld, createTestGlobals, World, ScriptedClient, ROOT } from "./world.mjs";
export { Machine } from "./machine.mjs";
export { Instance } from "./instance.mjs";
export { geometry, isShown, objectsAt, measureText } from "./layout.mjs";
export * from "./datatypes.mjs";
export { CLASSES, ENUMS, checkAst } from "./api.mjs";
export { encode, decode, NetRef } from "./net.mjs";
