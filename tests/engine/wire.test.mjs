import { createWorld } from "../../tools/roblox/index.mjs";
import { equal, lua, near } from "./harness.mjs";

function pair(options) {
	const world = createWorld({ start: false, latency: 0.05, ...options });
	world.startServer({ run: false });
	const on = (machine, source) => { machine.runScript({ source, chunk: "snippet", fullName: () => "snippet" }); };
	on(world.server, `for _, c in { "RemoteEvent", "UnreliableRemoteEvent", "RemoteFunction" } do local r = Instance.new(c) r.Name = c r.Parent = game.ReplicatedStorage end`);
	return { world, on };
}
const okay = (world) => { if (world.errors.length) throw new Error(world.errors[0].message + world.errors[0].traceback); };

export default {
	"what survives a remote": () => {
		const { world, on } = pair();
		const client = world.join({ name: "A", run: false });
		on(client, `game.ReplicatedStorage.RemoteEvent.OnClientEvent:Connect(function(t, b, inst, f, last) _G.got = { t = t, b = b, inst = inst, f = f == nil, last = last } end)`);
		on(world.server, `local buf = buffer.create(3) buffer.writeu8(buf, 1, 77)
			local t = setmetatable({ list = { 1, 2, nil, 4 }, pos = Vector3.new(1, 2, 3), mixed = { 1, 2, x = 5 }, sparse = { [5] = "five" }, fn = print }, { __index = { hidden = 1 } })
			game.ReplicatedStorage.RemoteEvent:FireClient(game.Players.A, t, buf, game.ReplicatedStorage, print, "end")`);
		world.run(0.2); okay(world);
		equal(lua(`local g = _G.got return #g.t.list, g.t.pos.Y, g.t.mixed.x == nil, g.t.sparse["5"], g.t.fn == nil, g.t.hidden == nil, buffer.readu8(g.b, 1), g.inst == game.ReplicatedStorage, g.f, g.last`, { world, machine: client }), [2, 2, true, "five", true, true, 77, true, true, "end"]);
	},
	"latency, order, queueing before connect": () => {
		const { world, on } = pair({ latency: 0.2 });
		const client = world.join({ name: "A", run: false });
		on(world.server, `for i = 1, 3 do game.ReplicatedStorage.RemoteEvent:FireAllClients(i) end`);
		world.run(0.5);
		on(client, `_G.seen = {} game.ReplicatedStorage.RemoteEvent.OnClientEvent:Connect(function(i) table.insert(_G.seen, i) end)`);
		world.run(0.1); okay(world);
		equal(lua(`return table.concat(_G.seen, " ")`, { world, machine: client }), ["1 2 3"]);
		equal(world.traffic.length, 3);
	},
	"unreliable drops above 1000 bytes": () => {
		const { world, on } = pair();
		world.join({ name: "A", scripted: true });
		on(world.server, `local u = game.ReplicatedStorage.UnreliableRemoteEvent u:FireAllClients(buffer.create(900)) u:FireAllClients(buffer.create(1100))`);
		equal([world.dropped.length, world.log.some((l) => l.kind === "unreliable")], [1, true]);
	},
	"remote functions answer and pass errors on": () => {
		const { world, on } = pair();
		const client = world.join({ name: "A", run: false });
		on(world.server, `game.ReplicatedStorage.RemoteFunction.OnServerInvoke = function(player, n) task.wait(0.1) return player.Name, n * 2 end`);
		equal(lua(`return game.ReplicatedStorage.RemoteFunction:InvokeServer(21)`, { world, machine: client }), ["A", 42]);
	},
	"wrong side and wrong direction are errors": () => {
		const { world, on } = pair();
		const client = world.join({ name: "A", run: false });
		on(client, `game.ReplicatedStorage.RemoteEvent:FireAllClients(1)`);
		on(world.server, `game.ReplicatedStorage.RemoteEvent:FireServer(1)`);
		equal(world.errors.length, 2);
	},
	"server edits after a join are recorded as leaks": () => {
		const { world, on } = pair();
		on(world.server, `Instance.new("Folder").Parent = workspace`);
		world.join({ name: "A", scripted: true });
		equal(world.leaks.length, 0);
		on(world.server, `local p = Instance.new("Part") p.Parent = workspace`);
		equal(world.leaks.length, 1);
	},
	"players appear on both sides, and leave": () => {
		const { world, on } = pair();
		on(world.server, `_G.log = {} local P = game.Players P.PlayerAdded:Connect(function(p) table.insert(_G.log, "+" .. p.Name) end) P.PlayerRemoving:Connect(function(p) table.insert(_G.log, "-" .. p.Name) end)`);
		const a = world.join({ name: "A", run: false }), b = world.join({ name: "B", run: false });
		equal(lua(`return #game.Players:GetPlayers(), game.Players.LocalPlayer.Name`, { world, machine: a }), [2, "A"]);
		world.leave(b);
		equal(lua(`return #game.Players:GetPlayers()`, { world, machine: a }), [1]);
		equal(lua(`return table.concat(_G.log, " ")`, { world, machine: world.server }), ["+A +B -B"]);
	},
	"input: keys, actions, clicks": () => {
		const { world, on } = pair();
		const client = world.join({ name: "A", run: false });
		on(client, `_G.log = {} local function log(s) table.insert(_G.log, s) end
			game:GetService("UserInputService").InputBegan:Connect(function(i, p) log(i.KeyCode.Name .. tostring(p)) end)
			game:GetService("ContextActionService"):BindAction("a", function(_, state) log(state.Name) end, false, Enum.KeyCode.E)
			local gui = Instance.new("ScreenGui") gui.Parent = game.Players.LocalPlayer.PlayerGui
			local b = Instance.new("TextButton") b.Name = "B" b.Size = UDim2.fromOffset(100, 50) b.Position = UDim2.fromOffset(200, 200) b.Parent = gui b.Activated:Connect(function() log("click") end)`);
		client.press("Q"); client.press("E");
		client.simulateClick(client.playerGui.find("ScreenGui.B"));
		client.touch(1, "Begin", 250, 280); client.touch(1, "End", 250, 280);
		okay(world);
		equal(lua(`return table.concat(_G.log, " ")`, { world, machine: client }), ["Qfalse Begin Etrue End click Unknowntrue click"]);
		near(client.localPlayer.children.length, 2, 0);
	},
};
