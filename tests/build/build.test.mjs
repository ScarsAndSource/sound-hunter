// Re-reads the generated place with an independent parser and compares it with the project and the source files.
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import { dirname, join, relative, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { buildPlace, ROOT } from "../../tools/build.mjs";
import { loadProject } from "../../tools/rbxlx/project.mjs";
import { float, writePlace } from "../../tools/rbxlx/write.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));

// A strict parser for the XML subset the format uses. Anything unexpected is an error.
export function parseXml(text) {
  let at = 0;
  const fail = (message) => {
    throw new Error(`${message} at line ${text.slice(0, at).split("\n").length}`);
  };
  const decode = (raw) => {
    if (/[<>]/.test(raw)) fail("raw angle bracket in text");
    return raw.replace(/&([^;\s]*);?/g, (all, name) => {
      const known = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'" }[name];
      if (!known || !all.endsWith(";")) fail(`bad entity ${all}`);
      return known;
    });
  };
  function element() {
    const open = /<([A-Za-z_][\w.-]*)((?:\s+[\w.-]+="[^"<]*")*)\s*(\/?)>/y;
    open.lastIndex = at;
    const match = open.exec(text);
    if (!match) fail("expected an element");
    at = open.lastIndex;
    const node = { tag: match[1], attributes: {}, children: [], text: "" };
    for (const [, key, value] of match[2].matchAll(/([\w.-]+)="([^"]*)"/g)) {
      if (key in node.attributes) fail(`duplicate attribute ${key}`);
      node.attributes[key] = decode(value);
    }
    if (match[3]) return node;
    for (;;) {
      if (at >= text.length) fail(`unclosed <${node.tag}>`);
      if (text.startsWith("<![CDATA[", at)) {
        const end = text.indexOf("]]>", at);
        if (end < 0) fail("unclosed CDATA");
        node.text += text.slice(at + 9, end);
        at = end + 3;
      } else if (text.startsWith("</", at)) {
        const close = `</${node.tag}>`;
        if (!text.startsWith(close, at)) fail(`expected ${close}`);
        at += close.length;
        return node;
      } else if (text[at] === "<") {
        node.children.push(element());
      } else {
        const next = text.indexOf("<", at);
        if (next < 0) fail("text after the last tag");
        node.text += decode(text.slice(at, next));
        at = next;
      }
    }
  }
  const root = element();
  if (text.slice(at).trim()) fail("content after the root element");
  return root;
}

const items = (node) => node.children.filter((child) => child.tag === "Item");
const properties = (item) => {
  const lists = item.children.filter((child) => child.tag === "Properties");
  assert.equal(lists.length, 1, "each Item has exactly one Properties");
  return lists[0].children;
};
const prop = (item, name) => properties(item).find((child) => child.attributes.name === name);
const nameOf = (item) => prop(item, "Name").text;
const find = (item, ...path) =>
  path.reduce((current, name) => {
    const next = items(current).find((child) => nameOf(child) === name);
    assert.ok(next, `no ${name} in the place`);
    return next;
  }, item);
function* all(item) {
  for (const child of items(item)) {
    yield child;
    yield* all(child);
  }
}

function sourceFiles(folder) {
  return readdirSync(folder).flatMap((entry) => {
    const full = join(folder, entry);
    if (statSync(full).isDirectory()) return sourceFiles(full);
    return /\.luau$/.test(entry) ? [full] : [];
  });
}

const inTemp = (fn) => {
  const folder = mkdtempSync(join(HERE, "tmp-"));
  try {
    return fn(folder);
  } finally {
    rmSync(folder, { recursive: true, force: true });
  }
};

const TAGS = {
  string: (n) => n.children.length === 0,
  ProtectedString: (n) => n.children.length === 0,
  bool: (n) => /^(true|false)$/.test(n.text),
  int: (n) => /^-?\d+$/.test(n.text),
  token: (n) => /^\d+$/.test(n.text),
  float: (n) => /^(-?\d+(\.\d+)?(e[+-]?\d+)?|-?INF|NAN)$/.test(n.text),
  Color3: (n) => n.children.map((c) => c.tag).join("") === "RGB" && n.children.every((c) => TAGS.float(c)),
  Vector3: (n) => n.children.map((c) => c.tag).join("") === "XYZ" && n.children.every((c) => TAGS.float(c)),
};

export default {
  "place is well formed, with legal items and unique referents": async () => {
    const root = parseXml(buildPlace().xml);
    assert.equal(root.tag, "roblox");
    assert.equal(root.attributes.version, "4");
    const seen = new Set();
    for (const item of all(root)) {
      const { class: className, referent } = item.attributes;
      assert.ok(className && referent && referent !== "null");
      assert.ok(!seen.has(referent), `duplicate referent ${referent}`);
      seen.add(referent);
      for (const child of properties(item)) {
        assert.ok(TAGS[child.tag], `unexpected property tag ${child.tag}`);
        assert.ok(TAGS[child.tag](child), `${className}.${child.attributes.name} is malformed`);
      }
    }
  },

  "every source file is in the place, unchanged, as the right class": async () => {
    const root = parseXml(buildPlace().xml);
    const mounts = {
      client: find(root, "StarterPlayer", "StarterPlayerScripts", "Client"),
      server: find(root, "ServerScriptService", "Server"),
      shared: find(root, "ReplicatedStorage", "Shared"),
    };
    const files = sourceFiles(join(ROOT, "src"));
    assert.ok(files.length > 10);
    for (const file of files) {
      const parts = relative(join(ROOT, "src"), file).split(sep);
      const mount = mounts[parts.shift()];
      assert.ok(mount, `${file} is outside the project`);
      const leaf = parts.pop();
      const [, base, suffix] = /^(.*?)(\.server|\.client)?\.luau$/.exec(leaf);
      const item = base === "init" ? find(mount, ...parts) : find(mount, ...parts, base);
      const expected = { ".server": "Script", ".client": "LocalScript" }[suffix] ?? "ModuleScript";
      assert.equal(item.attributes.class, expected, file);
      const onDisk = readFileSync(file, "utf8").replace(/\r\n?/g, "\n");
      assert.equal(prop(item, "Source").text, onDisk, file);
    }
    const scripts = [...all(root)].filter((item) => prop(item, "Source"));
    assert.equal(scripts.length, files.length);
  },

  "service settings use the right types and values": async () => {
    const root = parseXml(buildPlace().xml);
    const check = (service, name, tag, value) => {
      const found = prop(find(root, service), name);
      assert.ok(found, `${service}.${name} is missing`);
      assert.equal(found.tag, tag);
      if (value !== undefined) assert.equal(found.text, value);
    };
    check("Workspace", "StreamingEnabled", "bool", "false");
    check("Workspace", "FallenPartsDestroyHeight", "float", "-400");
    check("Lighting", "LightingStyle", "token", "0");
    check("Lighting", "TimeOfDay", "string", "00:00:00");
    check("Lighting", "Ambient", "Color3");
    check("Lighting", "Brightness", "float", "0");
    check("Players", "CharacterAutoLoads", "bool", "false");
    check("StarterPlayer", "EnableMouseLockOption", "bool", "false");
    for (const service of items(root)) assert.equal(service.attributes.class, nameOf(service));
    for (const item of all(root)) assert.ok(!["SpawnLocation", "Part"].includes(item.attributes.class));
  },

  "building twice gives the same bytes": async () => {
    assert.equal(buildPlace().xml, buildPlace().xml);
  },

  "init scripts, CRLF and CDATA endings survive": async () =>
    inTemp((folder) => {
      const tricky = 'local a = t[u[1]]>2 -- "]]>" & <b> \u00e9 \u{1F50A}\r\n\treturn a]]>]]>\n';
      mkdirSync(join(folder, "src/Thing"), { recursive: true });
      writeFileSync(join(folder, "src/Thing/init.luau"), tricky);
      writeFileSync(join(folder, "src/Thing/Child.server.luau"), "");
      writeFileSync(join(folder, "src/Thing.client.luau"), "print(1)");
      writeFileSync(
        join(folder, "p.json"),
        JSON.stringify({ name: "T", tree: { $className: "DataModel", ServerStorage: { Lib: { $path: "src" } } } }),
      );
      const root = parseXml(writePlace(loadProject(join(folder, "p.json")).root));
      const lib = find(root, "ServerStorage", "Lib");
      const [first, second] = items(lib).sort((a, b) => (a.attributes.class < b.attributes.class ? -1 : 1));
      assert.equal(first.attributes.class, "LocalScript");
      assert.equal(second.attributes.class, "ModuleScript");
      assert.equal(prop(second, "Source").text, tricky.replace("\r\n", "\n"));
      assert.equal(find(second, "Child").attributes.class, "Script");
      assert.notEqual(first.attributes.referent, second.attributes.referent);
    }),

  "an unknown property stops the build": async () => {
    const node = { className: "Lighting", name: "Lighting", properties: { Fogg: 1 }, children: [] };
    assert.throws(() => writePlace({ children: [node] }), /no XML type/);
    const wrong = { className: "Workspace", name: "Workspace", properties: { StreamingEnabled: "no" }, children: [] };
    assert.throws(() => writePlace({ children: [wrong] }), /not a bool/);
  },

  "floats are written with the digits a 32-bit float needs": async () => {
    assert.equal(float(3.33), "3.33");
    assert.equal(float(-400), "-400");
    assert.equal(float(1 / 3), "0.33333334");
    assert.equal(float(Infinity), "INF");
  },
};
