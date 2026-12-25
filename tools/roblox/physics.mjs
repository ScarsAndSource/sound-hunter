// Spatial queries over parts, part joints, and a kinematic stand-in for Humanoid movement.
import { fail, LuaTable } from "./vm.mjs";
import { Vector3, CFrame, RaycastResult, RaycastParams, OverlapParams, enumItem, listToTable, tableToList } from "./datatypes.mjs";
import { behave, Instance } from "./instance.mjs";

const CELL = 16;
const MAX_CELLS = 200; // parts covering more cells than this are tested by every query
const S2 = Math.SQRT1_2;

// Convex shapes as planes n·p <= d in units of the half size.
const PLANES = {
	Block: [[1, 0, 0, 1], [-1, 0, 0, 1], [0, 1, 0, 1], [0, -1, 0, 1], [0, 0, 1, 1], [0, 0, -1, 1]],
	// Tall side at +Z, slope from the top back edge down to the bottom front edge.
	Wedge: [[1, 0, 0, 1], [-1, 0, 0, 1], [0, -1, 0, 1], [0, 0, 1, 1], [0, 1, -1, 0]],
	CornerWedge: [[1, 0, 0, 1], [0, -1, 0, 1], [0, 0, -1, 1], [-1, 1, 0, 0], [0, 1, 1, 0]],
};

export function shapeOf(part) {
	if (part.className === "WedgePart") return "Wedge";
	if (part.className === "CornerWedgePart") return "CornerWedge";
	return part.isA("Part") ? part.p.Shape.name : "Block";
}

class Body {
	constructor(part) { this.part = part; this.refresh(); this.stamp = 0; this.cells = null; }
	refresh() {
		const { CFrame: cf, Size: s } = this.part.p;
		this.cf = cf;
		this.hx = s.x / 2; this.hy = s.y / 2; this.hz = s.z / 2;
		this.shape = shapeOf(this.part);
		if (this.shape === "Ball") this.hx = this.hy = this.hz = Math.min(this.hx, this.hy, this.hz);
		if (this.shape === "Cylinder") this.hy = this.hz = Math.min(this.hy, this.hz);
		const ex = Math.abs(cf.r00) * this.hx + Math.abs(cf.r01) * this.hy + Math.abs(cf.r02) * this.hz;
		const ey = Math.abs(cf.r10) * this.hx + Math.abs(cf.r11) * this.hy + Math.abs(cf.r12) * this.hz;
		const ez = Math.abs(cf.r20) * this.hx + Math.abs(cf.r21) * this.hy + Math.abs(cf.r22) * this.hz;
		this.min = [cf.x - ex, cf.y - ey, cf.z - ez];
		this.max = [cf.x + ex, cf.y + ey, cf.z + ez];
		const planes = PLANES[this.shape];
		// Planes in local studs, normalised.
		this.planes = planes?.map(([x, y, z, d]) => {
			const nx = x / this.hx, ny = y / this.hy, nz = z / this.hz;
			const m = Math.hypot(nx, ny, nz);
			return [nx / m, ny / m, nz / m, d / m];
		});
	}
}

export class Spatial {
	constructor(machine) { this.machine = machine; this.bodies = new Map(); this.grid = new Map(); this.large = new Set(); this.dirty = new Set(); this.stamp = 0; }
	add(part) { this.dirty.add(part); }
	remove(part) {
		this.dirty.delete(part);
		const body = this.bodies.get(part);
		if (body) { this.unlink(body); this.bodies.delete(part); }
	}
	touch(part) { if (part.inWorld) this.dirty.add(part); }
	unlink(body) {
		if (body.cells) for (const key of body.cells) { const cell = this.grid.get(key); cell?.delete(body); }
		else this.large.delete(body);
	}
	flush() {
		if (!this.dirty.size) return;
		for (const part of this.dirty) {
			// Parts nothing can query stay out of the grid: outline pools move hundreds of them every frame.
			if (!part.p.CanQuery && !part.p.CanCollide) { const body = this.bodies.get(part); if (body) { this.unlink(body); this.bodies.delete(part); } continue; }
			let body = this.bodies.get(part);
			if (body) { this.unlink(body); body.refresh(); } else { body = new Body(part); this.bodies.set(part, body); }
			if (!Number.isFinite(body.min[0] + body.min[2] + body.max[0] + body.max[2])) { body.cells = []; continue; }
			const x0 = Math.floor(body.min[0] / CELL), x1 = Math.floor(body.max[0] / CELL), z0 = Math.floor(body.min[2] / CELL), z1 = Math.floor(body.max[2] / CELL);
			if ((x1 - x0 + 1) * (z1 - z0 + 1) > MAX_CELLS) { body.cells = null; this.large.add(body); continue; }
			body.cells = [];
			for (let x = x0; x <= x1; x++) for (let z = z0; z <= z1; z++) {
				const key = x * 1048576 + z;
				let cell = this.grid.get(key);
				if (!cell) this.grid.set(key, cell = new Set());
				cell.add(body);
				body.cells.push(key);
			}
		}
		this.dirty.clear();
	}
	// Bodies whose cells touch the box, each once.
	*near(minX, minZ, maxX, maxZ) {
		this.flush();
		const stamp = ++this.stamp;
		yield* this.large;
		for (let x = Math.floor(minX / CELL); x <= Math.floor(maxX / CELL); x++) for (let z = Math.floor(minZ / CELL); z <= Math.floor(maxZ / CELL); z++) {
			const cell = this.grid.get(x * 1048576 + z);
			if (cell) for (const body of cell) if (body.stamp !== stamp) { body.stamp = stamp; yield body; }
		}
	}

	// Casts a point (support = 0) or a shape swept along `direction`. `support(n)` is how far the shape reaches along a unit world normal.
	cast(origin, direction, accept, support = null, reach = 0) {
		this.flush();
		const length = Math.hypot(direction.x, direction.y, direction.z);
		if (!(length > 0) || !Number.isFinite(length + origin.x + origin.y + origin.z)) return undefined;
		let best = null, bestT = 1;
		const stamp = ++this.stamp;
		const test = (body) => {
			if (body.stamp === stamp) return;
			body.stamp = stamp;
			if (!slab(body, origin, direction, reach, bestT) || !accept(body.part)) return;
			const hit = rayBody(body, origin, direction, support);
			if (hit && hit.t <= bestT && (!best || hit.t < bestT)) { best = hit; bestT = hit.t; best.body = body; }
		};
		for (const body of this.large) test(body);
		// Walk the grid cell by cell; stop once the nearest hit is behind the walk.
		const steps = Math.max(1, Math.ceil((Math.hypot(direction.x, direction.z)) / (CELL / 2)));
		const pad = reach;
		let lastKey = NaN;
		for (let i = 0; i <= steps; i++) {
			const t0 = i / steps;
			if (best && t0 - 1 / steps > bestT) break;
			const x = origin.x + direction.x * t0, z = origin.z + direction.z * t0;
			const cx = Math.floor(x / CELL), cz = Math.floor(z / CELL);
			const key = cx * 1048576 + cz;
			if (key === lastKey && pad === 0) continue;
			lastKey = key;
			// Neighbours cover the diagonal steps the coarse walk may cut.
			const x0 = Math.floor((x - CELL / 2 - pad) / CELL), x1 = Math.floor((x + CELL / 2 + pad) / CELL), z0 = Math.floor((z - CELL / 2 - pad) / CELL), z1 = Math.floor((z + CELL / 2 + pad) / CELL);
			for (let gx = x0; gx <= x1; gx++) for (let gz = z0; gz <= z1; gz++) {
				const cell = this.grid.get(gx * 1048576 + gz);
				if (cell) for (const body of cell) test(body);
			}
		}
		if (!best) return undefined;
		const t = best.t;
		const normal = best.body.cf.vector(best.normal);
		const centre = new Vector3(origin.x + direction.x * t, origin.y + direction.y * t, origin.z + direction.z * t);
		const position = support ? centre.sub(normal.scale(support(normal))) : centre;
		return new RaycastResult(best.body.part, position, normal, Math.fround(t * length), best.body.part.p.Material);
	}
	overlaps(min, max, test, accept, limit = 0) {
		const found = [];
		for (const body of this.near(min.x, min.z, max.x, max.z)) {
			if (body.min[0] > max.x || body.max[0] < min.x || body.min[1] > max.y || body.max[1] < min.y || body.min[2] > max.z || body.max[2] < min.z) continue;
			if (!accept(body.part) || !test(body)) continue;
			found.push(body.part);
			if (limit > 0 && found.length >= limit) break;
		}
		return found;
	}
}

function slab(body, o, d, pad, maxT) {
	let t0 = 0, t1 = maxT;
	const oo = [o.x, o.y, o.z], dd = [d.x, d.y, d.z];
	for (let i = 0; i < 3; i++) {
		const lo = body.min[i] - pad - 1e-3, hi = body.max[i] + pad + 1e-3;
		if (dd[i] === 0) { if (oo[i] < lo || oo[i] > hi) return false; continue; }
		let a = (lo - oo[i]) / dd[i], b = (hi - oo[i]) / dd[i];
		if (a > b) [a, b] = [b, a];
		if (a > t0) t0 = a;
		if (b < t1) t1 = b;
		if (t0 > t1) return false;
	}
	return true;
}

function rayBody(body, origin, direction, support) {
	const { cf } = body;
	const px = origin.x - cf.x, py = origin.y - cf.y, pz = origin.z - cf.z;
	const ox = cf.r00 * px + cf.r10 * py + cf.r20 * pz, oy = cf.r01 * px + cf.r11 * py + cf.r21 * pz, oz = cf.r02 * px + cf.r12 * py + cf.r22 * pz;
	const dx = cf.r00 * direction.x + cf.r10 * direction.y + cf.r20 * direction.z, dy = cf.r01 * direction.x + cf.r11 * direction.y + cf.r21 * direction.z, dz = cf.r02 * direction.x + cf.r12 * direction.y + cf.r22 * direction.z;
	if (body.planes) {
		let enter = -Infinity, exit = Infinity, normal = null;
		for (const [nx, ny, nz, d] of body.planes) {
			const grow = support ? support(cf.vector({ x: nx, y: ny, z: nz })) : 0;
			const speed = nx * dx + ny * dy + nz * dz;
			const gap = d + grow - (nx * ox + ny * oy + nz * oz);
			if (speed === 0) { if (gap < 0) return null; continue; }
			const t = gap / speed;
			if (speed < 0) { if (t > enter) { enter = t; normal = { x: nx, y: ny, z: nz }; } } else if (t < exit) exit = t;
			if (enter > exit) return null;
		}
		return enter >= 0 && enter <= 1 ? { t: enter, normal } : null; // a cast that starts inside a part ignores it
	}
	const grow = support ? support({ x: 0, y: 1, z: 0 }) : 0;
	if (body.shape === "Ball") {
		const r = body.hx + grow;
		const a = dx * dx + dy * dy + dz * dz, b = ox * dx + oy * dy + oz * dz, c = ox * ox + oy * oy + oz * oz - r * r;
		const disc = b * b - a * c;
		if (disc < 0 || c < 0) return null;
		const t = (-b - Math.sqrt(disc)) / a;
		return t >= 0 && t <= 1 ? { t, normal: { x: (ox + dx * t) / r, y: (oy + dy * t) / r, z: (oz + dz * t) / r } } : null;
	}
	// Cylinder along local X.
	const r = body.hy + grow, h = body.hx + grow;
	let enter = -Infinity, exit = Infinity, normal = null;
	if (dx === 0) { if (Math.abs(ox) > h) return null; } else {
		const sign = dx > 0 ? -1 : 1;
		enter = (sign * h - ox) / dx; exit = (-sign * h - ox) / dx;
		normal = { x: sign, y: 0, z: 0 };
	}
	const a = dy * dy + dz * dz, b = oy * dy + oz * dz, c = oy * oy + oz * oz - r * r;
	if (a === 0) { if (c > 0) return null; } else {
		const disc = b * b - a * c;
		if (disc < 0) return null;
		const root = Math.sqrt(disc);
		const t = (-b - root) / a;
		if (t > enter) { enter = t; normal = { x: 0, y: (oy + dy * t) / r, z: (oz + dz * t) / r }; }
		exit = Math.min(exit, (-b + root) / a);
	}
	return normal && enter <= exit && enter >= 0 && enter <= 1 ? { t: enter, normal } : null;
}

export function filterOf(params) {
	if (!params) return (part) => part.p.CanQuery;
	if (!params.filterSet) params.filterSet = new Set(params.filter);
	const set = params.filterSet, include = params.filterType.name === "Include", respect = params.respectCanCollide;
	return (part) => {
		if (respect ? !part.p.CanCollide : !part.p.CanQuery) return false;
		let listed = false;
		for (let node = part; node; node = node.parent) if (set.has(node)) { listed = true; break; }
		return listed === include;
	};
}

const vec = (value, i) => (value instanceof Vector3 ? value : fail(`Argument ${i} missing or nil (Vector3 expected)`));
const cfr = (value, i) => (value instanceof CFrame ? value : fail(`Argument ${i} missing or nil (CFrame expected)`));
const ray = (value) => (value === undefined || value instanceof RaycastParams ? value : fail("Unable to cast value to RaycastParams"));
const over = (value) => (value === undefined || value instanceof OverlapParams ? value : fail("Unable to cast value to OverlapParams"));
const boxSupport = (cf, size) => (n) => Math.abs(cf.r00 * n.x + cf.r10 * n.y + cf.r20 * n.z) * size.x / 2 + Math.abs(cf.r01 * n.x + cf.r11 * n.y + cf.r21 * n.z) * size.y / 2 + Math.abs(cf.r02 * n.x + cf.r12 * n.y + cf.r22 * n.z) * size.z / 2;
const spaceOf = (root) => root.spatial ?? fail("simulator: spatial queries only work on Workspace and WorldModel");
const limitCast = (d, name) => { if (d.magnitude() > 1024) fail(`${name}: the length of the direction must not exceed 1024 studs`); };

function boxQuery(root, cf, size, params) {
	const support = boxSupport(cf, size);
	const e = new Vector3(support({ x: 1, y: 0, z: 0 }), support({ x: 0, y: 1, z: 0 }), support({ x: 0, y: 0, z: 1 }));
	const axes = [cf.right(), cf.up(), cf.back()];
	return spaceOf(root).overlaps(cf.position().sub(e), cf.position().add(e), (body) => {
		const other = boxSupport(body.cf, { x: body.hx * 2, y: body.hy * 2, z: body.hz * 2 });
		const gap = { x: body.cf.x - cf.x, y: body.cf.y - cf.y, z: body.cf.z - cf.z };
		const mine = [body.cf.right(), body.cf.up(), body.cf.back()];
		const all = [...axes, ...mine];
		for (const a of axes) for (const b of mine) all.push(a.cross(b));
		for (const n of all) {
			if (n.x * n.x + n.y * n.y + n.z * n.z < 1e-6) continue;
			if (Math.abs(n.x * gap.x + n.y * gap.y + n.z * gap.z) > support(n) + other(n) - 1e-4) return false;
		}
		return true;
	}, filterOf(params), params?.maxParts);
}

behave("WorldRoot", {
	methods: {
		Raycast: (root, [origin, direction, params]) => {
			vec(origin, 1); vec(direction, 2);
			if (direction.magnitude() > 15000) fail("Raycast: the direction is longer than 15000 studs");
			return spaceOf(root).cast(origin, direction, filterOf(ray(params)));
		},
		Spherecast: (root, [origin, radius, direction, params]) => {
			vec(origin, 1); limitCast(vec(direction, 3), "Spherecast");
			return spaceOf(root).cast(origin, direction, filterOf(ray(params)), () => radius, radius);
		},
		Blockcast: (root, [cf, size, direction, params]) => {
			cfr(cf, 1); vec(size, 2); limitCast(vec(direction, 3), "Blockcast");
			return spaceOf(root).cast(cf.position(), direction, filterOf(ray(params)), boxSupport(cf, size), size.magnitude() / 2);
		},
		Shapecast: (root, [part, direction, params]) => {
			limitCast(vec(direction, 2), "Shapecast");
			const accept = filterOf(ray(params));
			return spaceOf(root).cast(part.p.CFrame.position(), direction, (p) => p !== part && accept(p), boxSupport(part.p.CFrame, part.p.Size), part.p.Size.magnitude() / 2);
		},
		GetPartBoundsInBox: (root, [cf, size, params]) => listToTable(boxQuery(root, cfr(cf, 1), vec(size, 2), over(params))),
		GetPartBoundsInRadius: (root, [centre, radius, params]) => {
			vec(centre, 1); over(params);
			const r = new Vector3(radius, radius, radius);
			return listToTable(spaceOf(root).overlaps(centre.sub(r), centre.add(r), (body) => {
				const p = body.cf.pointToLocal(centre);
				const d = (v, h) => Math.max(0, Math.abs(v) - h);
				return Math.hypot(d(p.x, body.hx), d(p.y, body.hy), d(p.z, body.hz)) <= radius;
			}, filterOf(params), params?.maxParts));
		},
		GetPartsInPart: (root, [part, params]) => listToTable(boxQuery(root, part.p.CFrame, part.p.Size, over(params)).filter((p) => p !== part)),
		ArePartsTouchingOthers: () => false,
		BulkMoveTo: (root, [parts, cframes, mode]) => {
			if (!(parts instanceof LuaTable) || !(cframes instanceof LuaTable)) fail("BulkMoveTo expects two arrays");
			if (parts.length() !== cframes.length()) fail("BulkMoveTo: partList and cframeList must have the same length");
			if (mode !== undefined && mode?.type?.name !== "BulkMoveMode") fail("BulkMoveTo: Enum.BulkMoveMode expected");
			for (let i = 1; i <= parts.length(); i++) {
				const part = parts.get(i);
				if (!(part instanceof Instance) || !part.isA("BasePart")) fail(`BulkMoveTo: item ${i} is not a BasePart`);
				moveAssembly(part, cfr(cframes.get(i), 2));
			}
			return [];
		},
	},
	created: (inst) => { if (inst.className === "Workspace" || inst.className === "WorldModel") inst.spatial = new Spatial(inst.machine); },
});

// ---------------------------------------------------------------- parts and joints

const DEG = 180 / Math.PI;
const place = (part, cf) => {
	if (part.p.CFrame.equals(cf)) return;
	part.p.CFrame = cf;
	part.space?.dirty.add(part);
	if (part.signals) { part.changed("CFrame"); part.signals.get("#Position")?.fire([]); part.signals.get("#Orientation")?.fire([]); }
};

// Joints of one machine: part -> joint instances that touch it.
export class Joints {
	constructor() { this.byPart = new Map(); }
	added(joint) {
		if (!joint.isA("JointInstance") && joint.className !== "WeldConstraint") return;
		this.removed(joint);
		joint.linked = [joint.p.Part0, joint.p.Part1].filter(Boolean);
		if (joint.linked.length < 2) return;
		if (joint.className === "WeldConstraint") joint.offset = joint.p.Part0.p.CFrame.inverse().mul(joint.p.Part1.p.CFrame);
		for (const part of joint.linked) {
			let set = this.byPart.get(part);
			if (!set) this.byPart.set(part, set = new Set());
			set.add(joint);
		}
	}
	removed(joint) {
		for (const part of joint.linked ?? []) { const set = this.byPart.get(part); set?.delete(joint); if (set && !set.size) this.byPart.delete(part); }
		joint.linked = null;
	}
	of(part) { return this.byPart.get(part); }
}
const activeJoint = (joint) => joint.p.Enabled && joint.parent && joint.linked?.length === 2;
const jointOffset = (joint) => joint.offset ?? (joint.className === "Motor6D" ? joint.p.C0.mul(joint.p.Transform) : joint.p.C0).mul(joint.p.C1.inverse());

// Everything rigidly joined to `start` follows it, each part placed from its joint.
function follow(start, visited = new Set([start])) {
	const { joints } = start.machine;
	const stack = [start];
	while (stack.length) {
		const part = stack.pop();
		for (const joint of joints.of(part) ?? []) {
			if (!activeJoint(joint)) continue;
			const [a, b] = joint.linked;
			const other = a === part ? b : a;
			if (visited.has(other)) continue;
			visited.add(other);
			place(other, a === part ? part.p.CFrame.mul(jointOffset(joint)) : part.p.CFrame.mul(jointOffset(joint).inverse()));
			stack.push(other);
		}
	}
	return visited;
}
export function moveAssembly(part, cf) {
	place(part, cf);
	if (part.machine.joints.of(part)) follow(part);
}
function jointChanged(joint) {
	const { joints } = joint.machine;
	joints.added(joint);
	if (!activeJoint(joint)) return;
	// Part0's side stays, Part1's side moves.
	const [a, b] = joint.linked;
	place(b, a.p.CFrame.mul(jointOffset(joint)));
	follow(b, new Set([a, b]));
}
const jointHooks = { Part0: jointChanged, Part1: jointChanged, C0: jointChanged, C1: jointChanged, Enabled: jointChanged, Parent: (j) => (j.parent ? jointChanged(j) : j.machine.joints.removed(j)) };
behave("JointInstance", { changed: jointHooks });
behave("Motor6D", { changed: { Transform: jointChanged } });
behave("WeldConstraint", { changed: { Part0: jointChanged, Part1: jointChanged, Parent: jointHooks.Parent } });

const euler = (cf) => { const [x, y, z] = cf.toEulerYXZ(); return new Vector3(x * DEG, y * DEG, z * DEG); };
const eulerXYZ = (cf) => { const [x, y, z] = cf.toEulerXYZ(); return new Vector3(x * DEG, y * DEG, z * DEG); };
const touch = (part) => part.space?.dirty.add(part);
const assembly = (part) => follow(part);
behave("BasePart", {
	get: {
		Position: (p) => p.p.CFrame.position(),
		Orientation: (p) => euler(p.p.CFrame),
		Rotation: (p) => eulerXYZ(p.p.CFrame),
		Mass: (p) => p.p.Size.x * p.p.Size.y * p.p.Size.z * (p.p.CustomPhysicalProperties?.density ?? 0.7),
		AssemblyMass: (p) => p.get("Mass"),
		AssemblyRootPart: (p) => p,
		AssemblyCenterOfMass: (p) => p.p.CFrame.position(),
		ExtentsCFrame: (p) => p.p.CFrame, ExtentsSize: (p) => p.p.Size,
		Velocity: (p) => p.p.AssemblyLinearVelocity,
	},
	set: {
		CFrame: (p, cf) => moveAssembly(p, cf),
		Position: (p, v) => moveAssembly(p, p.p.CFrame.withPosition(v)),
		Orientation: (p, v) => moveAssembly(p, CFrame.eulerYXZ(v.x / DEG, v.y / DEG, v.z / DEG).withPosition(p.p.CFrame)),
		Rotation: (p, v) => moveAssembly(p, CFrame.eulerXYZ(v.x / DEG, v.y / DEG, v.z / DEG).withPosition(p.p.CFrame)),
		Velocity: (p, v) => p.setRaw("AssemblyLinearVelocity", v),
		Size: (p, v) => {
			const clamp = (n) => Math.min(2048, Math.max(0.001, n));
			p.setRaw("Size", new Vector3(clamp(v.x), clamp(v.y), clamp(v.z)));
		},
		BrickColor: (p, v) => { p.p.BrickColor = v; p.setRaw("Color", v.color); },
	},
	changed: { Size: touch, Shape: touch, CanQuery: touch, CanCollide: touch },
	methods: {
		GetMass: (p) => p.get("Mass"),
		GetConnectedParts: (p) => listToTable([...assembly(p)]),
		GetJoints: (p) => listToTable([...(p.machine.joints.of(p) ?? [])]),
		GetTouchingParts: () => listToTable([]),
		GetVelocityAtPosition: (p) => p.p.AssemblyLinearVelocity,
		GetClosestPointOnSurface: (p, [v]) => {
			const l = p.p.CFrame.pointToLocal(v), s = p.p.Size, c = (a, h) => Math.min(h, Math.max(-h, a));
			return p.p.CFrame.point(new Vector3(c(l.x, s.x / 2), c(l.y, s.y / 2), c(l.z, s.z / 2)));
		},
		ApplyImpulse: (p, [v]) => { p.setRaw("AssemblyLinearVelocity", p.p.AssemblyLinearVelocity.add(v.scale(1 / Math.max(1e-6, p.get("Mass"))))); return []; },
		ApplyAngularImpulse: () => [], ApplyImpulseAtPosition: () => [],
		SetNetworkOwner: () => [], GetNetworkOwner: () => undefined, SetNetworkOwnershipAuto: () => [], CanSetNetworkOwnership: () => true,
		CanCollideWith: (p, [o]) => p.p.CanCollide && o.p.CanCollide, IsGrounded: (p) => p.p.Anchored,
		GetNoCollisionConstraints: () => listToTable([]),
	},
});
behave("FormFactorPart", {});

// ---------------------------------------------------------------- pivots and models

const partsOf = (model) => model.allDescendants().filter((d) => d.isA("BasePart"));
export function pivotOf(inst) {
	if (inst.isA("BasePart")) return inst.p.CFrame.mul(inst.p.PivotOffset);
	if (inst.isA("Camera")) return inst.p.CFrame;
	const primary = inst.p.PrimaryPart;
	if (primary && !primary.destroyed) return pivotOf(primary);
	if (Object.hasOwn(inst.p, "WorldPivot")) return inst.p.WorldPivot;
	return bounds(inst)[0];
}
export function bounds(model) {
	const parts = partsOf(model);
	if (!parts.length) return [new CFrame(), new Vector3()];
	const frame = model.p.PrimaryPart?.p.CFrame ?? new CFrame();
	const inverse = frame.inverse();
	const min = [Infinity, Infinity, Infinity], max = [-Infinity, -Infinity, -Infinity];
	for (const part of parts) {
		const local = inverse.mul(part.p.CFrame);
		const s = boxSupport(local, part.p.Size);
		const e = [s({ x: 1, y: 0, z: 0 }), s({ x: 0, y: 1, z: 0 }), s({ x: 0, y: 0, z: 1 })];
		[local.x, local.y, local.z].forEach((v, i) => { min[i] = Math.min(min[i], v - e[i]); max[i] = Math.max(max[i], v + e[i]); });
	}
	const centre = new Vector3((min[0] + max[0]) / 2, (min[1] + max[1]) / 2, (min[2] + max[2]) / 2);
	return [frame.mul(CFrame.fromPosition(centre)), new Vector3(max[0] - min[0], max[1] - min[1], max[2] - min[2])];
}
export function pivotTo(inst, target) {
	if (inst.isA("BasePart")) return moveAssembly(inst, target.mul(inst.p.PivotOffset.inverse()));
	if (inst.isA("Camera")) return inst.set("CFrame", target);
	const delta = target.mul(pivotOf(inst).inverse());
	const primary = inst.p.PrimaryPart;
	const inverse = primary?.p.CFrame.inverse();
	for (const part of partsOf(inst)) {
		// Relative to the primary part, so repeated pivots do not drift.
		place(part, primary ? target.mul(primary.p.PivotOffset.inverse()).mul(inverse.mul(part.p.CFrame)) : delta.mul(part.p.CFrame));
	}
	inst.p.WorldPivot = target;
	return undefined;
}
behave("PVInstance", { methods: { GetPivot: pivotOf, PivotTo: (inst, [cf]) => { pivotTo(inst, cfr(cf, 1)); return []; } } });
behave("Model", {
	methods: {
		GetBoundingBox: (m) => bounds(m),
		GetExtentsSize: (m) => bounds(m)[1],
		MoveTo: (m, [p]) => { pivotTo(m, pivotOf(m).withPosition(vec(p, 1))); return []; },
		TranslateBy: (m, [d]) => { const cf = pivotOf(m); pivotTo(m, cf.withPosition(cf.position().add(d))); return []; },
		GetScale: (m) => m.scaleFactor ?? 1,
		ScaleTo: (m, [scale]) => {
			if (!(scale > 0)) fail("ScaleTo: the scale must be greater than 0");
			const k = scale / (m.scaleFactor ?? 1), pivot = pivotOf(m), inverse = pivot.inverse();
			const scaled = (cf) => cf.withPosition({ x: cf.x * k, y: cf.y * k, z: cf.z * k });
			const frames = partsOf(m).map((part) => [part, pivot.mul(scaled(inverse.mul(part.p.CFrame)))]);
			for (const d of m.allDescendants()) {
				if (d.isA("JointInstance")) { d.p.C0 = scaled(d.p.C0); d.p.C1 = scaled(d.p.C1); } else if (d.isA("Attachment")) d.p.CFrame = scaled(d.p.CFrame);
			}
			for (const [part, cf] of frames) { part.setRaw("Size", part.p.Size.scale(k)); place(part, cf); }
			m.scaleFactor = scale;
			return [];
		},
		AddPersistentPlayer: () => [], RemovePersistentPlayer: () => [],
	},
	set: { PrimaryPart: (m, part) => { if (part && !part.isDescendantOf(m)) fail("PrimaryPart must be a descendant of the model"); m.setRaw("PrimaryPart", part); } },
});
behave("WeldConstraint", {});

const worldOf = (a) => { const { parent } = a; return parent?.isA("BasePart") ? parent.p.CFrame.mul(a.p.CFrame) : parent?.isA("Attachment") ? worldOf(parent).mul(a.p.CFrame) : a.p.CFrame; };
const parentFrame = (a) => (a.parent?.isA("BasePart") ? a.parent.p.CFrame : a.parent?.isA("Attachment") ? worldOf(a.parent) : new CFrame());
const setLocal = (a, cf) => a.setRaw("CFrame", cf);
behave("Attachment", {
	get: {
		Position: (a) => a.p.CFrame.position(), Orientation: (a) => euler(a.p.CFrame), Axis: (a) => a.p.CFrame.right(), SecondaryAxis: (a) => a.p.CFrame.up(),
		WorldCFrame: worldOf, WorldPosition: (a) => worldOf(a).position(), WorldOrientation: (a) => euler(worldOf(a)), WorldAxis: (a) => worldOf(a).right(), WorldSecondaryAxis: (a) => worldOf(a).up(),
	},
	set: {
		Position: (a, v) => setLocal(a, a.p.CFrame.withPosition(v)),
		Orientation: (a, v) => setLocal(a, CFrame.eulerYXZ(v.x / DEG, v.y / DEG, v.z / DEG).withPosition(a.p.CFrame)),
		Axis: (a, v) => { const x = v.unit(), y = Math.abs(x.y) > 0.99 ? new Vector3(0, 0, 1) : new Vector3(0, 1, 0), z = x.cross(y).unit(); setLocal(a, CFrame.fromAxes(a.p.CFrame, x, z.cross(x), z)); },
		SecondaryAxis: (a, v) => { const x = a.p.CFrame.right(), z = x.cross(v).unit(); setLocal(a, CFrame.fromAxes(a.p.CFrame, x, z.cross(x), z)); },
		WorldCFrame: (a, v) => setLocal(a, parentFrame(a).inverse().mul(v)),
		WorldPosition: (a, v) => setLocal(a, a.p.CFrame.withPosition(parentFrame(a).pointToLocal(v))),
		WorldOrientation: (a, v) => setLocal(a, parentFrame(a).inverse().mul(CFrame.eulerYXZ(v.x / DEG, v.y / DEG, v.z / DEG).withPosition(worldOf(a)))),
	},
	methods: { GetConstraints: () => listToTable([]) },
});

// ---------------------------------------------------------------- Humanoid

const STATES = ["Running", "Freefall", "Landed", "Jumping", "Dead"];
export const rootOf = (humanoid) => { const part = humanoid.parent?.findChild("HumanoidRootPart"); return part?.isA("BasePart") ? part : undefined; };
behave("Humanoid", {
	get: { RootPart: rootOf, MoveDirection: (h) => h.moveDirection ?? new Vector3(), FloorMaterial: (h) => h.floorMaterial ?? enumItem("Material", "Air") },
	set: {
		Health: (h, v) => {
			const next = Math.min(h.p.MaxHealth, Math.max(0, v));
			if (next === h.p.Health) return;
			h.setRaw("Health", next);
			h.fireEvent("HealthChanged", next);
			if (next === 0 && !h.dead) { h.dead = true; h.fireEvent("Died"); }
		},
	},
	methods: {
		Move: (h, [direction]) => { const d = vec(direction, 1); const m = Math.hypot(d.x, d.y, d.z); h.moveDirection = m > 1 ? d.scale(1 / m) : d; h.goal = null; return []; },
		MoveTo: (h, [goal]) => { h.goal = vec(goal, 1); h.goalAt = h.machine.world.time; return []; },
		GetMoveVelocity: (h) => (h.moveDirection ?? new Vector3()).scale(h.p.WalkSpeed),
		GetState: (h) => enumItem("HumanoidStateType", h.state ?? "Running"),
		ChangeState: (h, [state]) => { setState(h, state?.name ?? "Running"); return []; },
		SetStateEnabled: (h, [state, on]) => { (h.disabled ??= new Map()).set(state.name, !on); return []; },
		GetStateEnabled: (h, [state]) => !h.disabled?.get(state.name),
		TakeDamage: (h, [n]) => { h.set("Health", h.p.Health - n); return []; },
		UnequipTools: () => [], EquipTool: () => [], RemoveAccessories: () => [], GetAccessories: () => listToTable([]), BuildRigFromAttachments: () => [],
	},
});
function setState(h, name) {
	const old = h.state ?? "Running";
	if (old === name || h.disabled?.get(name)) return;
	h.state = name;
	h.fireEvent("StateChanged", enumItem("HumanoidStateType", old), enumItem("HumanoidStateType", name));
	if (name === "Freefall") h.fireEvent("FreeFalling", true);
	if (name === "Jumping") h.fireEvent("Jumping", true);
}

// Slides a capsule-like body along walls, follows the floor, falls when there is none.
export function stepHumanoid(h, dt) {
	const root = rootOf(h);
	if (!root?.inWorld || root.p.Anchored || h.dead || h.p.PlatformStand) return;
	const space = root.space;
	const model = h.parent;
	const mine = (part) => part.p.CanCollide && part !== root && !part.isDescendantOf(model);
	if (h.goal) {
		const gap = h.goal.sub(root.p.CFrame.position());
		const flat = new Vector3(gap.x, 0, gap.z);
		const reached = flat.magnitude() < 1;
		if (reached || h.machine.world.time - h.goalAt > 8) { h.goal = null; h.moveDirection = new Vector3(); h.fireEvent("MoveToFinished", reached); } else h.moveDirection = flat.unit();
	}
	const direction = h.moveDirection ?? new Vector3();
	const radius = Math.max(0.5, Math.min(root.p.Size.x, root.p.Size.z) / 2);
	const legs = h.p.HipHeight + root.p.Size.y / 2;
	let position = root.p.CFrame.position();
	const start = position;
	let motion = new Vector3(direction.x, 0, direction.z).scale(h.p.WalkSpeed * dt);
	for (let i = 0; i < 3 && motion.magnitude() > 1e-4; i++) {
		// Two heights: steps lower than knee height do not stop the body.
		let block = null;
		for (const height of [-legs + Math.min(1.2, legs * 0.5), root.p.Size.y / 2 - 0.2]) {
			const from = position.add(new Vector3(0, height, 0));
			const reach = motion.unit().scale(motion.magnitude() + radius);
			const hit = space.cast(from, reach, mine);
			if (hit && Math.abs(hit.normal.y) < 0.6 && (!block || hit.distance < block.distance)) block = hit;
		}
		if (!block) { position = position.add(motion); break; }
		const free = Math.max(0, block.distance - radius - 0.02);
		const done = motion.unit().scale(Math.min(free, motion.magnitude()));
		position = position.add(done);
		const rest = motion.sub(done), n = new Vector3(block.normal.x, 0, block.normal.z).unit();
		motion = rest.sub(n.scale(rest.dot(n)));
	}
	const falling = h.fall ?? 0;
	const floor = space.cast(position, new Vector3(0, -(legs + 1.5 + Math.max(0, falling * dt)), 0), mine);
	if (h.p.Jump && floor) { h.fall = -(h.p.UseJumpPower ? h.p.JumpPower : Math.sqrt(2 * 196.2 * h.p.JumpHeight)); setState(h, "Jumping"); }
	if (floor && (h.fall ?? 0) >= 0) {
		position = new Vector3(position.x, floor.position.y + legs, position.z);
		h.fall = 0;
		h.floorMaterial = floor.material;
		if (h.state === "Freefall") setState(h, "Landed");
		setState(h, "Running");
	} else {
		h.fall = (h.fall ?? 0) + h.machine.workspace.p.Gravity * dt;
		position = position.add(new Vector3(0, -h.fall * dt, 0));
		h.floorMaterial = undefined;
		if (h.fall > 0) setState(h, "Freefall");
	}
	h.p.Jump = false;
	const velocity = position.sub(start).scale(1 / dt);
	root.p.AssemblyLinearVelocity = velocity;
	let cf = root.p.CFrame.withPosition(position);
	const planar = Math.hypot(velocity.x, velocity.z);
	if (h.p.AutoRotate && direction.magnitude() > 0.05) cf = CFrame.lookAlong(position, new Vector3(direction.x, 0, direction.z));
	moveAssembly(root, cf);
	const speed = Math.round(planar * 10) / 10;
	if (speed !== h.lastSpeed) { h.lastSpeed = speed; h.fireEvent("Running", speed); }
}
export { STATES, tableToList };
