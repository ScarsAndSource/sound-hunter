// Writes the Roblox XML place format, version 4. Reference: https://dom.rojo.space/xml.html
import { createHash } from "node:crypto";
import { ENUMS, propertyType } from "./types.mjs";

const escapeText = (text) => text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
const escapeAttribute = (text) => escapeText(text).replace(/"/g, "&quot;");

// XML 1.0 has no way to write most control characters, so refuse them instead of writing a broken file.
function assertPrintable(text, where) {
  const bad = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/.exec(text);
  if (bad) throw new Error(`${where} contains character U+${bad[0].charCodeAt(0).toString(16).padStart(4, "0")}, which XML cannot hold`);
}

export function cdata(text) {
  return `<![CDATA[${text.replaceAll("]]>", "]]]]><![CDATA[>")}]]>`;
}

// The shortest decimal that reads back as the same 32-bit float.
export function float(value) {
  if (Number.isNaN(value)) return "NAN";
  if (value === Infinity) return "INF";
  if (value === -Infinity) return "-INF";
  const target = Math.fround(value);
  for (let digits = 1; digits <= 9; digits++) {
    const text = Number(target.toPrecision(digits));
    if (Math.fround(text) === target) return String(text);
  }
  return String(target);
}

function clockToTimeOfDay(hours) {
  const total = Math.round((((hours % 24) + 24) % 24) * 3600);
  return [Math.floor(total / 3600), Math.floor(total / 60) % 60, total % 60].map((n) => String(n).padStart(2, "0")).join(":");
}

function property(className, name, value, where) {
  // Rojo's explicit form: { "Bool": true }
  if (value !== null && typeof value === "object" && !Array.isArray(value)) value = Object.values(value)[0];
  if (className === "Lighting" && name === "ClockTime") {
    // ClockTime is a view of TimeOfDay, and only TimeOfDay is saved in place files.
    return property("Lighting", "TimeOfDay", clockToTimeOfDay(value), where);
  }
  const type = propertyType(className, name);
  const wrong = () => new Error(`${where}.${name}: ${JSON.stringify(value)} is not a ${type}`);
  const open = (tag) => `<${tag} name="${escapeAttribute(name)}">`;
  switch (type) {
    case "string":
      if (typeof value !== "string") throw wrong();
      assertPrintable(value, where);
      return `${open("string")}${escapeText(value)}</string>`;
    case "ProtectedString":
      if (typeof value !== "string") throw wrong();
      assertPrintable(value, where);
      return `${open("ProtectedString")}${cdata(value)}</ProtectedString>`;
    case "BinaryString":
      return `${open("BinaryString")}${Buffer.from(value).toString("base64")}</BinaryString>`;
    case "bool":
      if (typeof value !== "boolean") throw wrong();
      return `${open("bool")}${value}</bool>`;
    case "int":
      if (!Number.isInteger(value)) throw wrong();
      return `${open("int")}${value}</int>`;
    case "float":
      if (typeof value !== "number") throw wrong();
      return `${open("float")}${float(value)}</float>`;
    case "Color3":
    case "Vector3": {
      if (!Array.isArray(value) || value.length !== 3 || value.some((n) => typeof n !== "number")) throw wrong();
      const keys = type === "Color3" ? ["R", "G", "B"] : ["X", "Y", "Z"];
      return `${open(type)}${keys.map((key, i) => `<${key}>${float(value[i])}</${key}>`).join("")}</${type}>`;
    }
    default: {
      const items = type.startsWith("token:") && ENUMS[type.slice(6)];
      if (!items) throw new Error(`no writer for type ${type}`);
      const number = typeof value === "number" ? value : items[value];
      if (!Object.values(items).includes(number)) throw wrong();
      return `${open("token")}${number}</token>`;
    }
  }
}

// Depends only on the instance's place in the tree, so rebuilding without changes gives an identical file.
const referent = (path) => `RBX${createHash("md5").update(path).digest("hex").toUpperCase()}`;

function item(node, path, depth, out) {
  const pad = "\t".repeat(depth);
  out.push(`${pad}<Item class="${escapeAttribute(node.className)}" referent="${referent(path)}">`);
  out.push(`${pad}\t<Properties>`);
  const properties = { Name: node.name, ...node.properties };
  if (node.className === "Script" || node.className === "LocalScript") properties.Disabled ??= false;
  for (const name of Object.keys(properties).sort()) {
    out.push(`${pad}\t\t${property(node.className, name, properties[name], path)}`);
  }
  out.push(`${pad}\t</Properties>`);
  const used = new Map();
  for (const child of node.children) {
    const nth = used.get(child.name) ?? 0;
    used.set(child.name, nth + 1);
    item(child, `${path}/${child.name}${nth ? `#${nth}` : ""}`, depth + 1, out);
  }
  out.push(`${pad}</Item>`);
}

export function writePlace(root) {
  const out = ['<roblox version="4">'];
  for (const service of root.children) item(service, service.name, 1, out);
  out.push("</roblox>");
  return out.join("\n") + "\n";
}
