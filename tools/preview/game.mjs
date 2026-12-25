// One player on a stand-in server: the real client scripts, fed by the scene scripts instead of a real round.
import { World } from "../roblox/index.mjs";
import { CLIENT_PRELUDE, SERVER_BOOT, SERVER_PRELUDE } from "./scenes.mjs";
import { list, plain, vec3 } from "./snapshot.mjs";

export function bootGame({ width, height, touch }) {
  const world = new World({ seed: 7, studio: true, record: false });
  const server = world.startServer({ run: false });
  const run = (machine, source, name) => {
    const state = { done: false };
    machine.scheduler.runThen(machine.vm.compile(source, name), [], () => (state.done = true), (error) => {
      state.done = true;
      machine.reportError(error);
    });
    machine.scheduler.flushDeferred();
    return state;
  };
  run(server, SERVER_BOOT, "preview/boot");
  const client = world.join({ name: "Mothwing", device: touch ? "Touch" : "Keyboard", viewport: [width, height] });
  world.run(0.5);
  return {
    world,
    client(code) {
      const state = run(client, `${CLIENT_PRELUDE}\n${code}`, "preview/client");
      world.runUntil(() => state.done, { timeout: 90, what: "the client part of the scene" });
    },
    server: (code) => run(server, `${SERVER_PRELUDE}\n${code}`, "preview/scene"),
    advance: (seconds) => world.run(seconds),
    playerGui: client.localPlayer.findChild("PlayerGui"),
    workspace: client.workspace,
    lighting: client.service("Lighting"),
    messages() {
      const seen = new Map();
      const add = (text) => seen.set(text, (seen.get(text) ?? 0) + 1);
      for (const entry of world.errors) add(`${entry.machine} error: ${entry.message}`);
      for (const entry of world.log) if (entry.level === "warn" || entry.level === "engine") add(`${entry.machine} ${entry.level}: ${entry.text}`);
      return [...seen].map(([text, count]) => (count > 1 ? `${text} (x${count})` : text));
    },
  };
}

const MAP_CODE = (id) => `
local MapKit = require(game:GetService("ReplicatedStorage").Shared.MapKit)
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
local data = MapKit.Get("${id}")
return data, MapKit.Segments(data, Config.Echo.SegmentLength)`;

export function readMap(id) {
  const world = new World({ record: false });
  const server = world.startServer({ run: false });
  const [data, segments] = server.vm.call(server.vm.compile(MAP_CODE(id), "preview/map"), []);
  const at = (table, key) => table.get(key);
  const rows = (key) => list(at(data, key) ?? undefined);
  const point = (value) => vec3(value);
  return {
    name: at(data, "name"),
    bounds: { min: point(at(at(data, "bounds"), "min")), max: point(at(at(data, "bounds"), "max")) },
    boxes: rows("boxes").map((box, i) => ({
      index: i + 1, cf: plain(at(box, "cf")), size: point(at(box, "size")), shape: at(box, "shape"), surface: at(box, "surface"),
      kind: at(box, "kind"), lit: plain(at(box, "lit")) ?? [0.6, 0.6, 0.6], outline: at(box, "outline"),
    })),
    spawns: rows("spawns").map((cf) => plain(cf)),
    pickups: rows("pickups").map(point), bottles: rows("bottles").map(point), circles: rows("circles").map(point), nodes: rows("nodes").map(point),
    den: point(at(data, "den")),
    hazards: rows("hazards").map((h) => ({ kind: at(h, "kind"), pos: point(at(h, "pos")), trigger: at(h, "trigger") })),
    links: rows("links").map((link) => list(link)),
    rooms: rows("rooms").map((room) => ({ name: at(room, "name"), min: point(at(room, "min")), max: point(at(room, "max")) })),
    segments: list(segments).map((s) => ({ a: point(at(s, "a")), b: point(at(s, "b")), hazard: at(s, "hazard") === true })),
  };
}
