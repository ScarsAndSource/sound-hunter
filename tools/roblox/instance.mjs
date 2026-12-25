// Instance: strict properties, tree, attributes, tags, cloning. Class-specific behaviour is registered by the other modules.
import { Userdata, LuaTable, hostFn, fail, YIELD, isFunction, luaTypeOf } from "./vm.mjs";
import { CLASSES, memberOf, suggest, typeLabel } from "./api.mjs";
import {
	Vector3, Vector2, CFrame, Color3, UDim, UDim2, Rect, Font, NumberRange, NumberSequence, ColorSequence, BrickColor, PhysicalProperties, Path2DControlPoint,
	EnumItem, Enum, enumItem, fontFromEnum, listToTable, FONT_FAMILIES,
} from "./datatypes.mjs";
import { Signal } from "./signal.mjs";

const TYPES = { v3: Vector3, v2: Vector2, cf: CFrame, c3: Color3, u2: UDim2, u1: UDim, rect: Rect, font: Font, nr: NumberRange, ns: NumberSequence, cs: ColorSequence, bc: BrickColor, pp: PhysicalProperties, pcp: Path2DControlPoint };
const f32 = Math.fround;
const numbers = (text) => (text ?? "").split(",").filter(Boolean).map((v) => (v === "inf" ? Infinity : Number(v)));

function defaultValue(member) {
	const { type, text } = member;
	switch (type) {
		case "b": return text === "true";
		case "n": return f32(text === "inf" ? Infinity : Number(text ?? 0));
		case "i": return Number(text ?? 0);
		case "s": return text ?? "";
		case "v3": return new Vector3(...numbers(text));
		case "v2": return new Vector2(...numbers(text));
		case "cf": return new CFrame(...numbers(text));
		case "c3": return new Color3(...numbers(text).map((v) => v / 255));
		case "u2": return new UDim2(...numbers(text));
		case "u1": return new UDim(...numbers(text));
		case "rect": return new Rect();
		case "font": return fontFromEnum(enumItem("Font", "Legacy"));
		case "nr": return new NumberRange(...numbers(text));
		case "ns": return NumberSequence.constant(Number(text ?? 0));
		case "cs": return ColorSequence.constant(new Color3(...numbers(text).map((v) => v / 255)));
		case "bc": return BrickColor.named("Medium stone grey");
	}
	if (type.startsWith("E.")) return enumItem(type.slice(2), text);
	return undefined;
}

// Per class: defaults and the merged behaviour tables of all ancestors.
const runtime = new Map();
const behaviours = new Map(); // className -> { get, set, changed, methods, created }
export function behave(className, table) {
	const entry = behaviours.get(className) ?? { get: {}, set: {}, changed: {}, methods: {} };
	for (const kind of ["get", "set", "changed"]) Object.assign(entry[kind], table[kind]);
	for (const [name, fn] of Object.entries(table.methods ?? {})) {
		entry.methods[name] = hostFn(name, (args, vm, thread) => {
			const inst = args[0];
			if (!(inst instanceof Instance)) fail(`Expected ':' not '.' calling member function ${name}`);
			if (!inst.isA(className)) fail(`Expected a ${className} calling ${name}, got ${inst.className}`);
			return fn(inst, args.slice(1), thread, vm);
		});
	}
	for (const name of Object.keys(table.methods ?? {})) if (!memberOf(className, name)) throw new Error(`behaviour ${className}.${name} is not in the API table`);
	if (table.created) entry.created = table.created;
	behaviours.set(className, entry);
	runtime.clear();
}
export function runtimeOf(className) {
	let rc = runtime.get(className);
	if (rc) return rc;
	const info = CLASSES.get(className);
	const chain = [];
	for (let c = info; c; c = c.parent) chain.unshift(c.name);
	rc = { info, members: info.members, defaults: Object.create(null), get: Object.create(null), set: Object.create(null), changed: Object.create(null), methods: Object.create(null), created: [] };
	for (const member of info.members.values()) if (member.kind === "property") rc.defaults[member.name] = defaultValue(member);
	for (const name of chain) {
		const entry = behaviours.get(name);
		if (!entry) continue;
		Object.assign(rc.get, entry.get); Object.assign(rc.set, entry.set); Object.assign(rc.changed, entry.changed); Object.assign(rc.methods, entry.methods);
		if (entry.created) rc.created.push(entry.created);
	}
	rc.isGui = info.ancestors.has("GuiBase2d") || info.ancestors.has("UIComponent");
	rc.isPart = info.ancestors.has("BasePart");
	runtime.set(className, rc);
	return rc;
}

const NO_CLAMP = [];
const CLAMPS = {
	"Light.Range": [0, 60], "PointLight.Range": [0, 60], "SpotLight.Range": [0, 60], "SurfaceLight.Range": [0, 60], "SpotLight.Angle": [0, 180], "SurfaceLight.Angle": [0, 180],
	"Camera.FieldOfView": [1, 120], "Sound.Volume": [0, 10], "SoundGroup.Volume": [0, 10], "Sound.PlaybackSpeed": [0, 100],
};

export function coerce(member, value, owner) {
	const { type } = member;
	const wrong = () => fail(`Unable to assign property ${member.name}. ${typeLabel(type)} expected, got ${value === undefined ? "nil" : luaTypeOf(value)}`);
	switch (type) {
		case "n": {
			if (typeof value !== "number") return typeof value === "string" && value.trim() !== "" && !Number.isNaN(Number(value)) ? f32(Number(value)) : wrong();
			const clamp = (member.clamp ??= CLAMPS[`${member.owner}.${member.name}`] ?? NO_CLAMP);
			if (value !== value) owner?.machine.engineWarn("nan", `${owner.className}.${member.name} was set to NaN`);
			return clamp !== NO_CLAMP ? f32(Math.min(clamp[1], Math.max(clamp[0], value))) : member.owner === "NumberValue" ? value : f32(value);
		}
		case "i":
			if (typeof value !== "number") return wrong();
			return Number.isFinite(value) ? Math.trunc(value) : wrong();
		case "b": return typeof value === "boolean" ? value : wrong();
		case "s": return typeof value === "string" ? value : typeof value === "number" ? String(value) : value === undefined ? wrong() : wrong();
		case "any": return value;
	}
	if (type[0] === "@") {
		if (value === undefined) return undefined;
		if (!(value instanceof Instance)) return wrong();
		if (!value.isA(type.slice(1))) return fail(`Unable to assign property ${member.name}. ${type.slice(1)} expected, got ${value.className}`);
		return value;
	}
	if (type.startsWith("E.")) {
		const name = type.slice(2);
		if (value instanceof EnumItem) return value.type.name === name ? value : fail(`Unable to assign property ${member.name}. Enum.${name} expected, got Enum.${value.type.name}`);
		const enumType = Enum.types.get(name);
		const item = typeof value === "string" ? enumType.items.get(value) : typeof value === "number" ? enumType.byValue.get(value) : wrong();
		return item ?? fail(`Unable to assign property ${member.name}. Invalid value "${value}" for enum ${name}`);
	}
	const Class = TYPES[type];
	if (value instanceof Class) {
		if (type === "cf" || type === "v3") {
			if (value.x !== value.x || value.y !== value.y || value.z !== value.z || value.r00 !== value.r00 && type === "cf") owner?.machine.engineWarn("nan", `${owner.className}.${member.name} was set to NaN (${owner.fullName()})`);
		}
		return value;
	}
	if (type === "pp" && value === undefined) return undefined;
	return wrong();
}

// Interface properties that cannot move anything, so cached geometry stays valid.
const COSMETIC = new Set("BackgroundColor3 BackgroundTransparency BorderColor3 TextColor3 TextTransparency TextStrokeColor3 TextStrokeTransparency ImageColor3 ImageTransparency ZIndex Rotation Active Selectable Color Transparency Thickness Offset GroupColor3 GroupTransparency ScrollBarImageTransparency ScrollBarImageColor3 MaxVisibleGraphemes".split(" "));

let nextId = 1;

export class Instance extends Userdata {
	constructor(machine, className) {
		super();
		this.machine = machine;
		this.rc = runtimeOf(className);
		this.className = className;
		this.name = className;
		this.p = Object.create(this.rc.defaults);
		this.parent = null;
		this.children = [];
		this.id = nextId++;
		this.signals = null; // Map, created on demand
		this.attributes = null;
		this.tags = null;
		this.callbacks = null;
		this.destroyed = false;
		this.childWaiters = null;
		this.nameIndex = null;
		this.inTree = false; // under this machine's DataModel
		for (const created of this.rc.created) created(this);
	}
	get luaTypeName() { return "Instance"; }
	luaToString() { return this.name; }
	isA(name) { return this.rc.info.ancestors.has(name); }
	fullName() { return this.parent && this.parent !== this.machine.game ? `${this.parent.fullName()}.${this.name}` : this.name; }

	// ------------------------------------------------ properties
	get(name) {
		const getter = this.rc.get[name];
		if (getter) return getter(this);
		if (name === "Name") return this.name;
		if (name === "Parent") return this.parent ?? undefined;
		if (name === "ClassName") return this.className;
		return this.p[name];
	}
	// Engine-side write: no read-only or type check.
	setRaw(name, value) {
		const old = this.p[name];
		if (same(old, value)) return false;
		this.p[name] = value;
		this.changed(name);
		return true;
	}
	// Script-side write.
	set(name, value) {
		const member = this.rc.members.get(name);
		if (!member) fail(`${name} is not a valid member of ${this.className} "${this.fullName()}"${suggest(String(name), this.rc.members.keys())}`);
		if (member.kind === "callback") { (this.callbacks ??= {})[name] = value; this.rc.changed[name]?.(this, value); return; }
		if (member.kind !== "property") fail(`${name} cannot be assigned to: it is a ${member.kind} of ${this.className}`);
		if (member.readOnly) fail(`Unable to assign property ${name}. Property is read only`);
		if (member.noAccess) fail(`The current thread cannot write '${name}' (lacking capability RobloxScript)`);
		if (member.deprecated) this.machine.engineWarn("deprecated", `${this.className}.${name} is deprecated`);
		if (name === "Parent") { if (value !== undefined && !(value instanceof Instance)) fail(`Unable to assign property Parent. Instance expected, got ${luaTypeOf(value)}`); this.setParent(value ?? null); return; }
		const converted = coerce(member, value, this);
		if (name === "Name") {
			if (converted === this.name) return;
			this.name = converted;
			if (this.parent) this.parent.nameIndex = null;
			this.changed("Name");
			return;
		}
		const setter = this.rc.set[name];
		if (setter) { setter(this, converted); return; }
		if (same(this.p[name], converted)) return;
		this.p[name] = converted;
		this.changed(name, true);
	}
	changed(name) {
		if (this.rc.isGui && !COSMETIC.has(name)) this.machine.layoutVersion++;
		this.rc.changed[name]?.(this, this.p[name]);
		if (this.signals) {
			this.signals.get(`#${name}`)?.fire([]);
			this.signals.get("Changed")?.fire(this.isA("ValueBase") && name === "Value" ? [this.p.Value] : [name]);
		}
	}
	signal(name) {
		this.signals ??= new Map();
		let signal = this.signals.get(name);
		if (!signal) this.signals.set(name, signal = new Signal(this.machine, name, { queueUntilConnected: this.className === "RemoteEvent" && name.startsWith("On") }));
		return signal;
	}
	fireEvent(name, ...args) { this.signals?.get(name)?.fire(args); }
	hasListeners(name) { return this.signals?.get(name)?.used ?? false; }

	luaIndex(key) {
		const member = this.rc.members.get(key);
		if (member) {
			if (member.kind === "property") {
				if (member.noAccess) fail(`The current thread cannot read '${key}' (lacking capability RobloxScript)`);
				return this.get(key);
			}
			if (member.kind === "method") return this.rc.methods[key] ?? fail(`simulator: ${this.className}:${key} is not implemented`);
			if (member.kind === "event") { this.machine.checkEvent(this, key); return this.signal(key); }
			return this.callbacks?.[key] ?? fail(`${key} is a callback member of ${this.className}; you can only set the callback value, get is not available`);
		}
		const child = this.findChild(key);
		if (child) return child;
		return fail(`${String(key)} is not a valid member of ${this.className} "${this.fullName()}"${typeof key === "string" ? suggest(key, this.rc.members.keys()) : ""}`);
	}
	luaNewIndex(key, value) { this.set(key, value); }

	// ------------------------------------------------ tree
	findChild(name) {
		if (this.children.length < 12) {
			for (const child of this.children) if (child.name === name) return child;
			return undefined;
		}
		if (!this.nameIndex) {
			this.nameIndex = new Map();
			for (const child of this.children) if (!this.nameIndex.has(child.name)) this.nameIndex.set(child.name, child);
		}
		return this.nameIndex.get(name);
	}
	find(path) { return path.split(/[./]/).reduce((node, name) => node?.findChild(name), this); }
	*descendants() { for (const child of this.children) { yield child; yield* child.descendants(); } }
	allDescendants(out = []) { for (const child of this.children) { out.push(child); child.allDescendants(out); } return out; }
	isDescendantOf(other) { for (let node = this.parent; node; node = node.parent) if (node === other) return true; return false; }
	setParent(parent) {
		if (parent === this.parent) return;
		if (this.destroyed) fail(`The Parent property of ${this.name} is locked, current parent: NULL, new parent ${parent?.name}`);
		if (this.rc.info.service || this === this.machine.game) fail(`The Parent property of ${this.name} is locked`);
		if (parent === this) fail(`Attempt to set ${this.fullName()} as its own parent`);
		if (parent?.isDescendantOf(this)) fail(`Attempt to set parent of ${this.fullName()} to ${parent.fullName()} would result in circular reference`);
		if (parent && parent.machine !== this.machine) throw new Error("simulator: instances of different machines were mixed");
		this.attach(parent);
	}
	attach(parent) {
		const old = this.parent;
		if (old) {
			if (old.signals?.size || this.hasAncestorListeners(old, "DescendantRemoving")) for (let node = old; node; node = node.parent) {
				if (!node.hasListeners("DescendantRemoving")) continue;
				node.fireEvent("DescendantRemoving", this);
				for (const d of this.allDescendants()) node.fireEvent("DescendantRemoving", d);
			}
			const at = old.children.indexOf(this);
			if (at >= 0) old.children.splice(at, 1);
			old.nameIndex = null;
		}
		this.parent = parent;
		if (parent) {
			parent.children.push(this);
			parent.nameIndex = null;
		}
		this.machine.treeChanged(this, old, parent);
		old?.fireEvent("ChildRemoved", this);
		if (parent) {
			parent.fireEvent("ChildAdded", this);
			for (let node = parent; node; node = node.parent) {
				if (!node.hasListeners("DescendantAdded")) continue;
				node.fireEvent("DescendantAdded", this);
				for (const d of this.allDescendants()) node.fireEvent("DescendantAdded", d);
			}
			if (parent.childWaiters) this.machine.wakeChildWaiters(parent);
		}
		this.changed("Parent");
		this.fireAncestry(this, parent);
	}
	hasAncestorListeners(node, event) { for (; node; node = node.parent) if (node.hasListeners(event)) return true; return false; }
	fireAncestry(child, parent) {
		this.fireEvent("AncestryChanged", child, parent ?? undefined);
		for (const node of this.children) node.fireAncestry(child, parent);
	}
	destroy() {
		if (this.destroyed) return;
		if (this.rc.info.service) fail(`The Parent property of ${this.name} is locked`);
		this.fireEvent("Destroying");
		if (this.parent) this.attach(null);
		this.destroyed = true;
		for (const child of [...this.children]) child.destroy();
		if (this.signals) {
			// Connections go away after the handlers of Destroying have had their turn.
			const signals = [...this.signals.values()];
			if (this.machine.deferred) this.machine.scheduler.deferHost(() => { for (const s of signals) s.clear(); });
			else for (const s of signals) s.clear();
		}
		this.machine.instanceDestroyed(this);
	}

	// `machine` other than this one makes the copy a replica in that machine (join-time replication).
	clone(machine = this.machine, map = new Map(), root = true) {
		if (machine === this.machine && !this.get("Archivable")) return undefined;
		const copy = new Instance(machine, this.className);
		copy.name = this.name;
		for (const key of Object.keys(this.p)) copy.p[key] = this.p[key];
		if (this.attributes) copy.attributes = new Map(this.attributes);
		if (this.tags) copy.tags = new Set(this.tags);
		if (this.source !== undefined) { copy.source = this.source; copy.chunk = this.chunk; }
		if (this.controlPoints) copy.controlPoints = this.controlPoints.slice();
		map.set(this, copy);
		for (const child of this.children) {
			const childCopy = child.clone(machine, map, false);
			if (childCopy) { childCopy.parent = copy; copy.children.push(childCopy); }
		}
		if (root) {
			for (const node of map.values()) for (const key of Object.keys(node.p)) {
				const value = node.p[key];
				if (value instanceof Instance && map.has(value)) node.p[key] = map.get(value);
				else if (value instanceof Instance && value.machine !== machine) node.p[key] = undefined;
			}
			for (const node of map.values()) machine.joints?.added(node);
			machine.layoutVersion++;
		}
		return copy;
	}

	// ------------------------------------------------ attributes and tags
	setAttribute(name, value) {
		if (typeof name !== "string" || !/^[\w./-]{1,100}$/.test(name)) fail(`Attribute name "${name}" is invalid`);
		if (value !== undefined && !attributeAllowed(value)) fail(`${luaTypeOf(value)} is not a supported attribute type`);
		this.attributes ??= new Map();
		if (same(this.attributes.get(name), value)) return;
		if (value === undefined) this.attributes.delete(name);
		else this.attributes.set(name, typeof value === "number" ? value : value);
		this.fireEvent("AttributeChanged", name);
		this.signals?.get(`@${name}`)?.fire([]);
	}
}
const attributeAllowed = (v) => ["string", "boolean", "number"].includes(typeof v) || [Vector3, Vector2, CFrame, Color3, UDim, UDim2, Rect, Font, NumberRange, NumberSequence, ColorSequence, BrickColor, EnumItem].some((C) => v instanceof C);

export function same(a, b) {
	if (a === b) return true;
	if (a instanceof Userdata && b instanceof Userdata && a.luaEq && !(a instanceof Instance)) return a.luaEq(a, b);
	return false;
}

export function newInstance(machine, className) {
	const info = CLASSES.get(className);
	if (!info || !info.creatable) fail(`Unable to create an Instance of type "${className}"${info ? "" : suggest(String(className), CLASSES.keys())}`);
	return new Instance(machine, className);
}

// ---------------------------------------------------------------- methods of Instance

const className = (args, method) => {
	const name = args[0];
	if (typeof name !== "string") fail(`Argument 1 missing or nil`);
	if (!CLASSES.has(name)) fail(`${method}: unknown class "${name}"${suggest(name, CLASSES.keys())}`);
	return name;
};
const stringArg = (args, i, method) => (typeof args[i] === "string" ? args[i] : typeof args[i] === "number" ? String(args[i]) : fail(`Argument ${i + 1} missing or nil (${method} expects a string)`));

const base = {
	GetChildren: (i) => listToTable(i.children),
	GetDescendants: (i) => listToTable(i.allDescendants()),
	GetFullName: (i) => i.fullName(),
	IsA: (i, args) => i.isA(className(args, "IsA")),
	Clone: (i) => i.clone(),
	Destroy: (i) => { i.destroy(); return []; },
	ClearAllChildren: (i) => { for (const child of [...i.children]) child.destroy(); return []; },
	FindFirstChild: (i, args) => {
		const name = stringArg(args, 0, "FindFirstChild");
		const direct = i.findChild(name);
		if (direct || !args[1]) return direct;
		for (const d of i.descendants()) if (d.name === name) return d;
		return undefined;
	},
	FindFirstDescendant: (i, args) => { for (const d of i.descendants()) if (d.name === args[0]) return d; return undefined; },
	FindFirstChildOfClass: (i, args) => { const c = className(args, "FindFirstChildOfClass"); return i.children.find((n) => n.className === c); },
	FindFirstChildWhichIsA: (i, args) => {
		const c = className(args, "FindFirstChildWhichIsA");
		if (!args[1]) return i.children.find((n) => n.isA(c));
		for (const d of i.descendants()) if (d.isA(c)) return d;
		return undefined;
	},
	FindFirstAncestor: (i, args) => { for (let n = i.parent; n; n = n.parent) if (n.name === args[0]) return n; return undefined; },
	FindFirstAncestorOfClass: (i, args) => { const c = className(args, "FindFirstAncestorOfClass"); for (let n = i.parent; n; n = n.parent) if (n.className === c) return n; return undefined; },
	FindFirstAncestorWhichIsA: (i, args) => { const c = className(args, "FindFirstAncestorWhichIsA"); for (let n = i.parent; n; n = n.parent) if (n.isA(c)) return n; return undefined; },
	IsDescendantOf: (i, args) => (args[0] === undefined ? i.parent === null : i.isDescendantOf(args[0])),
	IsAncestorOf: (i, args) => args[0]?.isDescendantOf(i) ?? false,
	WaitForChild: (i, args, thread) => {
		const name = stringArg(args, 0, "WaitForChild");
		const found = i.findChild(name);
		if (found) return found;
		i.machine.waitForChild(i, name, args[1], thread);
		return YIELD;
	},
	GetPropertyChangedSignal: (i, args) => {
		const name = args[0];
		if (i.rc.members.get(name)?.kind !== "property") fail(`${name} is not a valid property name.`);
		if (name.startsWith("Absolute") || name === "TextBounds" || name === "ContentText") i.machine.watchLayout(i, name);
		return i.signal(`#${name}`);
	},
	SetAttribute: (i, args) => { i.setAttribute(args[0], args[1]); return []; },
	GetAttribute: (i, args) => i.attributes?.get(args[0]),
	GetAttributes: (i) => { const t = new LuaTable(); for (const [k, v] of i.attributes ?? []) t.set(k, v); return t; },
	GetAttributeChangedSignal: (i, args) => i.signal(`@${args[0]}`),
	AddTag: (i, args) => { i.machine.addTag(i, stringArg(args, 0, "AddTag")); return []; },
	RemoveTag: (i, args) => { i.machine.removeTag(i, stringArg(args, 0, "RemoveTag")); return []; },
	HasTag: (i, args) => i.tags?.has(args[0]) ?? false,
	GetTags: (i) => listToTable([...(i.tags ?? [])]),
	GetActor: () => undefined,
	IsPropertyModified: (i, args) => Object.hasOwn(i.p, args[0]),
	ResetPropertyToDefault: (i, args) => { delete i.p[args[0]]; i.changed(args[0]); return []; },
	GetStyled: (i, args) => i.get(args[0]),
	Remove: (i) => { i.setParent(null); return []; },
};
base.clone = base.Clone; base.destroy = base.Destroy; base.children = base.GetChildren; base.getChildren = base.GetChildren; base.remove = base.Remove; base.findFirstChild = base.FindFirstChild; base.isA = base.IsA;
behave("Instance", { methods: base });

export { isFunction, FONT_FAMILIES };
