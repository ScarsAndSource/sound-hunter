// One simulated computer: a DataModel, its VM, its frame loop, and (on clients) its screen and input devices.
import { LuaTable, hostFn, fail, YIELD, createVM, errorText, toError, luaToString, isFunction, isThread } from "./vm.mjs";
import { CLASSES, suggest } from "./api.mjs";
import { datatypeGlobals, Vector2, Vector3, CFrame, enumItem, fontFromEnum } from "./datatypes.mjs";
import { Instance, newInstance } from "./instance.mjs";
import { Scheduler } from "./scheduler.mjs";
import { Joints, stepHumanoid } from "./physics.mjs";
import { stepTweens, stepSounds, inputObject } from "./services.mjs";
import { geometry, objectsAt, isShown } from "./layout.mjs";

const PRELOADED = ["Workspace", "Players", "Lighting", "ReplicatedFirst", "ReplicatedStorage", "ServerScriptService", "ServerStorage", "StarterGui", "StarterPack", "StarterPlayer", "SoundService", "RunService", "TweenService", "UserInputService"];

export class Machine {
	// kind: "server" | "client" | "test" (both at once, for unit tests)
	constructor(world, kind, name, { vm, viewport = [1280, 720], device = "Keyboard", deferred = world.deferred } = {}) {
		Object.assign(this, { world, kind, name, deferred });
		this.layoutVersion = 1;
		this.startedAt = world.time;
		this.viewport = new Vector2(...viewport);
		this.guiInset = 58;
		this.reducedMotion = false;
		this.tweens = new Set();
		this.sounds = new Set();
		this.localSounds = 0;
		this.humanoids = new Set();
		this.tagged = new Map();
		this.joints = new Joints();
		this.renderSteps = [];
		this.actions = [];
		this.actionOrder = 0;
		this.closeHandlers = [];
		this.modules = new Map();
		this.watched = new Map(); // gui -> { property -> last value }
		this.warned = new Set();
		this.inbox = [];
		this.byRemoteId = new Map();
		this.focused = null;
		this.hovered = new Set();
		this.input = { down: new Set(), delta: new Vector2(), position: new Vector2(viewport[0] / 2, viewport[1] / 2), last: "None", sticks: {} };
		this.setDevice(device);
		this.vm = vm ?? createVM({});
		this.vm.clock = () => world.time + 1000;
		this.vm.time = () => world.unix();
		this.vm.onHostError = (jsError, luaError) => world.errors.push({ time: world.time, machine: this.name, message: `simulator bug: ${jsError.message}`, traceback: `${luaError.traceback}\n${jsError.stack}` });
		this.scheduler = new Scheduler(this);

		this.game = new Instance(this, "DataModel");
		this.game.name = "Game";
		this.game.inTree = true;
		this.services = new Map();
		this.workspace = this.service("Workspace");
		for (const service of PRELOADED) this.service(service);
		const starter = this.service("StarterPlayer");
		for (const className of ["StarterPlayerScripts", "StarterCharacterScripts"]) { const node = new Instance(this, className); node.attach(starter); }
		const camera = new Instance(this, "Camera");
		if (kind !== "server") { camera.p.CameraType = enumItem("CameraType", "Custom"); this.workspace.p.CurrentCamera = camera; }
		camera.attach(this.workspace);
		const terrain = new Instance(this, "Terrain");
		Object.assign(terrain.p, { CanQuery: false, CanCollide: false });
		terrain.attach(this.workspace);
		this.installGlobals();
	}
	fontFromEnum(item) { return fontFromEnum(item); }
	setDevice(device) {
		Object.assign(this.input, { keyboard: device === "Keyboard", mouse: device === "Keyboard", touch: device === "Touch", gamepad: device === "Gamepad", last: { Keyboard: "Keyboard", Touch: "Touch", Gamepad: "Gamepad1" }[device] });
	}

	service(name) {
		let service = this.services.get(name);
		if (service) return service;
		if (!CLASSES.get(name)?.service) fail(`'${name}' is not a valid Service name${suggest(String(name), [...CLASSES.values()].filter((c) => c.service).map((c) => c.name))}`);
		service = new Instance(this, name);
		service.parent = this.game;
		service.inTree = true;
		this.game.children.push(service);
		this.game.nameIndex = null;
		this.services.set(name, service);
		return service;
	}

	// ------------------------------------------------ globals
	installGlobals() {
		const { world, vm } = this;
		const text = (args) => args.map((a) => luaToString(a)).join(" ");
		const log = (level) => (args) => { world.write(this, level, text(args)); return []; };
		const legacy = (name, fn) => hostFn(name, (args, v, thread) => { this.engineWarn("deprecated", `global ${name}() is deprecated, use task.${name}`); return fn(args, thread); });
		const task = LuaTable.from(this.scheduler.library());
		const globals = {
			...datatypeGlobals({ now: () => world.unix(), freshSeed: () => Math.floor(world.random.next() * 2 ** 32) }),
			game: this.game, Game: this.game, workspace: this.workspace, Workspace: this.workspace, task,
			Instance: LuaTable.from({
				new: hostFn("new", (args) => {
					const inst = newInstance(this, args[0]);
					if (args[1] !== undefined) inst.set("Parent", args[1]);
					return inst;
				}),
				fromExisting: hostFn("fromExisting", (args) => { const copy = args[0].clone(); for (const child of copy.children.splice(0)) child.parent = null; return copy; }),
			}),
			print: hostFn("print", log("print")), warn: hostFn("warn", log("warn")),
			require: hostFn("require", (args, v, thread) => this.require(args[0], thread)),
			time: hostFn("time", () => world.time), elapsedTime: hostFn("elapsedTime", () => world.time), tick: hostFn("tick", () => world.unix()),
			wait: legacy("wait", (args, thread) => { this.scheduler.at(world.time + (args[0] ?? 0.03), { thread, elapsedFrom: world.time }); return YIELD; }),
			spawn: legacy("spawn", (args) => this.scheduler.defer(args[0], [])),
			delay: legacy("delay", (args) => { this.scheduler.at(world.time + args[0], { thread: vm.createThread(args[1]), args: [] }); return []; }),
			UserSettings: hostFn("UserSettings", () => LuaTable.from({
				GetService: hostFn("GetService", () => LuaTable.from({ SavedQualityLevel: enumItem("SavedQualitySetting", "Automatic") })),
				GameSettings: LuaTable.from({ SavedQualityLevel: enumItem("SavedQualitySetting", "Automatic") }),
			})),
			settings: hostFn("settings", () => fail("The current thread cannot call 'settings' (lacking capability Plugin)")),
			shared: new LuaTable(), version: hostFn("version", () => "simulated"),
		};
		for (const [name, value] of Object.entries(globals)) vm.globals.set(name, value);
	}

	require(target, thread) {
		if (typeof target === "string") { // unit tests may name a file: require("src/shared/Config")
			target = this.world.moduleByPath(this, target.replace(/\.luau$/, "")) ?? fail(`cannot find module ${target}`);
		}
		if (!(target instanceof Instance) || target.className !== "ModuleScript") fail("Attempted to call require with invalid argument(s).");
		let module = this.modules.get(target);
		if (module?.status === "done") return [module.value];
		if (module?.status === "error") fail("Requested module experienced an error while loading");
		if (module) {
			if (module.thread?.status !== "suspended") fail(`Requested module was required recursively: ${target.fullName()}`);
			module.waiting.push(thread);
			return YIELD;
		}
		if (target.hostModule) { module = { status: "done", value: target.hostModule(this) }; this.modules.set(target, module); return [module.value]; }
		module = { status: "loading", waiting: [], thread: null };
		this.modules.set(target, module);
		const settle = (status) => { module.status = status; for (const waiter of module.waiting.splice(0)) status === "done" ? this.scheduler.resume(waiter, [module.value]) : this.failThread(waiter, "Requested module experienced an error while loading"); };
		const fn = this.compile(target);
		module.thread = this.vm.createThread(fn);
		this.scheduler.runThen(module.thread, [], (values) => {
			if (values.length !== 1) { this.reportError(`${target.chunk}: Module code did not return exactly one value`); settle("error"); return; }
			module.value = values[0];
			settle("done");
		}, (error) => { this.reportError(error); settle("error"); });
		if (module.status === "done") return [module.value];
		if (module.status === "error") fail("Requested module experienced an error while loading");
		module.waiting.push(thread);
		return YIELD;
	}
	compile(script) { return this.vm.compile(script.source ?? "", script.chunk ?? script.fullName(), { script }); }
	runScript(script) {
		let fn;
		try { fn = this.compile(script); } catch (error) { this.reportError(error); return; }
		this.scheduler.spawn(fn);
		this.scheduler.flushDeferred();
	}

	// ------------------------------------------------ errors and warnings
	reportError(error) {
		const message = typeof error === "string" ? error : errorText(error);
		this.world.errors.push({ time: this.world.time, machine: this.name, message, traceback: [error?.traceback, error?.cause?.stack].filter(Boolean).join("\n") });
		this.world.write(this, "error", message);
	}
	failThread(thread, error) { this.scheduler.fail(thread, toError(error)); }
	engineWarn(kind, message) {
		const key = `${kind} ${message}`;
		if (this.warned.has(key)) return;
		this.warned.add(key);
		this.world.write(this, "engine", message, kind);
	}
	checkEvent(inst, key) {
		if (key === "OnServerEvent" && this.kind === "client") fail("OnServerEvent can only be used on the server");
		if (key === "OnClientEvent" && this.kind === "server") fail("OnClientEvent can only be used on the client");
		if ((key === "RenderStepped" || key === "PreRender") && this.kind === "server") fail(`${key} event can only be used from local scripts`);
	}

	// ------------------------------------------------ tree bookkeeping
	treeChanged(inst, old, parent) {
		const inTree = parent ? parent.inTree : false;
		let space = null;
		for (let node = parent; node; node = node.parent) if (node.spatial) { space = node.spatial; break; }
		this.place(inst, inTree, space);
		this.world.replicationCheck?.(this, inst, old ?? parent, "Parent");
	}
	place(node, inTree, space) {
		const was = node.inTree;
		if (was === inTree && (node.space ?? null) === space && !node.children.length && !node.rc.isPart) return;
		node.inTree = inTree;
		if (node.rc.isPart && (node.space ?? null) !== space) {
			node.space?.remove(node);
			node.space = space;
			node.inWorld = space !== null;
			space?.add(node);
		}
		if (node.className === "Humanoid") inTree ? this.humanoids.add(node) : this.humanoids.delete(node);
		if (node.tags && was !== inTree) for (const tag of node.tags) this.tagSignal(tag, node, inTree);
		const inner = node.spatial ?? space;
		for (const child of node.children) this.place(child, inTree, inner);
	}
	instanceDestroyed(inst) { this.joints.removed(inst); if (inst.tags) for (const tag of inst.tags) this.tagged.get(tag)?.delete(inst); this.watched.delete(inst); if (this.focused === inst) this.focused = null; }
	addTag(inst, tag) {
		if (inst.tags?.has(tag)) return;
		(inst.tags ??= new Set()).add(tag);
		if (!this.tagged.has(tag)) this.tagged.set(tag, new Set());
		this.tagged.get(tag).add(inst);
		if (inst.inTree) this.tagSignal(tag, inst, true);
	}
	removeTag(inst, tag) {
		if (!inst.tags?.delete(tag)) return;
		this.tagged.get(tag)?.delete(inst);
		if (inst.inTree) this.tagSignal(tag, inst, false);
	}
	tagSignal(tag, inst, added) { this.tagged.get(tag)?.add(inst); this.services.get("CollectionService")?.signals?.get(`${added ? "+" : "-"}${tag}`)?.fire([inst]); }

	waitForChild(parent, name, timeout, thread) {
		const waiter = { name, thread, done: false };
		(parent.childWaiters ??= []).push(waiter);
		const at = (delay, run) => this.scheduler.at(this.world.time + delay, { run: () => { if (!waiter.done) run(); } });
		if (timeout !== undefined) at(timeout, () => { waiter.done = true; parent.childWaiters = parent.childWaiters.filter((w) => w !== waiter); this.scheduler.resume(thread, [undefined]); });
		else at(5, () => this.world.write(this, "warn", `Infinite yield possible on '${parent.fullName()}:WaitForChild("${name}")'`, "infinite-yield"));
	}
	wakeChildWaiters(parent) {
		for (const waiter of [...parent.childWaiters]) {
			const child = waiter.done ? undefined : parent.findChild(waiter.name);
			if (!child) continue;
			waiter.done = true;
			parent.childWaiters = parent.childWaiters.filter((w) => w !== waiter);
			this.scheduler.resume(waiter.thread, [child]);
		}
	}
	watchLayout(gui, name) { let entry = this.watched.get(gui); if (!entry) this.watched.set(gui, entry = new Map()); if (!entry.has(name)) entry.set(name, gui.get(name)); }
	fireLayoutChanges() {
		if (!this.watched.size || this.layoutSeen === this.layoutVersion) return;
		this.layoutSeen = this.layoutVersion;
		for (const [gui, entry] of this.watched) for (const [name, before] of entry) {
			const now = gui.get(name);
			const equal = now === before || (now?.luaEq && before && now.luaEq(now, before));
			if (!equal) { entry.set(name, now); gui.changed(name); }
		}
	}

	// ------------------------------------------------ frame
	frame(dt) {
		const { world, scheduler } = this;
		const run = this.services.get("RunService");
		const signal = (name, ...args) => { run.fireEvent(name, ...args); scheduler.flushDeferred(); };
		while (this.inbox.length && this.inbox[0].at <= world.time + 1e-9) { this.inbox.shift().deliver(); scheduler.flushDeferred(); }
		if (this.kind !== "server") {
			signal("PreRender", dt);
			signal("RenderStepped", dt);
			for (const step of [...this.renderSteps]) { if (this.renderSteps.includes(step)) scheduler.spawn(step.fn, [dt]); scheduler.flushDeferred(); }
		}
		signal("PreAnimation", dt);
		signal("Stepped", world.time, dt);
		signal("PreSimulation", dt);
		for (const humanoid of [...this.humanoids]) stepHumanoid(humanoid, dt);
		signal("PostSimulation", dt);
		stepTweens(this, dt);
		stepSounds(this, dt);
		scheduler.flushDeferred();
		scheduler.runDue(world.time);
		signal("Heartbeat", dt);
		this.fireLayoutChanges();
		scheduler.flushDeferred();
		this.input.delta = new Vector2();
	}

	// ------------------------------------------------ input, driven by tests
	uis() { return this.service("UserInputService"); }
	send(event, input, processed) { this.uis().fireEvent(event, input, processed); this.scheduler.flushDeferred(); }
	useInput(type) {
		if (this.input.last === type) return;
		this.input.last = type;
		this.uis().fireEvent("LastInputTypeChanged", enumItem("UserInputType", type));
	}
	runActions(input, keys, state) {
		for (const action of [...this.actions]) {
			if (!action.keys.some((k) => keys.includes(k.name))) continue;
			let result;
			this.scheduler.runThen(action.fn, [action.name, enumItem("UserInputState", state), input], (values) => { result = values[0]; });
			if (result?.name !== "Pass") return true;
		}
		return false;
	}
	keyDown(key) {
		const pad = /^(Button|DPad|Thumbstick)/.test(key), type = pad ? "Gamepad1" : "Keyboard";
		if (this.input.down.has(key)) return;
		this.input.down.add(key);
		this.useInput(type);
		const input = inputObject(this, type, "Begin", { key });
		let processed = this.focused !== null;
		const selected = this.service("GuiService").p.SelectedObject;
		if (!processed && key === "ButtonA" && selected) { this.activate(selected, input); processed = true; }
		if (!processed) processed = this.runActions(input, [key], "Begin");
		this.send("InputBegan", input, processed);
	}
	keyUp(key) {
		if (!this.input.down.delete(key)) return;
		const input = inputObject(this, /^(Button|DPad|Thumbstick)/.test(key) ? "Gamepad1" : "Keyboard", "End", { key });
		const processed = this.focused === null && this.runActions(input, [key], "End");
		this.send("InputEnded", input, processed);
	}
	press(key) { this.keyDown(key); this.keyUp(key); }
	stick(name, x, y) {
		this.input.sticks[name] = new Vector3(x, y, 0);
		this.useInput("Gamepad1");
		const input = inputObject(this, "Gamepad1", "Change", { key: name, position: new Vector3(x, y, 0) });
		this.send("InputChanged", input, this.runActions(input, [name], "Change"));
	}
	mouseMove(dx, dy) {
		const { input } = this;
		input.delta = new Vector2(input.delta.x + dx, input.delta.y + dy);
		if (this.uis().p.MouseBehavior.name === "Default") input.position = new Vector2(input.position.x + dx, input.position.y + dy);
		this.useInput("MouseMovement");
		const object = inputObject(this, "MouseMovement", "Change", { position: new Vector3(input.position.x, input.position.y, 0), delta: new Vector3(dx, dy, 0) });
		this.updateHover();
		this.send("InputChanged", object, this.runActions(object, ["MouseMovement"], "Change"));
	}
	mouseTo(x, y) { this.mouseMove(x - this.input.position.x, y - this.input.position.y); }
	get playerGui() { return this.localPlayer?.findChild("PlayerGui"); }
	updateHover() {
		if (!this.playerGui) return;
		const now = new Set(objectsAt(this.playerGui, this.input.position.x, this.input.position.y));
		const { x, y } = this.input.position;
		for (const gui of this.hovered) if (!now.has(gui) && !gui.destroyed) gui.fireEvent("MouseLeave", x, y);
		for (const gui of now) if (!this.hovered.has(gui)) gui.fireEvent("MouseEnter", x, y);
		this.hovered = now;
		this.scheduler.flushDeferred();
	}
	// What a press at this point lands on: the first object from the front that takes input.
	pressTarget(x, y) {
		for (const gui of objectsAt(this.playerGui, x, y)) if (gui.p.Active && gui.p.Interactable) return gui;
		return undefined;
	}
	mouseButton(button = 1, down = true) {
		const type = `MouseButton${button}`;
		const { x, y } = this.input.position;
		down ? this.input.down.add(type) : this.input.down.delete(type);
		this.useInput(type);
		const input = inputObject(this, type, down ? "Begin" : "End", { position: new Vector3(x, y, 0) });
		const target = this.playerGui && this.uis().p.MouseBehavior.name === "Default" ? this.pressTarget(x, y) : undefined;
		let processed = target !== undefined;
		if (target) {
			target.fireEvent(down ? "InputBegan" : "InputEnded", input);
			if (target.isA("GuiButton")) target.fireEvent(`MouseButton${button}${down ? "Down" : "Up"}`, x, y);
			if (down) this.pressed = target;
			else if (this.pressed === target && target.isA("GuiButton") && button === 1) { target.fireEvent("MouseButton1Click"); target.fireEvent("Activated", input, 1); }
		}
		if (!processed) processed = this.runActions(input, [type], down ? "Begin" : "End");
		this.send(down ? "InputBegan" : "InputEnded", input, processed);
	}
	touch(id, state, x, y) {
		const touches = (this.touches ??= new Map());
		let t = touches.get(id);
		const position = new Vector3(x, y, 0);
		this.useInput("Touch");
		if (state === "Begin") {
			t = { input: inputObject(this, "Touch", "Begin", { position }), target: this.pressTarget(x, y), last: position };
			touches.set(id, t);
		}
		if (!t) return;
		t.input.p.UserInputState = enumItem("UserInputState", state);
		t.input.p.Delta = position.sub(t.last);
		t.input.p.Position = position;
		t.last = position;
		const names = { Begin: ["InputBegan", "TouchStarted"], Change: ["InputChanged", "TouchMoved"], End: ["InputEnded", "TouchEnded"] }[state];
		t.target?.fireEvent(names[0], t.input);
		if (state === "End") {
			touches.delete(id);
			if (t.target?.isA("GuiButton") && this.pressTarget(x, y) === t.target) { t.target.fireEvent("MouseButton1Click"); t.target.fireEvent("Activated", t.input, 1); }
		} else if (state === "Begin" && t.target?.isA("GuiButton")) t.target.fireEvent("MouseButton1Down", x, y);
		this.uis().fireEvent(names[1], t.input, t.target !== undefined);
		this.send(names[0], t.input, t.target !== undefined);
	}
	activate(button, input = inputObject(this, "MouseButton1", "End")) {
		if (!button.p.Active || !button.p.Interactable) return false;
		button.fireEvent("MouseButton1Click");
		button.fireEvent("Activated", input, 1);
		this.scheduler.flushDeferred();
		return true;
	}
	// Presses a button the way a person would: it has to be on screen and not covered by something else that takes input.
	simulateClick(button, { force = false } = {}) {
		const g = geometry(button), x = g.x + g.w / 2, y = g.y + g.h / 2;
		if (!force) {
			if (!isShown(button)) throw new Error(`${button.fullName()} is not visible`);
			if (x < 0 || y < 0 || x > this.viewport.x || y > this.viewport.y) throw new Error(`${button.fullName()} is off screen at ${x}, ${y}`);
			const target = this.pressTarget(x, y);
			if (target !== button) throw new Error(`${button.fullName()} is covered by ${target ? target.fullName() : "nothing that takes input"}`);
		}
		return this.activate(button);
	}
	focusTextBox(box) { if (this.focused === box) return; this.releaseTextBox(false); this.focused = box; box.fireEvent("Focused"); this.uis().fireEvent("TextBoxFocused", box); }
	releaseTextBox(submitted) { const box = this.focused; if (!box) return; this.focused = null; box.fireEvent("FocusLost", submitted); this.uis().fireEvent("TextBoxFocusReleased", box); }
	setViewport(width, height) {
		this.viewport = new Vector2(width, height);
		this.layoutVersion++;
		this.workspace.p.CurrentCamera?.changed("ViewportSize");
		this.scheduler.flushDeferred();
	}
}
export { CFrame, isFunction, isThread };
