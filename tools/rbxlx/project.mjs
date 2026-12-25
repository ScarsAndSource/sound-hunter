// Turns a Rojo project file and its source folders into one instance tree, by the same naming rules as Rojo 7.
import { readFileSync, readdirSync, statSync, existsSync } from "node:fs";
import { basename, join, dirname, resolve } from "node:path";
import { SERVICES } from "./types.mjs";

const SCRIPT_SUFFIXES = [
  [".server", "Script"],
  [".client", "LocalScript"],
  ["", "ModuleScript"],
];

// "Main.client.luau" -> { name: "Main", className: "LocalScript" }, or null when the file is not a script.
export function classify(fileName) {
  const match = /^(.*)\.(luau|lua)$/.exec(fileName);
  if (!match) return null;
  for (const [suffix, className] of SCRIPT_SUFFIXES) {
    if (match[1].endsWith(suffix) && match[1].length > suffix.length) {
      return { name: match[1].slice(0, match[1].length - suffix.length), className };
    }
  }
  return null;
}

// Studio stores LF. A Windows checkout may hold CRLF, and a raw CR cannot survive an XML parser anyway.
export function readSource(path) {
  const text = new TextDecoder("utf-8", { fatal: true }).decode(readFileSync(path));
  return text.replace(/^\uFEFF/, "").replace(/\r\n?/g, "\n");
}

const byName = (a, b) => (a < b ? -1 : a > b ? 1 : 0);

function fromPath(path, name, warnings) {
  if (!existsSync(path)) {
    warnings.push(`missing path ${path}`);
    return { className: "Folder", name, properties: {}, children: [] };
  }
  if (statSync(path).isFile()) {
    const kind = classify(basename(path));
    if (!kind) throw new Error(`${path} is not a Luau script`);
    return { className: kind.className, name: name ?? kind.name, properties: { Source: readSource(path) }, children: [], file: path };
  }
  const node = { className: "Folder", name: name ?? basename(path), properties: {}, children: [] };
  const entries = readdirSync(path).filter((entry) => !entry.startsWith(".")).sort(byName);
  for (const entry of entries) {
    const full = join(path, entry);
    if (statSync(full).isDirectory()) {
      node.children.push(fromPath(full, entry, warnings));
      continue;
    }
    const kind = classify(entry);
    if (!kind) {
      warnings.push(`ignored ${full}`);
    } else if (kind.name === "init") {
      if (node.file) throw new Error(`${path} has more than one init script`);
      node.className = kind.className;
      node.properties = { Source: readSource(full) };
      node.file = full;
    } else {
      node.children.push(fromPath(full, undefined, warnings));
    }
  }
  const seen = new Set();
  for (const child of node.children) {
    if (seen.has(child.name)) warnings.push(`${path} has two children named ${child.name}`);
    seen.add(child.name);
  }
  return node;
}

function fromDescription(description, name, base, warnings) {
  let node;
  if (description.$path) {
    node = fromPath(resolve(base, description.$path), name, warnings);
    if (description.$className && node.className === "Folder") node.className = description.$className;
  } else {
    const className = description.$className ?? (SERVICES.has(name) ? name : null);
    if (!className) throw new Error(`${name} needs a $className or a $path`);
    node = { className, name, properties: {}, children: [] };
  }
  Object.assign(node.properties, description.$properties ?? {});
  for (const [key, value] of Object.entries(description)) {
    if (!key.startsWith("$")) node.children.push(fromDescription(value, key, base, warnings));
  }
  return node;
}

export function loadProject(projectPath) {
  const project = JSON.parse(readFileSync(projectPath, "utf8"));
  const warnings = [];
  const root = fromDescription(project.tree, project.name, dirname(resolve(projectPath)), warnings);
  if (root.className !== "DataModel") throw new Error("only place projects (a DataModel root) are supported");
  return { name: project.name, root, warnings };
}

export function* walk(node, path = node.name) {
  yield { node, path };
  for (const child of node.children) yield* walk(child, `${path}/${child.name}`);
}
