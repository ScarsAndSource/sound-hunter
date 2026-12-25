// The Roblox API as data: classes, members, defaults, enums. Also the static checks that only need this table.
import { SOURCE } from "./classes.mjs";
import { ENUMS } from "./enums.mjs";

export { ENUMS };

const FLAGS = { r: "readOnly", x: "noAccess", d: "deprecated" };

export const CLASSES = new Map();

function build() {
	const macros = {};
	let current = null;
	for (const line of SOURCE.split("\n")) {
		if (!line.trim()) continue;
		if (line[0] === "%") {
			const space = line.indexOf(" ");
			macros[line.slice(0, space)] = line.slice(space + 1);
			continue;
		}
		const header = /^(\w+) < (\S+)(.*)$/.exec(line);
		if (header) {
			const [, name, parentName, rest] = header;
			const parent = parentName === "-" ? null : CLASSES.get(parentName);
			if (parent === undefined) throw new Error(`class ${name}: unknown parent ${parentName}`);
			if (CLASSES.has(name)) throw new Error(`class ${name} is defined twice`);
			const tags = new Set(rest.trim().split(/\s+/));
			current = {
				name, parent,
				abstract: tags.has("abstract"),
				service: tags.has("service"),
				creatable: !tags.has("abstract") && !tags.has("service") && !tags.has("nocreate"),
				members: new Map(parent?.members),
				ancestors: new Set(parent?.ancestors).add(name),
			};
			CLASSES.set(name, current);
			continue;
		}
		const [kindToken, ...rest] = line.trim().split(/\s+/);
		const kind = { p: "property", m: "method", e: "event", cb: "callback" }[kindToken];
		if (!kind) throw new Error(`bad class table line: ${line}`);
		for (const token of rest.flatMap((t) => (macros[t] ? macros[t].split(" ") : [t]))) {
			const bang = token.lastIndexOf("!");
			const flags = bang >= 0 ? token.slice(bang + 1) : "";
			const body = bang >= 0 ? token.slice(0, bang) : token;
			const member = { kind, owner: current.name, readOnly: false, noAccess: false, deprecated: false };
			for (const flag of flags) member[FLAGS[flag]] = true;
			if (kind === "property") {
				const [, name, type, , text] = /^(\w+):([^=]+)(=(.*))?$/.exec(body);
				Object.assign(member, { name, type, text });
			} else member.name = body;
			current.members.set(member.name, member);
		}
	}
}
build();

export const getClass = (name) => CLASSES.get(name);
export const isA = (name, ancestor) => CLASSES.get(name)?.ancestors.has(ancestor) ?? false;
export const memberOf = (className, member) => CLASSES.get(className)?.members.get(member);

const LONG = {
	b: "boolean", n: "number", i: "number", s: "string", v3: "Vector3", v2: "Vector2", cf: "CFrame", c3: "Color3", u2: "UDim2", u1: "UDim",
	cs: "ColorSequence", ns: "NumberSequence", nr: "NumberRange", rect: "Rect", font: "Font", bc: "BrickColor", pp: "PhysicalProperties",
	pcp: "Path2DControlPoint", any: "any",
};
// "E.Material" -> "Enum.Material", "@Model" -> "Model"
export const typeLabel = (type) => LONG[type] ?? (type.startsWith("E.") ? `Enum.${type.slice(2)}` : type.slice(1));

function distance(a, b) {
	let row = Array.from({ length: b.length + 1 }, (_, i) => i);
	for (let i = 1; i <= a.length; i++) {
		const next = [i];
		for (let j = 1; j <= b.length; j++) next[j] = Math.min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
		row = next;
	}
	return row[b.length];
}
export function suggest(name, candidates) {
	let best = null;
	let bestDistance = 3;
	for (const candidate of candidates) {
		const d = distance(name.toLowerCase(), candidate.toLowerCase());
		if (d < bestDistance) [best, bestDistance] = [candidate, d];
	}
	return best ? ` (did you mean ${best}?)` : "";
}

export { checkAst } from "./check.mjs";
