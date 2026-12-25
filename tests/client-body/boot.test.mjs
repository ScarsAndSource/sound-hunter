// The whole game with one real client: keys and mouse go in, and the server's view of the player comes out.
import { createWorld } from "../../tools/roblox/index.mjs"

const fail = (text) => { throw new Error(text) }
const clean = (world) => { if (world.errors.length) fail(world.errors.slice(0, 5).map((e) => e.message ?? String(e)).join("\n")) }

export default {
	"a player spawns, walks with W, claps with Space, strikes and looks around": async () => {
		const world = createWorld({ seed: 5, clients: 1, record: true })
		const client = world.clients[0]
		const workspace = client.workspace
		world.run(3)
		clean(world)
		if (workspace.get("CurrentCamera").get("CameraType").name !== "Scriptable") fail("the camera is not ours")
		if (!workspace.find("Lobby.Chamber")) fail("no lobby scene")
		const player = client.service("Players").get("LocalPlayer")
		if (!world.runUntil(() => player.get("Character") && !player.get("Character").find("HumanoidRootPart").get("Anchored"), 60)) fail("never released into a round")
		clean(world)
		const root = player.get("Character").find("HumanoidRootPart")
		const from = root.get("Position")
		if (workspace.find("Lobby")) fail("the lobby is still in the workspace")
		if (client.service("UserInputService").get("MouseBehavior").name !== "LockCenter") fail("the mouse is free")
		for (const key of ["W", "D", "S", "A"]) {
			client.keyDown(key)
			world.run(0.5)
			client.keyUp(key)
		}
		client.press("Space")
		client.mouseMove(200, 40)
		client.mouseButton(1)
		client.mouseButton(2)
		world.run(0.5)
		clean(world)
		const to = root.get("Position")
		const walked = Math.hypot(to.x - from.x, to.y - from.y, to.z - from.z)
		if (!(walked > 1)) fail(`walked ${walked}`)
		const sent = world.traffic.filter((t) => t.from === client.name)
		for (const act of ["Strike", "Clap", "Throw"]) if (!sent.some((t) => t.remote === "Act" && t.args[0] === act)) fail(`${act} never reached the server`)
		const corrections = world.traffic.filter((t) => t.remote === "Correct").length
		const moves = sent.filter((t) => t.remote === "Move").length
		if (corrections > 1) fail(`${corrections} corrections in ${moves} moves`)
		if (moves < 25 || moves > 90) fail(`${moves} moves`)
	},
}
