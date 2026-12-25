// Static API checks on a Luau AST: class names, enums, services, and property names where the class is certain.
import { CLASSES, ENUMS, memberOf, suggest, typeLabel } from "./api.mjs";

const isName = (node, name) => node?.type === "Name" && node.name === name;
const strip = (node) => { while (node?.type === "Paren" || node?.type === "Cast") node = node.expr; return node; };
const text = (node) => { node = strip(node); return node?.type === "String" ? node.value : undefined; };
const indexKey = (node) => (node?.type !== "Index" ? undefined : typeof node.name === "string" ? node.name : typeof node.key === "string" ? node.key : text(node.key ?? node.index));
const objectOf = (node) => node.object ?? node.base ?? node.obj ?? node.expr;

// Constructors whose result can be compared with a property type.
const LIBRARY_TYPES = { Vector3: "v3", Vector2: "v2", CFrame: "cf", Color3: "c3", UDim2: "u2", UDim: "u1", ColorSequence: "cs", NumberSequence: "ns", NumberRange: "nr", Rect: "rect", Font: "font", BrickColor: "bc" };
const CONSTRUCTORS = /^(new|from\w+|lookAt|lookAlong|Angles|zero|one|identity|[xyz]Axis)$/;

function literalType(node) {
	node = strip(node);
	if (!node) return undefined;
	if (node.type === "True" || node.type === "False") return "b";
	if (node.type === "Number") return "n";
	if (node.type === "String" || node.type === "Interpolated") return "s";
	if (node.type === "Table") return "table";
	const callee = node.type === "Call" ? strip(node.func ?? node.callee ?? node.fn) : node;
	if (callee?.type === "Index") {
		const base = strip(objectOf(callee));
		if (base?.type === "Name" && LIBRARY_TYPES[base.name] && CONSTRUCTORS.test(indexKey(callee) ?? "")) return LIBRARY_TYPES[base.name];
		if (base?.type === "Index" && isName(strip(objectOf(base)), "Enum")) return `E.${indexKey(base)}`;
	}
	return undefined;
}
function accepts(type, got) {
	if (type === "any" || got === undefined) return true;
	if (type === "i") return got === "n";
	if (type.startsWith("@")) return false;
	if (type.startsWith("E.") && (got === "s" || got === "n")) return true; // names and values convert
	if (type === "s" && got === "n") return true;
	return type === got;
}

export function checkAst(ast, filename) {
	const found = [];
	const report = (node, severity, rule, message) => found.push({ filename, line: node.line, column: node.col ?? node.column ?? 1, severity, rule, message });

	function checkClass(node, name) {
		const info = CLASSES.get(name);
		if (!info) return report(node, "error", "unknown-class", `Unknown class "${name}"${suggest(name, CLASSES.keys())}`);
		if (!info.creatable) return report(node, "error", "unknown-class", `Instance.new cannot create a "${name}"`);
		return info;
	}
	function checkProperty(node, className, name, value) {
		if (name === undefined || !CLASSES.has(className)) return;
		const member = memberOf(className, name);
		if (!member) return report(node, "error", "unknown-property", `${name} is not a property of ${className}${suggest(name, CLASSES.get(className).members.keys())}`);
		if (member.kind === "callback") return;
		if (member.kind !== "property") return report(node, "error", "unknown-property", `${className}.${name} is a ${member.kind}, not a property`);
		if (member.readOnly) return report(node, "error", "read-only-property", `${className}.${name} is read-only`);
		if (member.noAccess) return report(node, "error", "no-script-access", `${className}.${name} cannot be set by scripts`);
		if (member.deprecated) report(node, "warning", "deprecated-property", `${className}.${name} is deprecated`);
		const got = literalType(value);
		if (!accepts(member.type, got)) report(value, "error", "wrong-type", `${className}.${name} expects ${typeLabel(member.type)}, got ${got === "table" ? "table" : typeLabel(got)}`);
	}
	function checkProps(className, table) {
		if (table?.type !== "Table") return;
		for (const item of table.items) {
			const key = item.kind === "list" ? undefined : text(item.key);
			if (key !== undefined) checkProperty(item.key, className, key, item.value);
		}
	}
	// `local part = Instance.new("Part")` makes later `part.X = v` in the same function checkable, until `part` is reassigned.
	const scopes = [new Map()];
	const lookup = (name) => { for (let i = scopes.length - 1; i >= 0; i--) if (scopes[i].has(name)) return scopes[i].get(name); return undefined; };
	const classOf = (node) => {
		node = strip(node);
		if (node?.type !== "Call" && node?.type !== "MethodCall") return undefined;
		const callee = strip(node.func ?? node.callee ?? node.fn);
		const args = node.args ?? [];
		if (callee?.type === "Index" && indexKey(callee) === "new" && (isName(strip(objectOf(callee)), "Instance") || isName(strip(objectOf(callee)), "Kit"))) return text(args[0]);
		if (callee?.type === "Index" && indexKey(callee) === "New" && isName(strip(objectOf(callee)), "Kit")) return text(args[0]);
		return undefined;
	};

	function visitCall(node) {
		const args = node.args ?? [];
		const method = node.type === "MethodCall" ? (node.method ?? node.name) : node.method;
		if (method === "GetService" || method === "FindService") {
			const name = text(args[0]);
			if (name !== undefined && !CLASSES.get(name)?.service) report(args[0], "error", "unknown-service", `Unknown service "${name}"${suggest(name, [...CLASSES.values()].filter((c) => c.service).map((c) => c.name))}`);
			return;
		}
		if ((method === "IsA" || method === "FindFirstChildOfClass" || method === "FindFirstChildWhichIsA" || method === "FindFirstAncestorOfClass" || method === "FindFirstAncestorWhichIsA") && text(args[0]) !== undefined) {
			const name = text(args[0]);
			if (!CLASSES.has(name)) report(args[0], "error", "unknown-class", `Unknown class "${name}"${suggest(name, CLASSES.keys())}`);
			return;
		}
		const callee = strip(node.func ?? node.callee ?? node.fn);
		if (callee?.type !== "Index") return;
		const base = strip(objectOf(callee));
		const key = indexKey(callee);
		const name = text(args[0]);
		if (isName(base, "Instance") && key === "new" && name !== undefined) {
			checkClass(args[0], name);
			if (args.length > 1) report(args[1], "warning", "deprecated-parent-argument", "Set Parent last instead of passing it to Instance.new");
		} else if (isName(base, "Kit") && key === "New" && name !== undefined) {
			if (checkClass(args[0], name)) checkProps(name, strip(args[1]));
		}
	}

	function visit(node) {
		if (!node || typeof node !== "object") return;
		if (Array.isArray(node)) { for (const child of node) visit(child); return; }
		const opens = node.type === "Function" || node.type === "Do" || node.type === "While" || node.type === "Repeat" || node.type === "NumericFor" || node.type === "GenericFor" || node.type === "If";
		if (opens) scopes.push(new Map());
		if (node.type === "Function") for (const param of node.params ?? []) scopes.at(-1).set(param.name, null);
		if (node.type === "Call" || node.type === "MethodCall") visitCall(node);
		if (node.type === "Index") {
			const base = strip(objectOf(node));
			const key = indexKey(node);
			if (isName(base, "Enum") && key !== undefined && !ENUMS[key] && key !== "GetEnums") report(node, "error", "unknown-enum", `Unknown enum "Enum.${key}"${suggest(key, Object.keys(ENUMS))}`);
			if (base?.type === "Index" && isName(strip(objectOf(base)), "Enum") && key !== undefined) {
				const items = ENUMS[indexKey(base)];
				if (items && !(key in items) && !/^(GetEnumItems|FromName|FromValue)$/.test(key)) report(node, "error", "unknown-enum", `Unknown enum item "Enum.${indexKey(base)}.${key}"${suggest(key, Object.keys(items))}`);
			}
		}
		for (const [key, child] of Object.entries(node)) {
			if (key === "type" || key === "annotation" || key === "generics" || key === "returns" || !child || typeof child !== "object") continue;
			visit(child);
		}
		if (node.type === "Local") node.vars.forEach((variable, i) => scopes.at(-1).set(variable.name, classOf(node.exprs[i]) ?? null));
		if (node.type === "Assign") {
			node.targets.forEach((target, i) => {
				if (target.type === "Name") {
					for (let s = scopes.length - 1; s >= 0; s--) if (scopes[s].has(target.name)) { scopes[s].set(target.name, null); break; }
				}
				if (target.type !== "Index") return;
				const base = strip(objectOf(target));
				const className = base?.type === "Name" ? lookup(base.name) : undefined;
				if (className) checkProperty(target, className, indexKey(target), node.exprs[i]);
			});
		}
		if (opens) scopes.pop();
	}
	visit(ast.body);
	return found;
}
