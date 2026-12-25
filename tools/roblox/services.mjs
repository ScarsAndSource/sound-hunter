// Behaviour of services and of the classes that belong to them: time, input, sound, tweens, text, data, purchases.
import { LuaTable, hostFn, fail, YIELD, isFunction, luaTypeOf, isBuffer } from "./vm.mjs";
import { CLASSES, isA } from "./api.mjs";
import {
	Vector2, Vector3, CFrame, Color3, UDim, UDim2, Rect, NumberRange, Ray, TweenInfo, Font, EnumItem, enumItem, listToTable, tableToList, fontFromEnum, checkNumber,
} from "./datatypes.mjs";
import { behave, Instance, coerce } from "./instance.mjs";
import { Signal } from "./signal.mjs";
import { measureText, geometry } from "./layout.mjs";

const dict = (object) => { const t = new LuaTable(); for (const [k, v] of Object.entries(object)) if (v !== undefined) t.set(k, v); return t; };
const world = (inst) => inst.machine.world;
// A yielding engine call: returns after a short simulated delay.
const later = (inst, thread, compute, delay = 0.05) => {
	inst.machine.scheduler.at(world(inst).time + delay, {
		run: () => {
			let result;
			try { result = compute(); } catch (error) { inst.machine.failThread(thread, error); return; }
			inst.machine.scheduler.resume(thread, Array.isArray(result) ? result : [result]);
		},
	});
	return YIELD;
};

// ---------------------------------------------------------------- DataModel

const getService = (game, [name]) => game.machine.service(name);
behave("ServiceProvider", { methods: { GetService: getService, FindService: getService } });
behave("DataModel", {
	get: { Workspace: (g) => g.machine.workspace, JobId: () => "simulated-job", PlaceId: () => 1, GameId: () => 1, PlaceVersion: () => 1 },
	methods: {
		BindToClose: (g, [fn]) => { if (!isFunction(fn)) fail("BindToClose expects a function"); if (g.machine.kind === "client") fail("BindToClose can only be called on the server"); g.machine.closeHandlers.push(fn); return []; },
		IsLoaded: () => true,
	},
});
behave("Workspace", {
	get: { DistributedGameTime: (w) => world(w).time, Terrain: (w) => w.findChild("Terrain") },
	set: { CurrentCamera: (w, c) => { if (c) w.setRaw("CurrentCamera", c); } },
	methods: { GetServerTimeNow: (w) => world(w).unix(), GetRealPhysicsFPS: () => 60, GetNumAwakeParts: () => 0, GetPhysicsThrottling: () => 100, PGSIsEnabled: () => true, JoinToOutsiders: () => [], UnjoinFromOutsiders: () => [] },
});

// ---------------------------------------------------------------- Camera

const cameraRay = (c, x, y, depth = 0) => {
	const v = c.get("ViewportSize"), tan = Math.tan((c.p.FieldOfView * Math.PI) / 360), aspect = v.x / v.y;
	const d = c.p.CFrame.vector(new Vector3(((2 * x) / v.x - 1) * tan * aspect, (1 - (2 * y) / v.y) * tan, -1)).unit();
	return new Ray(c.p.CFrame.position().add(d.scale(depth)), d);
};
const project = (c, p) => {
	const v = c.get("ViewportSize"), l = c.p.CFrame.pointToLocal(p), tan = Math.tan((c.p.FieldOfView * Math.PI) / 360), depth = -l.z;
	const x = (l.x / (Math.abs(depth) * tan * (v.x / v.y)) + 1) * v.x / 2, y = (1 - l.y / (Math.abs(depth) * tan)) * v.y / 2;
	return [new Vector3(x, y, depth), depth > 0 && x >= 0 && y >= 0 && x <= v.x && y <= v.y];
};
behave("Camera", {
	get: { ViewportSize: (c) => new Vector2(c.machine.viewport.x, c.machine.viewport.y), NearPlaneZ: () => -0.1 },
	methods: {
		ViewportPointToRay: (c, [x, y, d]) => cameraRay(c, x, y, d),
		ScreenPointToRay: (c, [x, y, d]) => cameraRay(c, x, y + c.machine.guiInset, d),
		WorldToViewportPoint: (c, [p]) => project(c, p),
		WorldToScreenPoint: (c, [p]) => { const [v, on] = project(c, p); return [new Vector3(v.x, v.y - c.machine.guiInset, v.z), on]; },
		GetRenderCFrame: (c) => c.p.CFrame, GetRoll: () => 0, SetRoll: () => [], GetLargestCutoffDistance: () => 0, ZoomToExtents: () => [],
		GetPartsObscuringTarget: () => listToTable([]),
	},
});

// ---------------------------------------------------------------- RunService

const clientOnly = (inst, name) => { if (inst.machine.kind === "server") fail(`${name} can only be called from the client`); };
behave("RunService", {
	methods: {
		IsServer: (r) => r.machine.kind !== "client", IsClient: (r) => r.machine.kind !== "server", IsStudio: (r) => world(r).studio, IsRunning: () => true, IsRunMode: () => false, IsEdit: () => false, IsResimulating: () => false,
		BindToRenderStep: (r, [name, priority, fn]) => {
			clientOnly(r, "BindToRenderStep");
			if (typeof name !== "string" || !isFunction(fn)) fail("BindToRenderStep expects (name, priority, function)");
			r.machine.renderSteps.push({ name, priority: checkNumber(priority instanceof EnumItem ? priority.value : priority, 2, "BindToRenderStep"), fn });
			r.machine.renderSteps.sort((a, b) => a.priority - b.priority);
			return [];
		},
		UnbindFromRenderStep: (r, [name]) => {
			const { renderSteps } = r.machine;
			if (!renderSteps.some((s) => s.name === name)) r.machine.engineWarn("render-step", `UnbindFromRenderStep removed no binding named ${name}`);
			r.machine.renderSteps = renderSteps.filter((s) => s.name !== name);
			return [];
		},
	},
});

// ---------------------------------------------------------------- TweenService

const bounce = (t) => { const n = 7.5625, d = 2.75; if (t < 1 / d) return n * t * t; if (t < 2 / d) return n * (t -= 1.5 / d) * t + 0.75; if (t < 2.5 / d) return n * (t -= 2.25 / d) * t + 0.9375; return n * (t -= 2.625 / d) * t + 0.984375; };
const EASE_IN = {
	Linear: (t) => t, Sine: (t) => 1 - Math.cos((t * Math.PI) / 2), Quad: (t) => t * t, Cubic: (t) => t ** 3, Quart: (t) => t ** 4, Quint: (t) => t ** 5,
	Exponential: (t) => (t === 0 ? 0 : 2 ** (10 * (t - 1))), Circular: (t) => 1 - Math.sqrt(1 - t * t), Back: (t) => t * t * (2.70158 * t - 1.70158),
	Bounce: (t) => 1 - bounce(1 - t), Elastic: (t) => (t === 0 || t === 1 ? t : -(2 ** (10 * (t - 1))) * Math.sin(((t - 1.075) * 2 * Math.PI) / 0.3)),
};
export function ease(t, style, direction) {
	const f = EASE_IN[style];
	if (direction === "In") return f(t);
	if (direction === "Out") return 1 - f(1 - t);
	return t < 0.5 ? f(t * 2) / 2 : 1 - f(2 - t * 2) / 2;
}
const TWEENABLE = new Set(["n", "i", "b", "cf", "rect", "c3", "u1", "u2", "v2", "v3"]);
const mixValue = (type, a, b, t) => {
	const m = (x, y) => x + (y - x) * t;
	switch (type) {
		case "n": return Math.fround(m(a, b));
		case "i": return Math.round(m(a, b));
		case "b": return t >= 1 ? b : a;
		case "u1": return new UDim(m(a.scale, b.scale), Math.round(m(a.offset, b.offset)));
		case "v2": return new Vector2(m(a.x, b.x), m(a.y, b.y));
		case "rect": return new Rect(new Vector2(m(a.min.x, b.min.x), m(a.min.y, b.min.y)), new Vector2(m(a.max.x, b.max.x), m(a.max.y, b.max.y)));
		default: return a.lerp(b, t);
	}
};
const playback = (name) => enumItem("PlaybackState", name);
behave("TweenService", {
	methods: {
		Create: (s, [target, info, goals]) => {
			if (!(target instanceof Instance)) fail("TweenService:Create: argument 1 must be an Instance");
			if (!(info instanceof TweenInfo)) fail("TweenService:Create: argument 2 must be a TweenInfo");
			if (!(goals instanceof LuaTable)) fail("TweenService:Create: argument 3 must be a table");
			const list = [];
			for (const [name, value] of goals.entries()) {
				const member = target.rc.members.get(name);
				if (member?.kind !== "property") fail(`TweenService:Create no property named '${name}' for object '${target.name}' (${target.className})`);
				if (!TWEENABLE.has(member.type) || member.readOnly || member.noAccess) fail(`TweenService:Create property named '${name}' cannot be tweened`);
				list.push({ name, member, to: coerce(member, value, target) });
			}
			const tween = new Instance(s.machine, "Tween");
			Object.assign(tween, { target, info, goals: list, elapsed: 0 });
			return tween;
		},
		GetValue: (s, [t, style, direction]) => Math.fround(ease(Math.min(1, Math.max(0, checkNumber(t, 1, "GetValue"))), style.name, direction.name)),
	},
});
behave("Tween", { get: { Instance: (t) => t.target, TweenInfo: (t) => t.info } });
const finishTween = (tween, state) => { tween.machine.tweens.delete(tween); tween.setRaw("PlaybackState", playback(state)); tween.fireEvent("Completed", playback(state)); };
behave("TweenBase", {
	methods: {
		Play: (t) => {
			if (t.machine.tweens.has(t)) return [];
			if (t.p.PlaybackState.name !== "Paused") { t.elapsed = 0; for (const g of t.goals) g.from = t.target.get(g.name); }
			// A newer tween on the same property takes it over.
			for (const other of [...t.machine.tweens]) if (other.target === t.target && other.goals.some((g) => t.goals.some((mine) => mine.name === g.name))) finishTween(other, "Cancelled");
			t.machine.tweens.add(t);
			t.setRaw("PlaybackState", playback(t.info.delay > 0 ? "Delayed" : "Playing"));
			return [];
		},
		Pause: (t) => { if (t.machine.tweens.delete(t)) t.setRaw("PlaybackState", playback("Paused")); return []; },
		Cancel: (t) => { if (t.machine.tweens.has(t) || t.p.PlaybackState.name === "Paused") finishTween(t, "Cancelled"); t.elapsed = 0; return []; },
	},
});
export function stepTweens(machine, dt) {
	for (const tween of [...machine.tweens]) {
		if (!machine.tweens.has(tween)) continue;
		if (tween.target.destroyed) { machine.tweens.delete(tween); continue; }
		tween.elapsed += dt;
		const { info } = tween;
		const cycle = (info.delay + info.time) + (info.reverses ? info.time : 0);
		const cycles = info.repeat < 0 ? Infinity : info.repeat + 1;
		const done = tween.elapsed >= cycle * cycles || cycle === 0;
		let at = done ? cycle : tween.elapsed % cycle;
		if (at < info.delay && !done) { if (tween.elapsed < info.delay) continue; at = info.delay; }
		at -= info.delay;
		if (tween.p.PlaybackState.name === "Delayed") tween.setRaw("PlaybackState", playback("Playing"));
		let t = info.time === 0 ? 1 : at / info.time;
		if (info.reverses && t > 1) t = 2 - t;
		if (done && info.reverses) t = 0;
		const k = ease(Math.min(1, Math.max(0, t)), info.style.name, info.direction.name);
		for (const g of tween.goals) {
			const value = done && !info.reverses ? g.to : mixValue(g.member.type, g.from, g.to, k);
			tween.target.set(g.name, value);
		}
		if (done && machine.tweens.has(tween)) finishTween(tween, "Completed");
	}
}

// ---------------------------------------------------------------- Sound

const soundLength = (s) => { let h = 0; for (const c of s.p.SoundId) h = (h * 31 + c.charCodeAt(0)) % 997; return 0.3 + (h / 997) * 1.2; };
const playSound = (s) => {
	if (s.p.SoundId === "") return [];
	const { machine } = s;
	if (s.p.Playing) s.p.TimePosition = 0; // otherwise it starts where a script last put it
	s.startedAt = world(s).time;
	const was = s.p.Playing;
	s.p.Playing = true;
	machine.sounds.add(s);
	if (!was) s.changed("Playing");
	s.fireEvent("Played", s.p.SoundId);
	return [];
};
const stopSound = (s, event = "Stopped") => { if (!s.p.Playing) return []; s.p.Playing = false; s.machine.sounds.delete(s); s.changed("Playing"); s.fireEvent(event, s.p.SoundId); return []; };
behave("Sound", {
	get: { IsPlaying: (s) => s.p.Playing, IsPaused: (s) => !s.p.Playing, IsLoaded: (s) => s.p.SoundId !== "", TimeLength: (s) => (s.p.SoundId ? soundLength(s) : 0), PlaybackLoudness: (s) => (s.p.Playing ? 200 : 0) },
	set: { Playing: (s, on) => (on ? playSound(s) : stopSound(s)) },
	changed: { SoundId: (s, id) => { if (id && !/^(rbxasset:\/\/|rbxassetid:\/\/\d+$|https?:\/\/)/.test(id)) s.machine.engineWarn("sound", `SoundId "${id}" is not a valid asset address`); } },
	methods: { Play: playSound, Stop: (s) => { s.p.TimePosition = 0; return stopSound(s); }, Pause: (s) => stopSound(s, "Paused"), Resume: (s) => { if (!s.p.Playing) { playSound(s); s.fireEvent("Resumed", s.p.SoundId); } return []; } },
});
export function stepSounds(machine, dt) {
	for (const s of [...machine.sounds]) {
		if (s.destroyed) { machine.sounds.delete(s); continue; }
		s.p.TimePosition += dt * s.p.PlaybackSpeed;
		if (s.p.TimePosition < soundLength(s)) continue;
		if (s.p.Looped) { s.p.TimePosition = 0; s.fireEvent("DidLoop", s.p.SoundId, 1); } else { s.p.Playing = false; s.p.TimePosition = 0; machine.sounds.delete(s); s.changed("Playing"); s.fireEvent("Ended", s.p.SoundId); }
	}
}
behave("SoundService", {
	methods: {
		PlayLocalSound: (s, [sound]) => { if (!sound?.isA?.("Sound")) fail("PlayLocalSound expects a Sound"); s.machine.localSounds++; return []; },
		SetListener: (s, [type, value]) => { if (type?.type?.name !== "ListenerType") fail("SetListener expects an Enum.ListenerType"); s.p.ListenerType = type; s.listener = value; return []; },
		GetListener: (s) => [s.p.ListenerType, s.listener], GetMixerTime: (s) => world(s).time,
	},
});
behave("AudioPlayer", { methods: { Play: () => [], Stop: () => [] } });
behave("HapticEffect", { methods: { Play: () => [], Stop: () => [], SetWaveformKeys: () => [], GetWaveformKeys: () => listToTable([]) } });
behave("HapticService", {
	methods: {
		IsVibrationSupported: (h) => h.machine.input.gamepad, IsMotorSupported: (h) => h.machine.input.gamepad,
		SetMotor: (h, [pad, motor, value]) => { (h.motors ??= {})[`${pad?.name} ${motor?.name}`] = checkNumber(value, 3, "SetMotor"); return []; },
		GetMotor: (h, [pad, motor]) => h.motors?.[`${pad?.name} ${motor?.name}`],
	},
});

// ---------------------------------------------------------------- Input

behave("UserInputService", {
	get: {
		KeyboardEnabled: (u) => u.machine.input.keyboard, MouseEnabled: (u) => u.machine.input.mouse, TouchEnabled: (u) => u.machine.input.touch, TouchScreenEnabled: (u) => u.machine.input.touch, GamepadEnabled: (u) => u.machine.input.gamepad,
		PreferredInput: (u) => enumItem("PreferredInput", u.machine.input.gamepad ? "Gamepad" : u.machine.input.touch ? "Touch" : "KeyboardAndMouse"),
	},
	methods: {
		IsKeyDown: (u, [key]) => { if (key?.type?.name !== "KeyCode") fail("IsKeyDown expects an Enum.KeyCode"); return u.machine.input.down.has(key.name); },
		IsMouseButtonPressed: (u, [button]) => u.machine.input.down.has(button.name),
		IsGamepadButtonDown: (u, [, key]) => u.machine.input.down.has(key.name),
		GetMouseDelta: (u) => (u.p.MouseBehavior.name === "Default" ? new Vector2() : u.machine.input.delta), // only reported while the mouse is locked
		GetMouseLocation: (u) => u.machine.input.position,
		GetKeysPressed: (u) => listToTable([...u.machine.input.down].filter((k) => !k.startsWith("Mouse")).map((k) => inputObject(u.machine, "Keyboard", "Begin", { key: k }))),
		GetMouseButtonsPressed: () => listToTable([]),
		GetLastInputType: (u) => enumItem("UserInputType", u.machine.input.last),
		GetFocusedTextBox: (u) => u.machine.focused ?? undefined,
		GetConnectedGamepads: (u) => listToTable(u.machine.input.gamepad ? [enumItem("UserInputType", "Gamepad1")] : []),
		GetNavigationGamepads: (u) => listToTable(u.machine.input.gamepad ? [enumItem("UserInputType", "Gamepad1")] : []),
		GetGamepadConnected: (u) => u.machine.input.gamepad,
		GetGamepadState: (u) => listToTable(u.machine.input.gamepad ? ["Thumbstick1", "Thumbstick2", "ButtonL2", "ButtonR2"].map((k) => inputObject(u.machine, "Gamepad1", "Change", { key: k, position: u.machine.input.sticks[k] ?? new Vector3() })) : []),
		GamepadSupports: (u) => u.machine.input.gamepad,
		GetStringForKeyCode: (u, [key]) => (key.name.length === 1 ? key.name : ({ Space: " " })[key.name] ?? ""),
		GetImageForKeyCode: () => "", GetSupportedGamepadKeyCodes: () => listToTable([]), SetNavigationGamepad: () => [], IsNavigationGamepad: () => true,
	},
});
export function inputObject(machine, type, state, { key = "Unknown", position = new Vector3(), delta = new Vector3() } = {}) {
	const input = new Instance(machine, "InputObject");
	input.p.UserInputType = enumItem("UserInputType", type);
	input.p.UserInputState = enumItem("UserInputState", state);
	input.p.KeyCode = enumItem("KeyCode", key);
	input.p.Position = position;
	input.p.Delta = delta;
	return input;
}
const bindAction = (c, name, fn, touchButton, priority, keys) => {
	if (typeof name !== "string" || !isFunction(fn)) fail("BindAction expects (name, function, createTouchButton, ...inputTypes)");
	c.machine.actions = c.machine.actions.filter((a) => a.name !== name);
	c.machine.actions.push({ name, fn, priority, keys, order: c.machine.actionOrder++ });
	c.machine.actions.sort((a, b) => b.priority - a.priority || b.order - a.order);
	return [];
};
behave("ContextActionService", {
	methods: {
		BindAction: (c, [name, fn, button, ...keys]) => bindAction(c, name, fn, button, 2000, keys),
		BindActionAtPriority: (c, [name, fn, button, priority, ...keys]) => bindAction(c, name, fn, button, priority instanceof EnumItem ? priority.value : checkNumber(priority, 4, "BindActionAtPriority"), keys),
		UnbindAction: (c, [name]) => { c.machine.actions = c.machine.actions.filter((a) => a.name !== name); return []; },
		UnbindAllActions: (c) => { c.machine.actions = []; return []; },
		GetButton: () => undefined, SetTitle: () => [], SetImage: () => [], SetPosition: () => [], SetDescription: () => [],
		GetAllBoundActionInfo: (c) => { const t = new LuaTable(); for (const a of c.machine.actions) t.set(a.name, dict({ inputTypes: listToTable(a.keys) })); return t; },
		GetBoundActionInfo: (c, [name]) => { const a = c.machine.actions.find((x) => x.name === name); return a ? dict({ inputTypes: listToTable(a.keys) }) : new LuaTable(); },
	},
});
behave("GuiService", {
	get: { TopbarInset: (g) => new Rect(new Vector2(0, 0), new Vector2(g.machine.viewport.x, g.machine.guiInset)), ReducedMotionEnabled: (g) => g.machine.reducedMotion },
	changed: { SelectedObject: (g, now) => { const old = g.selectedBefore; g.selectedBefore = now; if (old && !old.destroyed) old.fireEvent("SelectionLost"); now?.fireEvent("SelectionGained"); } },
	methods: {
		GetGuiInset: (g) => [new Vector2(0, g.machine.guiInset), new Vector2(0, 0)],
		GetInsetArea: (g, [kind]) => new Rect(new Vector2(0, kind?.name === "CoreUISafeInsets" || kind?.name === "TopbarSafeInsets" ? g.machine.guiInset : 0), new Vector2(g.machine.viewport.x, g.machine.viewport.y)),
		IsTenFootInterface: () => false, GetEmotesMenuOpen: () => false, SetEmotesMenuOpen: () => [], SetInspectMenuEnabled: () => [], GetInspectMenuEnabled: () => true, CloseInspectMenu: () => [],
		SetGameplayPausedNotificationEnabled: () => [], GetGameplayPausedNotificationEnabled: () => true, SendNotification: () => "notification", DismissNotification: () => true,
		Select: (g, [root]) => { g.set("SelectedObject", root.allDescendants().find((d) => d.isA("GuiObject") && d.p.Selectable && d.p.Visible)); return []; },
	},
});
const CORE_NAMES = new Set("ChatActive PointsNotificationsActive BadgesNotificationsActive ResetButtonCallback ChatMakeSystemMessage SendNotification TopbarEnabled DevConsoleVisible PromptSendFriendRequest PromptUnfriend PromptBlockPlayer PromptUnblockPlayer AvatarContextMenuEnabled AvatarContextMenuTarget AddAvatarContextMenuOption RemoveAvatarContextMenuOption AvatarContextMenuTheme CoreGuiChatConnections".split(" "));
behave("StarterGui", {
	methods: {
		SetCore: (s, [name, value]) => {
			if (!CORE_NAMES.has(name)) fail(`SetCore: ${name} is not a registered CoreScript member`);
			if (world(s).time - s.machine.startedAt < 0.3) fail(`SetCore: ${name} has not been registered by the CoreScripts`); // real timing: not ready on the first frames
			(s.core ??= {})[name] = value;
			return [];
		},
		GetCore: (s, [name]) => s.core?.[name],
		SetCoreGuiEnabled: (s, [type, on]) => { if (type?.type?.name !== "CoreGuiType" || typeof on !== "boolean") fail("SetCoreGuiEnabled expects (Enum.CoreGuiType, boolean)"); (s.coreGui ??= {})[type.name] = on; return []; },
		GetCoreGuiEnabled: (s, [type]) => s.coreGui?.[type.name] ?? true,
	},
});

// ---------------------------------------------------------------- small services

behave("Debris", { methods: { AddItem: (d, [item, time = 10]) => { if (!(item instanceof Instance)) fail("Debris:AddItem expects an Instance"); d.machine.scheduler.at(world(d).time + checkNumber(time, 2, "AddItem"), { run: () => item.destroy() }); return []; } } });
behave("CollectionService", {
	methods: {
		GetTagged: (c, [tag]) => listToTable([...(c.machine.tagged.get(tag) ?? [])].filter((i) => i.inTree)),
		HasTag: (c, [i, tag]) => i.tags?.has(tag) ?? false, AddTag: (c, [i, tag]) => { c.machine.addTag(i, tag); return []; }, RemoveTag: (c, [i, tag]) => { c.machine.removeTag(i, tag); return []; },
		GetTags: (c, [i]) => listToTable([...(i.tags ?? [])]), GetAllTags: (c) => listToTable([...c.machine.tagged.keys()]),
		GetInstanceAddedSignal: (c, [tag]) => c.signal(`+${tag}`), GetInstanceRemovedSignal: (c, [tag]) => c.signal(`-${tag}`),
	},
});
export function toJson(value, seen = new Set()) {
	if (value === undefined) return null;
	if (value instanceof LuaTable) {
		if (seen.has(value)) fail("Can't convert to JSON: circular table");
		seen.add(value);
		const n = value.length(), entries = [...value.entries()];
		let out;
		if (n > 0 || entries.length === 0) out = tableToList(value).map((v) => toJson(v, seen));
		else out = Object.fromEntries(entries.map(([k, v]) => [String(k), toJson(v, seen)]));
		seen.delete(value);
		return out;
	}
	if (typeof value === "number" && !Number.isFinite(value)) fail("Can't convert to JSON: number is not finite");
	return typeof value === "object" ? null : value;
}
export function fromJson(value) {
	if (Array.isArray(value)) return listToTable(value.map((v) => fromJson(v)));
	if (value && typeof value === "object") { const t = new LuaTable(); for (const [k, v] of Object.entries(value)) if (v !== null) t.set(k, fromJson(v)); return t; }
	return value === null ? undefined : value;
}
behave("HttpService", {
	methods: {
		JSONEncode: (h, [v]) => JSON.stringify(toJson(v)),
		JSONDecode: (h, [text]) => { let v; try { v = JSON.parse(text); } catch { fail("Can't parse JSON"); } return fromJson(v); },
		GenerateGUID: (h, [braces = true]) => {
			const r = () => Math.floor(world(h).random.next() * 65536).toString(16).padStart(4, "0").toUpperCase();
			const id = `${r()}${r()}-${r()}-4${r().slice(1)}-A${r().slice(1)}-${r()}${r()}${r()}`;
			return braces ? `{${id}}` : id;
		},
		UrlEncode: (h, [text]) => encodeURIComponent(text),
		GetAsync: () => fail("Http requests are not enabled. Enable via game settings"), PostAsync: () => fail("Http requests are not enabled. Enable via game settings"), RequestAsync: () => fail("Http requests are not enabled. Enable via game settings"),
	},
});
behave("GetTextBoundsParams", {});
behave("TextService", {
	methods: {
		GetTextSize: (t, [text, size, font, frame]) => { const r = measureText(String(text), checkNumber(size, 2, "GetTextSize"), fontFromEnum(font), frame.x || Infinity); return new Vector2(r.width, r.height); },
		GetTextBoundsAsync: (t, [params], thread) => later(t, thread, () => { const r = measureText(params.p.Text, params.p.Size, params.p.Font, params.p.Width > 0 ? params.p.Width : Infinity); return new Vector2(r.width, r.height); }, 0),
		GetFamilyInfoAsync: () => new LuaTable(),
	},
});
behave("ContentProvider", {
	methods: {
		PreloadAsync: (c, [list, fn], thread) => {
			if (!(list instanceof LuaTable)) fail("PreloadAsync expects an array");
			return later(c, thread, () => { if (fn) for (const item of tableToList(list)) c.machine.scheduler.spawn(fn, [typeof item === "string" ? item : item.name, enumItem("AssetFetchStatus", "Success")]); return []; });
		},
		GetAssetFetchStatus: () => enumItem("AssetFetchStatus", "Success"),
	},
});
behave("Lighting", {
	get: { TimeOfDay: (l) => { const t = l.p.ClockTime, pad = (n) => String(Math.floor(n)).padStart(2, "0"); return `${pad(t)}:${pad((t * 60) % 60)}:${pad((t * 3600) % 60)}`; } },
	set: { TimeOfDay: (l, text) => { const [h, m = 0, s = 0] = text.split(":").map(Number); l.setRaw("ClockTime", h + m / 60 + s / 3600); } },
	methods: { GetMinutesAfterMidnight: (l) => l.p.ClockTime * 60, SetMinutesAfterMidnight: (l, [m]) => { l.setRaw("ClockTime", (m / 60) % 24); return []; }, GetSunDirection: () => new Vector3(0, 1, 0), GetMoonDirection: () => new Vector3(0, -1, 0), GetMoonPhase: () => 0.75 },
});
behave("PhysicsService", {
	methods: {
		RegisterCollisionGroup: (p, [name]) => { (p.groups ??= new Set(["Default"])).add(name); return []; }, IsCollisionGroupRegistered: (p, [name]) => (p.groups ??= new Set(["Default"])).has(name),
		CollisionGroupSetCollidable: () => [], CollisionGroupsAreCollidable: () => true, GetMaxCollisionGroups: () => 32,
	},
});
behave("Stats", { methods: { GetTotalMemoryUsageMb: () => 400, GetMemoryUsageMbForTag: () => 10 }, get: { InstanceCount: (s) => s.machine.game.allDescendants().length } });
behave("ReplicatedFirst", { methods: { RemoveDefaultLoadingScreen: () => [] } });
behave("LocalizationService", { methods: { GetCountryRegionForPlayerAsync: () => "US" } });
behave("PolicyService", { methods: { GetPolicyInfoForPlayerAsync: (p, [player], thread) => later(p, thread, () => dict({ ArePaidRandomItemsRestricted: false, AreAdsAllowed: true, IsSubjectToChinaPolicies: false, IsPaidItemTradingAllowed: true, AllowedExternalLinkReferences: listToTable([]) })) } });
const ignore = (names) => Object.fromEntries(names.map((n) => [n, () => []]));
behave("AnalyticsService", { methods: ignore([...CLASSES.get("AnalyticsService").members.values()].filter((m) => m.owner === "AnalyticsService").map((m) => m.name)) });
behave("TextChatService", { methods: { DisplayBubble: () => [], CanUserChatAsync: () => true } });
behave("Teams", { methods: { GetTeams: (t) => listToTable(t.children) } });
behave("VRService", { methods: { GetUserCFrame: () => new CFrame(), GetUserCFrameEnabled: () => false, RecenterUserHeadCFrame: () => [] } });
behave("LogService", { methods: { GetLogHistory: () => listToTable([]) } });
behave("MaterialService", { methods: { GetMaterialVariant: () => undefined, SetBaseMaterialOverride: () => [], GetBaseMaterialOverride: () => "" } });
behave("Terrain", { methods: { Clear: () => [], FillBlock: () => [], FillBall: () => [], FillCylinder: () => [], SetMaterialColor: () => [] } });
behave("ParticleEmitter", { methods: { Emit: (e, [n = 16]) => { e.emitted = (e.emitted ?? 0) + checkNumber(n, 1, "Emit"); return []; }, Clear: () => [] } });
behave("Trail", { methods: { Clear: () => [] } });
behave("Beam", { methods: { SetTextureOffset: () => [] } });
behave("WireframeHandleAdornment", { methods: ignore(["AddLine", "AddLines", "AddPath", "AddText", "Clear"]) });
behave("Animator", {
	methods: {
		LoadAnimation: (a, [animation]) => { if (!animation?.isA?.("Animation")) fail("LoadAnimation expects an Animation"); const t = new Instance(a.machine, "AnimationTrack"); t.p.Animation = animation; return t; },
		GetPlayingAnimationTracks: () => listToTable([]), StepAnimations: () => [],
	},
});
behave("AnimationTrack", { methods: { Play: (t) => { t.p.IsPlaying = true; return []; }, Stop: (t) => { t.p.IsPlaying = false; t.fireEvent("Stopped"); return []; }, AdjustSpeed: () => [], AdjustWeight: () => [], GetMarkerReachedSignal: (t, [n]) => t.signal(`m:${n}`), GetTimeOfKeyframe: () => 0 } });
behave("UIPageLayout", { methods: { JumpTo: (l, [page]) => { const old = l.p.CurrentPage; l.setRaw("CurrentPage", page); if (old) l.fireEvent("PageLeave", old); l.fireEvent("PageEnter", page); return []; }, JumpToIndex: (l, [i]) => { l.setRaw("CurrentPage", l.parent.children.filter((c) => c.isA("GuiObject"))[i]); return []; }, Next: () => [], Previous: () => [] } });
behave("UIDragDetector", { methods: { AddConstraintFunction: () => undefined, SetDragStyleFunction: () => [], GetReferencePosition: () => new UDim2(), GetReferenceRotation: () => 0 } });
behave("BindableEvent", { methods: { Fire: (b, args) => { b.fireEvent("Event", ...args); return []; } } });
behave("BindableFunction", {
	methods: {
		Invoke: (b, args, thread) => {
			const fn = b.callbacks?.OnInvoke;
			if (!fn) fail("simulator: BindableFunction has no OnInvoke");
			b.machine.scheduler.runThen(fn, args, (values) => b.machine.scheduler.resume(thread, values), (error) => b.machine.failThread(thread, error));
			return YIELD;
		},
	},
});
behave("LocalizationTable", {});
behave("PathfindingService", {});

// ---------------------------------------------------------------- Players

behave("Players", {
	get: { LocalPlayer: (p) => p.machine.localPlayer ?? undefined, NumPlayers: (p) => p.children.length },
	methods: {
		GetPlayers: (p) => listToTable(p.children.filter((c) => c.className === "Player")),
		GetPlayerByUserId: (p, [id]) => p.children.find((c) => c.className === "Player" && c.p.UserId === id),
		GetPlayerFromCharacter: (p, [m]) => p.children.find((c) => c.className === "Player" && c.p.Character === m && m),
		GetNameFromUserIdAsync: (p, [id], thread) => later(p, thread, () => world(p).names.get(id) ?? fail(`Players:GetNameFromUserIdAsync() failed: Unknown user ${id}`)),
		GetUserIdFromNameAsync: (p, [name], thread) => later(p, thread, () => [...world(p).names].find(([, n]) => n === name)?.[0] ?? fail("Unknown user")),
		GetUserThumbnailAsync: (p, [id], thread) => later(p, thread, () => [`rbxthumb://type=AvatarHeadShot&id=${id}&w=150&h=150`, true]),
		GetFriendsAsync: (p, [id], thread) => later(p, thread, () => pages(p.machine, "FriendPages", [(world(p).friends.get(id) ?? []).map((f) => dict({ Id: f, Username: world(p).names.get(f) ?? `User${f}`, DisplayName: `User${f}`, IsOnline: true }))])),
	},
});
behave("Player", {
	methods: {
		Kick: (p, [message]) => { world(p).kick(p.p.UserId, message ?? ""); return []; },
		GetNetworkPing: (p) => world(p).latency * 2, GetJoinData: () => new LuaTable(), HasAppearanceLoaded: () => true, IsVerified: () => false,
		GetMouse: (p) => { clientOnly(p, "GetMouse"); return (p.machine.mouse ??= new Instance(p.machine, "Mouse")); },
		IsFriendsWithAsync: (p, [id], thread) => later(p, thread, () => (world(p).friends.get(p.p.UserId) ?? []).includes(id)),
		GetFriendsOnlineAsync: (p, args, thread) => later(p, thread, () => listToTable((world(p).friends.get(p.p.UserId) ?? []).map((f) => dict({ VisitorId: f, UserName: world(p).names.get(f) ?? `User${f}`, DisplayName: `User${f}` })))),
		IsInGroupAsync: () => false, GetRankInGroupAsync: () => 0, GetRoleInGroupAsync: () => "Guest",
		LoadCharacterAsync: () => [], ClearCharacterAppearance: () => [], DistanceFromCharacter: () => 0, RequestStreamAroundAsync: () => [],
		Move: (p, [v]) => { const h = p.p.Character?.children.find((c) => c.className === "Humanoid"); if (h) h.moveDirection = v; return []; },
		AddReplicationFocus: () => [], RemoveReplicationFocus: () => [],
	},
});
behave("Mouse", { get: { X: (m) => m.machine.input.position.x, Y: (m) => m.machine.input.position.y, ViewSizeX: (m) => m.machine.viewport.x, ViewSizeY: (m) => m.machine.viewport.y, Hit: (m) => { const r = cameraRay(m.machine.workspace.p.CurrentCamera, m.machine.input.position.x, m.machine.input.position.y); return CFrame.fromPosition(r.origin.add(r.direction.scale(1000))); } } });
const noModes = () => listToTable([]);
behave("PlayerScripts", { methods: { GetComputerCameraMovementModes: noModes, GetComputerMovementModes: noModes, GetTouchCameraMovementModes: noModes, GetTouchMovementModes: noModes } });

// ---------------------------------------------------------------- DataStoreService

const plainCopy = (value, path = "") => {
	if (value === undefined || typeof value === "boolean" || typeof value === "string") return value;
	if (typeof value === "number") return value !== value || Math.abs(value) === Infinity ? fail(`DataStore: ${path || "value"} is not a finite number and would be lost`) : value;
	if (value instanceof LuaTable) {
		const entries = [...value.entries()];
		const n = value.length();
		if (n > 0 && entries.length !== n) fail(`104: Cannot store Dictionary in data store. Mixed or sparse table at ${path || "root"}. Data stores can only accept valid UTF-8 characters.`);
		if (n > 0) return { list: entries.map(([k, v]) => plainCopy(v, `${path}[${k}]`)) };
		return { map: entries.map(([k, v]) => { if (typeof k !== "string") fail(`104: Cannot store Dictionary in data store: non-string key ${String(k)} at ${path || "root"}`); return [k, plainCopy(v, `${path}.${k}`)]; }) };
	}
	return fail(`104: Cannot store ${isBuffer(value) ? "buffer" : luaTypeOf(value)} in data store. Data stores can only accept valid UTF-8 characters.`);
};
const revive = (v) => (v?.list ? listToTable(v.list.map(revive)) : v?.map ? (() => { const t = new LuaTable(); for (const [k, x] of v.map) t.set(k, revive(x)); return t; })() : v);
const jsonSize = (v) => JSON.stringify(v ?? null).length;

function dataCall(store, thread, name, key, compute) {
	const { data } = world(store);
	if (store.machine.kind === "client") fail(`DataStore can't be accessed from client`);
	if (key !== undefined && (typeof key !== "string" || key.length === 0 || key.length > 50)) fail(`Argument 1: key name must be 1 to 50 characters`);
	data.calls.push({ time: world(store).time, name, store: store.storeName, key });
	return later(store, thread, () => {
		if (data.failNext > 0) { data.failNext--; data.failures++; fail(`502: API Services rejected request with error. HTTP 500 (Internal Server Error) (${name})`); }
		return compute(data.stores);
	}, data.delay);
}
const slot = (store) => { const { stores } = world(store).data; let s = stores.get(store.storeName); if (!s) stores.set(store.storeName, s = new Map()); return s; };
const keyInfo = (store, record) => { const info = new Instance(store.machine, "DataStoreKeyInfo"); info.p.Version = String(record.version); info.record = record; return info; };
const write = (store, key, value, ids, ordered) => {
	if (ordered && !Number.isInteger(value)) fail("OrderedDataStore values must be integers");
	const plain = plainCopy(value);
	if (jsonSize(plain) > 4194304) fail("105: Serialized value exceeds 4 MB limit");
	const old = slot(store).get(key);
	const record = { value: plain, version: (old?.version ?? 0) + 1, ids };
	slot(store).set(key, record);
	return record;
};
const isOrdered = (s) => s.className === "OrderedDataStore";
behave("DataStoreService", {
	methods: Object.fromEntries([["GetDataStore", "DataStore"], ["GetGlobalDataStore", "DataStore"], ["GetOrderedDataStore", "OrderedDataStore"]].map(([method, className]) => [method, (s, [name = "global", scope = "global"]) => {
		if (s.machine.kind === "client") fail("DataStore can't be accessed from client");
		if (typeof name !== "string" || name.length > 50 || !name) fail("DataStore name must be 1 to 50 characters");
		const store = new Instance(s.machine, className);
		store.storeName = `${className}/${scope}/${name}`;
		return store;
	}]).concat([["GetRequestBudgetForRequestType", (s) => world(s).data.budget], ["SetRateLimitForRequestType", () => []]])),
});
behave("GlobalDataStore", {
	methods: {
		GetAsync: (s, [key], thread) => dataCall(s, thread, "GetAsync", key ?? null, () => { const r = slot(s).get(key); return r ? [revive(r.value), keyInfo(s, r)] : [undefined, undefined]; }),
		SetAsync: (s, [key, value, ids], thread) => dataCall(s, thread, "SetAsync", key ?? null, () => String(write(s, key, value, ids, isOrdered(s)).version)),
		RemoveAsync: (s, [key], thread) => dataCall(s, thread, "RemoveAsync", key ?? null, () => { const r = slot(s).get(key); slot(s).delete(key); return r ? [revive(r.value), keyInfo(s, r)] : [undefined, undefined]; }),
		IncrementAsync: (s, [key, delta = 1], thread) => dataCall(s, thread, "IncrementAsync", key ?? null, () => { const v = (slot(s).get(key)?.value ?? 0) + delta; write(s, key, v, undefined, true); return v; }),
		UpdateAsync: (s, [key, fn], thread) => {
			if (!isFunction(fn)) fail("UpdateAsync expects a function");
			return dataCall(s, thread, "UpdateAsync", key ?? null, () => {
				const r = slot(s).get(key);
				const [value, ids] = s.machine.vm.call(fn, [revive(r?.value), r ? keyInfo(s, r) : undefined]); // must not yield, like the engine
				if (value === undefined) return [undefined, undefined];
				const record = write(s, key, value, ids, isOrdered(s));
				return [revive(record.value), keyInfo(s, record)];
			});
		},
	},
});
const pages = (machine, className, list) => { const p = new Instance(machine, className); p.pages = list.length ? list : [[]]; p.at = 0; return p; };
behave("OrderedDataStore", {
	methods: {
		GetSortedAsync: (s, [ascending, size, min, max], thread) => {
			if (!(size >= 1 && size <= 100)) fail("GetSortedAsync: page size must be 1 to 100");
			return dataCall(s, thread, "GetSortedAsync", undefined, () => {
				const all = [...slot(s)].filter(([, r]) => (min === undefined || r.value >= min) && (max === undefined || r.value <= max)).sort(([a, x], [b, y]) => (ascending ? x.value - y.value : y.value - x.value) || (a < b ? -1 : 1));
				const list = [];
				for (let i = 0; i < all.length; i += size) list.push(all.slice(i, i + size).map(([key, r]) => dict({ key, value: r.value })));
				return pages(s.machine, "DataStorePages", list);
			});
		},
	},
});
behave("Pages", {
	get: { IsFinished: (p) => p.at >= p.pages.length - 1 },
	methods: {
		GetCurrentPage: (p) => listToTable(p.pages[p.at]),
		AdvanceToNextPageAsync: (p, args, thread) => { if (p.at >= p.pages.length - 1) fail("No pages to advance to"); return later(p, thread, () => { p.at++; return []; }); },
	},
});
behave("DataStoreKeyInfo", { methods: { GetUserIds: (i) => i.record.ids ?? new LuaTable(), GetMetadata: () => new LuaTable() } });
behave("DataStoreSetOptions", { methods: { SetMetadata: () => [], GetMetadata: () => new LuaTable() } });

// MemoryStore: enough for a session lock or a shared list.
const memory = (s) => { const { memory: all } = world(s); let m = all.get(s.storeName); if (!m) all.set(s.storeName, m = new Map()); return m; };
behave("MemoryStoreService", { methods: Object.fromEntries(["SortedMap", "HashMap", "Queue"].map((kind) => [`Get${kind}`, (s, [name]) => { const m = new Instance(s.machine, `MemoryStore${kind}`); m.storeName = `${kind}/${name}`; return m; }])) });
const live = (s, key) => { const r = memory(s).get(key); return r && r.until > world(s).time ? r : undefined; };
const mapMethods = {
	GetAsync: (s, [key], thread) => later(s, thread, () => { const r = live(s, key); return [revive(r?.value), r?.sort]; }),
	SetAsync: (s, [key, value, seconds, sort], thread) => later(s, thread, () => { memory(s).set(key, { value: plainCopy(value), sort, until: world(s).time + seconds }); return true; }),
	RemoveAsync: (s, [key], thread) => later(s, thread, () => { memory(s).delete(key); return []; }),
	UpdateAsync: (s, [key, fn, seconds], thread) => later(s, thread, () => { const [value, sort] = s.machine.vm.call(fn, [revive(live(s, key)?.value)]); if (value === undefined) return undefined; memory(s).set(key, { value: plainCopy(value), sort, until: world(s).time + seconds }); return value; }),
};
behave("MemoryStoreHashMap", { methods: mapMethods });
behave("MemoryStoreSortedMap", { methods: mapMethods });
behave("MessagingService", { methods: { PublishAsync: () => [], SubscribeAsync: (m, [topic]) => new Signal(m.machine, topic).connect(() => {}) } });

// ---------------------------------------------------------------- Marketplace, badges, social

const prompt = (kind) => (m, [player, id]) => { if (!player?.isA?.("Player")) fail(`${kind}: argument 1 must be a Player`); if (typeof id !== "number") fail(`${kind}: argument 2 must be an id`); world(m).market.prompts.push({ time: world(m).time, kind, userId: player.p.UserId, id }); return []; };
behave("MarketplaceService", {
	methods: {
		PromptProductPurchase: prompt("product"), PromptGamePassPurchase: prompt("pass"), PromptPurchase: prompt("asset"), PromptPremiumPurchase: () => [], PromptBundlePurchase: prompt("bundle"),
		UserOwnsGamePassAsync: (m, [userId, id], thread) => later(m, thread, () => world(m).market.passes.has(`${userId}/${id}`)),
		PlayerOwnsAssetAsync: (m, args, thread) => later(m, thread, () => false),
		GetProductInfoAsync: (m, [id], thread) => later(m, thread, () => { if (!id) fail("Marketplace: product does not exist"); return dict({ Name: `Product ${id}`, Description: "", PriceInRobux: 99, IsForSale: true, AssetId: id }); }),
		GetDeveloperProductsAsync: (m, args, thread) => later(m, thread, () => pages(m.machine, "Pages", [[]])),
	},
});
behave("BadgeService", {
	methods: {
		AwardBadgeAsync: (b, [userId, id], thread) => later(b, thread, () => { world(b).badges.push({ userId, id }); return true; }),
		UserHasBadgeAsync: (b, [userId, id], thread) => later(b, thread, () => world(b).badges.some((x) => x.userId === userId && x.id === id)),
		CheckUserBadgesAsync: (b, args, thread) => later(b, thread, () => listToTable([])),
		GetBadgeInfoAsync: (b, [id], thread) => later(b, thread, () => dict({ Name: `Badge ${id}`, IsEnabled: true })),
	},
});
behave("SocialService", { methods: { CanSendGameInviteAsync: (s, args, thread) => later(s, thread, () => true), PromptGameInvite: (s, [player]) => { world(s).market.prompts.push({ kind: "invite", userId: player.p.UserId, time: world(s).time }); return []; } } });
behave("TeleportService", { methods: { TeleportAsync: () => [], GetTeleportSetting: () => undefined, SetTeleportSetting: () => [], GetLocalPlayerTeleportData: () => undefined, SetTeleportGui: () => [] } });
behave("UserService", { methods: { GetUserInfosByUserIdsAsync: (u, [ids], thread) => later(u, thread, () => listToTable(tableToList(ids).map((id) => dict({ Id: id, Username: world(u).names.get(id) ?? `User${id}`, DisplayName: world(u).names.get(id) ?? `User${id}`, HasVerifiedBadge: false })))) } });

export { dict, isA, geometry, Font, NumberRange, Color3 };
