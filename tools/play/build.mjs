// node tools/play/build.mjs   Writes play/index.html: the real game, server, bots and client, running in a browser.
// The game's Luau is used as it is. Only a few numbers in Config are shortened, so that a round fits in three minutes.
import { mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { loadProject, walk } from "../rbxlx/project.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(HERE, "../..");

// ---- the game ----
const { root } = loadProject(join(ROOT, "default.project.json"));
const swap = (text, from, to) => { if (!text.includes(from)) throw new Error(`the source no longer contains: ${from}`); return text.replace(from, to); };
const SHORT = {
  "src/shared/Config.luau": [["Lobby = 20,", "Lobby = 9,"], ["LobbyRematch = 6,", "LobbyRematch = 5,"], ["Hunt = 270,", "Hunt = 170,"], ["Silence = 45,", "Silence = 30,"], ["SleepTime = 45,", "SleepTime = 20,"]],
  "src/client/Controllers/Audio.luau": [],
};
// Sounds without a recording of their own borrow the nearest one.
const BORROW = { Squeak: "step_tile", Boot: "step_wood", Claw: "ui_tick" };
for (const { node } of walk(root)) {
  if (!node.file) continue;
  node.file = relative(ROOT, node.file).replaceAll("\\", "/");
  let source = node.properties.Source;
  for (const [from, to] of SHORT[node.file] ?? []) source = swap(source, from, to);
  if (node.file.endsWith("/Audio.luau")) {
    source = source.replace(/Audio\.Uploaded = \{([\s\S]*?)\n\}/, (_, body) => `Audio.Uploaded = {${body.replace(/(\w+) = 0/g, '$1 = "$1"')}\n\t${Object.keys(BORROW).map((name) => `${name} = "${name}"`).join(", ")},\n}`);
  }
  node.properties.Source = source;
}

// ---- the engine: ES modules folded into one script. No cycles, so each becomes a function that runs once ----
const SHIMS = {
  "node:vm": `const Script = class { constructor(text) { this.text = text; } runInThisContext() { return (0, eval)(this.text); } }; export default { Script };`,
  "node:path": `export const join = (...p) => p.join("/"); export const resolve = (...p) => ""; export const dirname = () => ""; export const relative = (a, b) => b; export const basename = (p) => p.split("/").pop();`,
  "node:url": `export const fileURLToPath = () => "";`,
  "node:fs": `const none = () => { throw new Error("there are no files here"); }; export { none as readFileSync, none as readdirSync, none as statSync }; export const existsSync = () => false;`,
};
const modules = new Map();
const order = [];
const names = (list) => list.split(",").map((s) => s.trim()).filter(Boolean).map((s) => s.split(/\s+as\s+/));
function add(id) {
  if (modules.has(id)) { if (!modules.get(id).code) throw new Error(`circular import of ${id}`); return modules.get(id); }
  const entry = { id, name: `M${modules.size}` };
  modules.set(id, entry);
  let code = SHIMS[id] ?? (id.endsWith("check.mjs") ? "export const checkAst = () => [];" : readFileSync(id, "utf8")); // the source checker is not needed to play
  if (id.endsWith("services.mjs")) code = swap(code, "const soundLength = (s) => {", "const soundLength = (s) => { const known = globalThis.simSoundLength?.(s); if (known) return known;");
  code = code.replaceAll("import.meta.url", '""');
  const exported = [];
  const from = (spec) => add(spec.startsWith("node:") ? spec : resolve(dirname(id), spec)).name;
  code = code.replace(/^export\s+\*\s+from\s+["'](.+?)["'];?/gm, (_, spec) => { exported.push(`...Object.getOwnPropertyDescriptors(${from(spec)})`); return ""; });
  code = code.replace(/^export\s*\{([^}]*)\}\s*from\s+["'](.+?)["'];?/gm, (_, list, spec) => { const m = from(spec); for (const [a, b] of names(list)) exported.push(`${b ?? a}: { enumerable: true, get: () => ${m}.${a} }`); return ""; });
  code = code.replace(/^import\s+\*\s+as\s+(\w+)\s+from\s+["'](.+?)["'];?/gm, (_, as, spec) => `const ${as} = ${from(spec)};`);
  code = code.replace(/^import\s*\{([^}]*)\}\s*from\s+["'](.+?)["'];?/gm, (_, list, spec) => `const { ${names(list).map(([a, b]) => (b ? `${a}: ${b}` : a)).join(", ")} } = ${from(spec)};`);
  code = code.replace(/^import\s+(\w+)\s+from\s+["'](.+?)["'];?/gm, (_, as, spec) => `const ${as} = ${from(spec)}.default;`);
  code = code.replace(/^import\s+["'](.+?)["'];?/gm, (_, spec) => { from(spec); return ""; });
  code = code.replace(/^(\s*|.*;\s*)export\s*\{([^}]*)\};?/gm, (_, before, list) => { for (const [a, b] of names(list)) exported.push(`${b ?? a}: { enumerable: true, get: () => ${a} }`); return before; });
  code = code.replace(/(^|;\s*)export\s+default\s+/gm, (_, before) => { exported.push("default: { enumerable: true, get: () => $default }"); return `${before}const $default = `; });
  code = code.replace(/(^|;\s*)export\s+((?:async\s+)?(?:function\*?|class|const|let|var))\s+(\w+)/gm, (_, before, kind, name) => { exported.push(`${name}: { enumerable: true, get: () => ${name} }`); return `${before}${kind} ${name}`; });
  if (/^(import|export)\s/m.test(code)) throw new Error(`${id}: ${/^(import|export)\s.*/m.exec(code)[0]}`);
  entry.code = `// ${id.startsWith("node:") ? id : relative(ROOT, id).replaceAll("\\", "/")}\nconst ${entry.name} = (() => {\n${code}\nreturn Object.defineProperties({}, { ${exported.join(", ")} });\n})();`;
  order.push(entry);
  return entry;
}
add(join(HERE, "main.mjs"));

// ---- sound ----
const audio = {};
for (const name of readdirSync(join(ROOT, "assets/audio")).filter((f) => f.endsWith(".ogg")).map((f) => f.slice(0, -4))) {
  audio[name] = readFileSync(join(ROOT, "assets/audio", `${name}.ogg`)).toString("base64");
}

const safe = (text) => text.replace(/<\/(script)/gi, "<\\/$1").replace(/<!--/g, "<\\!--");
const json = (value) => JSON.stringify(value).replace(/</g, "\\u003c");
const html = readFileSync(join(HERE, "page.html"), "utf8")
  .replace("/*DATA*/", () => `globalThis.GAME = ${json(root)}; globalThis.AUDIO = ${json(audio)}; globalThis.BORROW = ${json(BORROW)};`)
  .replace("/*CODE*/", () => safe(`"use strict";\nglobalThis.process ??= { memoryUsage: () => ({ heapUsed: 0 }) };\nglobalThis.Buffer ??= { byteLength: (s) => new TextEncoder().encode(s).length };\n${order.map((m) => m.code).join("\n")}`));
mkdirSync(join(ROOT, "play"), { recursive: true });
writeFileSync(join(ROOT, "play/index.html"), html);
console.log(`play/index.html: ${order.length} modules, ${(html.length / 1048576).toFixed(1)} MB`);
