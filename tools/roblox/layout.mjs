// GuiObject geometry. Sizes are computed on demand and cached until any interface property changes.
import { Vector2, Vector3, UDim2, listToTable, tableToList, Path2DControlPoint, Rect } from "./datatypes.mjs";
import { behave } from "./instance.mjs";
import { fail, LuaTable } from "./vm.mjs";

// ---------------------------------------------------------------- text width estimate

// Advance width per em of the line height (TextSize is the height of ascent + descent, not the em).
const FAMILY = {
	Oswald: { scale: 0.675, wide: 0.86 }, RobotoMono: { scale: 0.758, mono: 0.6 }, Inconsolata: { scale: 0.93, mono: 0.5 }, BuilderMono: { scale: 0.8, mono: 0.6 }, NotoSansMono: { scale: 0.75, mono: 0.6 },
	PressStart2P: { scale: 1, mono: 1 },
	PatrickHand: { scale: 0.739, wide: 0.79 }, TitilliumWeb: { scale: 0.657, wide: 0.9 }, Merriweather: { scale: 0.796, wide: 1.08 }, // measured from the fonts themselves
	default: { scale: 0.82, wide: 1 },
};
const families = new Map();
const NARROW = { i: 0.24, l: 0.24, j: 0.25, I: 0.28, t: 0.33, f: 0.33, r: 0.36, " ": 0.25, ".": 0.25, ",": 0.22, ":": 0.25, ";": 0.24, "'": 0.2, "|": 0.25, "!": 0.27, "-": 0.32, "(": 0.34, ")": 0.34, "[": 0.28, "]": 0.28, "/": 0.38, m: 0.86, w: 0.74, M: 0.86, W: 0.9, "%": 0.75, "@": 0.92 };
export function charWidth(char, font) {
	let family = families.get(font.family);
	if (!family) families.set(font.family, (family = FAMILY[/(\w+)\.json$/.exec(font.family)?.[1]] ?? FAMILY.default));
	if (family.mono) return family.mono * family.scale;
	const code = char.charCodeAt(0);
	const width = NARROW[char] ?? (code > 0x2e80 ? 1 : char >= "A" && char <= "Z" ? 0.63 : char >= "0" && char <= "9" ? 0.56 : 0.53);
	return width * family.wide * family.scale * (font.weight.value >= 600 ? 1.06 : 1);
}
const stripRich = (text) => text.replace(/<br\s*\/?>/gi, "\n").replace(/<[^<>]*>/g, "").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, "&");
export function measureText(text, size, font, maxWidth = Infinity, lineHeight = 1) {
	const space = charWidth(" ", font) * size;
	const wordWidth = (word) => { let w = 0; for (const c of word) w += charWidth(c, font); return w * size; };
	let width = 0, lines = 0;
	for (const paragraph of text.split("\n")) {
		lines++;
		let line = 0, first = true;
		for (const word of paragraph.split(" ")) {
			let w = wordWidth(word);
			if (!first && line + space + w > maxWidth) { width = Math.max(width, line); line = 0; lines++; first = true; }
			if (first && w > maxWidth && maxWidth > 0) { const extra = Math.ceil(w / maxWidth) - 1; lines += extra; width = maxWidth; w -= extra * maxWidth; }
			line += first ? w : space + w;
			first = false;
		}
		width = Math.max(width, line);
	}
	return { width: Math.ceil(Math.min(width, maxWidth)), height: Math.ceil(lines * size * lineHeight), lines };
}

// ---------------------------------------------------------------- geometry

const childOf = (gui, className) => { for (const c of gui.children) if (c.className === className) return c; return undefined; };
const isGuiObject = (inst) => inst.rc.info.ancestors.has("GuiObject");
const isCollector = (inst) => inst.rc.info.ancestors.has("LayerCollector");
const scaleOf = (gui) => { const s = childOf(gui, "UIScale"); return s ? s.p.Scale : 1; };
const pad = (udim, whole, scale) => udim.scale * whole + udim.offset * scale;

function guiParent(gui) {
	let node = gui.parent;
	while (node && !isGuiObject(node) && !isCollector(node)) node = node.parent; // folders are transparent to layout
	return node;
}

// Result: x, y, w, h in viewport pixels, scale = product of UIScales that applies to offsets of this object's children.
export function geometry(gui) {
	const { machine } = gui;
	if (gui.geo?.version === machine.layoutVersion) return gui.geo;
	if (isCollector(gui)) return (gui.geo = collectorGeometry(gui));
	const parent = guiParent(gui);
	if (!parent) return (gui.geo = finish(gui, null, 0, 0, sizeOf(gui, 0, 0, 1), machine.layoutVersion));
	const area = contentArea(parent);
	const layout = layoutOf(parent);
	if (layout) {
		arrange(parent, layout, area);
		if (gui.geo?.version === machine.layoutVersion) return gui.geo;
	}
	const size = sizeOf(gui, area.w, area.h, area.scale);
	const { Position: at, AnchorPoint: anchor } = gui.p;
	const x = area.x + pad(at.X, area.w, area.scale) - anchor.x * size.w, y = area.y + pad(at.Y, area.h, area.scale) - anchor.y * size.h;
	return (gui.geo = finish(gui, area, x, y, size, machine.layoutVersion));
}
const finish = (gui, area, x, y, size, version) => ({ version, x, y, w: size.w, h: size.h, scale: (area?.scale ?? 1) * scaleOf(gui), rotation: gui.p.Rotation ?? 0 });

function collectorGeometry(gui) {
	const version = gui.machine.layoutVersion;
	const scale = scaleOf(gui);
	if (gui.className === "ScreenGui") {
		const v = gui.machine.viewport;
		const inset = gui.p.IgnoreGuiInset || gui.p.ScreenInsets.name === "None" || gui.p.ScreenInsets.name === "DeviceSafeInsets" ? 0 : gui.machine.guiInset;
		return { version, x: 0, y: inset, w: v.x, h: v.y - inset, scale };
	}
	if (gui.className === "SurfaceGui") return { version, x: 0, y: 0, ...surfaceSize(gui), scale };
	const s = gui.p.Size;
	return { version, x: 0, y: 0, w: s.X.scale * 50 + s.X.offset, h: s.Y.scale * 50 + s.Y.offset, scale };
}
function surfaceSize(gui) {
	const part = gui.p.Adornee ?? gui.parent;
	if (gui.p.SizingMode.name === "PixelsPerStud" && part?.isA?.("BasePart")) {
		const s = part.p.Size, face = gui.p.Face.name, k = gui.p.PixelsPerStud;
		const [w, h] = face === "Front" || face === "Back" ? [s.x, s.y] : face === "Left" || face === "Right" ? [s.z, s.y] : [s.x, s.z];
		return { w: w * k, h: h * k };
	}
	return { w: gui.p.CanvasSize.x, h: gui.p.CanvasSize.y };
}
// Where children are placed: padding removed, scrolled canvas for ScrollingFrame.
function contentArea(parent) {
	const g = geometry(parent);
	let { x, y, w, h } = g;
	if (parent.className === "ScrollingFrame") {
		const canvas = canvasSize(parent, g);
		const bar = parent.p.ScrollBarThickness * 1;
		const barY = parent.p.VerticalScrollBarInset.name !== "None" && canvas.h > h ? bar : 0;
		x -= clampScroll(parent.p.CanvasPosition.x, canvas.w - w); y -= clampScroll(parent.p.CanvasPosition.y, canvas.h - h);
		w = Math.max(w - barY, canvas.w); h = Math.max(h, canvas.h);
	}
	return inset(parent, { x, y, w, h, scale: g.scale });
}
const clampScroll = (value, max) => Math.max(0, Math.min(value, Math.max(0, max)));
function inset(gui, area) {
	const p = childOf(gui, "UIPadding");
	if (!p) return area;
	const l = pad(p.p.PaddingLeft, area.w, area.scale), r = pad(p.p.PaddingRight, area.w, area.scale), t = pad(p.p.PaddingTop, area.h, area.scale), b = pad(p.p.PaddingBottom, area.h, area.scale);
	return { ...area, x: area.x + l, y: area.y + t, w: Math.max(0, area.w - l - r), h: Math.max(0, area.h - t - b) };
}
export function canvasSize(frame, g = geometry(frame)) {
	const c = frame.p.CanvasSize;
	let w = pad(c.X, g.w, g.scale), h = pad(c.Y, g.h, g.scale);
	const auto = frame.p.AutomaticCanvasSize.name;
	if (auto !== "None") {
		const content = contentExtent(frame, g.w, g.h, g.scale);
		if (auto.includes("X")) w = Math.max(w, content.w);
		if (auto.includes("Y")) h = Math.max(h, content.h);
	}
	return { w: Math.max(w, 0), h: Math.max(h, 0) };
}

// Size of an object inside a parent area. Automatic size grows from the content.
function sizeOf(gui, areaW, areaH, scale) {
	const s = gui.p.Size;
	const k = scale * scaleOf(gui);
	const mode = gui.p.SizeConstraint.name;
	const baseW = mode === "RelativeYY" ? areaH : areaW, baseH = mode === "RelativeXX" ? areaW : areaH;
	const own = scaleOf(gui);
	let w = (s.X.scale * baseW + s.X.offset * scale) * own, h = (s.Y.scale * baseH + s.Y.offset * scale) * own;
	const auto = gui.p.AutomaticSize.name;
	if (auto !== "None") {
		const content = contentExtent(gui, auto.includes("X") ? Math.max(w, 0) : w, h, k, auto.includes("X"));
		if (auto.includes("X")) w = Math.max(w, content.w);
		if (auto.includes("Y")) h = Math.max(h, content.h);
	}
	for (const c of gui.children) {
		if (c.className === "UISizeConstraint") {
			w = Math.min(c.p.MaxSize.x * k, Math.max(c.p.MinSize.x * k, w));
			h = Math.min(c.p.MaxSize.y * k, Math.max(c.p.MinSize.y * k, h));
		} else if (c.className === "UIAspectRatioConstraint") {
			const ratio = c.p.AspectRatio, byWidth = c.p.DominantAxis.name === "Width";
			if (c.p.AspectType.name === "FitWithinMaxSize") { if (w / ratio <= h) h = w / ratio; else w = h * ratio; } else if (byWidth) h = w / ratio; else w = h * ratio;
		}
	}
	return { w: Math.max(0, w), h: Math.max(0, h) };
}

const isText = (gui) => gui.className === "TextLabel" || gui.className === "TextButton" || gui.className === "TextBox";
export function textBounds(gui, width, scale) {
	const p = gui.p;
	let text = p.RichText ? stripRich(p.Text) : p.Text;
	if (gui.className === "TextBox" && text === "") text = p.PlaceholderText;
	if (text === "") return { width: 0, height: Math.ceil(p.TextSize * scale), lines: 1 };
	return measureText(text, p.TextSize * scale, p.FontFace, p.TextWrapped ? width : Infinity, p.LineHeight);
}
function contentExtent(gui, w, h, scale, freeWidth = false) {
	const p = childOf(gui, "UIPadding");
	const side = (udim, whole) => pad(udim, whole, scale);
	const padX = p ? side(p.p.PaddingLeft, w) + side(p.p.PaddingRight, w) : 0, padY = p ? side(p.p.PaddingTop, h) + side(p.p.PaddingBottom, h) : 0;
	const area = { x: 0, y: 0, w: Math.max(0, w - padX), h: Math.max(0, h - padY), scale };
	let cw = 0, ch = 0;
	if (isText(gui)) { const t = textBounds(gui, freeWidth ? Infinity : area.w, scale); cw = t.width; ch = t.height; }
	const layout = layoutOf(gui);
	if (layout) { const total = arrangement(gui, layout, area).total; cw = Math.max(cw, total.w); ch = Math.max(ch, total.h); } else {
		for (const c of guiChildren(gui)) {
			if (!c.p.Visible) continue;
			const s = sizeOf(c, area.w, area.h, scale), at = c.p.Position, a = c.p.AnchorPoint;
			// Scale parts would depend on the size being computed, so only offsets push the edge.
			cw = Math.max(cw, at.X.offset * scale + s.w * (1 - a.x) + at.X.scale * area.w);
			ch = Math.max(ch, at.Y.offset * scale + s.h * (1 - a.y) + at.Y.scale * area.h);
		}
	}
	return { w: cw + padX, h: ch + padY };
}

function* guiChildren(gui) { for (const c of gui.children) { if (isGuiObject(c)) yield c; else if (c.className === "Folder" || c.className === "Configuration") yield* guiChildren(c); } }
const layoutOf = (gui) => gui.children.find((c) => c.className === "UIListLayout" || c.className === "UIGridLayout" || c.className === "UIPageLayout");
function sorted(gui, layout) {
	const list = [...guiChildren(gui)].filter((c) => c.p.Visible);
	const byName = layout.p.SortOrder.name === "Name";
	return list.map((c, i) => [c, i]).sort(([a, i], [b, j]) => (byName ? (a.name < b.name ? -1 : a.name > b.name ? 1 : 0) : a.p.LayoutOrder - b.p.LayoutOrder) || i - j).map(([c]) => c);
}
const ALIGN = { Left: 0, Top: 0, Center: 0.5, Right: 1, Bottom: 1 };

function arrangement(gui, layout, area) {
	const items = sorted(gui, layout);
	const placed = [];
	const ax = ALIGN[layout.p.HorizontalAlignment.name], ay = ALIGN[layout.p.VerticalAlignment.name];
	if (layout.className === "UIGridLayout") {
		const cw = pad(layout.p.CellSize.X, area.w, area.scale), ch = pad(layout.p.CellSize.Y, area.h, area.scale);
		const gx = pad(layout.p.CellPadding.X, area.w, area.scale), gy = pad(layout.p.CellPadding.Y, area.h, area.scale);
		const across = layout.p.FillDirection.name === "Horizontal";
		let per = Math.max(1, Math.floor(((across ? area.w : area.h) + (across ? gx : gy) + 0.01) / ((across ? cw : ch) + (across ? gx : gy) || 1)));
		if (layout.p.FillDirectionMaxCells > 0) per = Math.min(per, layout.p.FillDirectionMaxCells);
		const lines = Math.ceil(items.length / per), wide = Math.min(per, items.length);
		const cols = across ? wide : lines, rows = across ? lines : wide;
		const total = { w: Math.max(0, cols * (cw + gx) - gx), h: Math.max(0, rows * (ch + gy) - gy) };
		const x0 = (area.w - total.w) * ax, y0 = (area.h - total.h) * ay;
		items.forEach((item, i) => {
			const a = i % per, b = Math.floor(i / per);
			placed.push([item, x0 + (across ? a : b) * (cw + gx), y0 + (across ? b : a) * (ch + gy), { w: cw, h: ch }]);
		});
		return { placed, total, cells: [cols, rows], cell: [cw, ch] };
	}
	if (layout.className === "UIPageLayout") {
		const index = Math.max(0, items.indexOf(layout.p.CurrentPage));
		items.forEach((item, i) => placed.push([item, (i - index) * area.w, 0, sizeOf(item, area.w, area.h, area.scale)]));
		return { placed, total: { w: area.w, h: area.h } };
	}
	const down = layout.p.FillDirection.name === "Vertical";
	const gap = pad(layout.p.Padding, down ? area.h : area.w, area.scale);
	const sizes = items.map((item) => sizeOf(item, area.w, area.h, area.scale));
	const main = down ? "h" : "w", cross = down ? "w" : "h";
	const room = down ? area.h : area.w;
	const rows = [];
	for (let i = 0; i < items.length; i++) {
		const row = rows.at(-1);
		if (!row || (layout.p.Wraps && row.length + gap + sizes[i][main] > room + 0.01)) rows.push({ from: i, to: i + 1, length: sizes[i][main], thick: sizes[i][cross] });
		else { row.to = i + 1; row.length += gap + sizes[i][main]; row.thick = Math.max(row.thick, sizes[i][cross]); }
	}
	const total = { [main]: Math.max(0, ...rows.map((r) => r.length)), [cross]: rows.reduce((sum, r) => sum + r.thick, 0) + gap * Math.max(0, rows.length - 1) };
	const alignMain = down ? ay : ax, alignCross = down ? ax : ay;
	let crossAt = ((down ? area.w : area.h) - total[cross]) * alignCross;
	const flex = layout.p[down ? "VerticalFlex" : "HorizontalFlex"].name;
	for (const row of rows) {
		const free = room - row.length, n = row.to - row.from;
		const growers = [];
		let ratio = 0;
		for (let i = row.from; i < row.to; i++) {
			const item = childOf(items[i], "UIFlexItem");
			const mode = item?.p.FlexMode.name ?? "None";
			const grow = mode === "Grow" || mode === "Fill" ? 1 : mode === "Custom" ? item.p.GrowRatio : flex === "Fill" && mode === "None" ? 1 : 0;
			growers.push(grow);
			ratio += grow;
		}
		if (free > 0 && ratio > 0) { for (let i = row.from; i < row.to; i++) sizes[i] = { ...sizes[i], [main]: sizes[i][main] + (free * growers[i - row.from]) / ratio }; total[main] = room; }
		let at = ratio > 0 && free > 0 ? 0 : free * alignMain, extra = 0;
		if (ratio === 0 && free > 0) {
			if (flex === "SpaceBetween" && n > 1) { at = 0; extra = free / (n - 1); }
			if (flex === "SpaceEvenly") { extra = free / (n + 1); at = extra; }
			if (flex === "SpaceAround") { extra = free / n; at = extra / 2; }
		}
		const line = layout.p.ItemLineAlignment.name;
		for (let i = row.from; i < row.to; i++) {
			const size = sizes[i];
			const inRow = line === "Start" ? 0 : line === "Center" ? 0.5 : line === "End" ? 1 : alignCross;
			const c = crossAt + (row.thick - size[cross]) * inRow;
			placed.push([items[i], down ? c : at, down ? at : c, size]);
			at += size[main] + gap + extra;
		}
		crossAt += row.thick + gap;
	}
	return { placed, total };
}
function arrange(parent, layout, area) {
	const version = parent.machine.layoutVersion;
	const { placed, total, cells, cell } = arrangement(parent, layout, area);
	layout.total = { version, ...total, cells, cell };
	for (const [item, x, y, size] of placed) item.geo = finish(item, area, area.x + x, area.y + y, size, version);
}
function layoutTotal(layout) {
	const parent = layout.parent;
	if (!parent || !(isGuiObject(parent) || isCollector(parent))) return { w: 0, h: 0 };
	if (layout.total?.version !== layout.machine.layoutVersion) arrange(parent, layout, contentArea(parent));
	return layout.total;
}

// ---------------------------------------------------------------- properties and hit testing

behave("GuiBase2d", {
	get: {
		AbsoluteSize: (g) => { const r = geometry(g); return new Vector2(r.w, r.h); },
		AbsolutePosition: (g) => { const r = geometry(g); return new Vector2(r.x, r.y - (g.machine.guiInsetOffset ?? 0)); },
		AbsoluteRotation: (g) => { let sum = 0; for (let n = g; n; n = n.parent) sum += n.p.Rotation ?? 0; return sum; },
	},
});
behave("UIGridStyleLayout", { get: { AbsoluteContentSize: (l) => { const t = layoutTotal(l); return new Vector2(t.w, t.h); } } });
behave("UIGridLayout", {
	get: {
		AbsoluteCellCount: (l) => new Vector2(...(layoutTotal(l).cells ?? [0, 0])),
		AbsoluteCellSize: (l) => new Vector2(...(layoutTotal(l).cell ?? [0, 0])),
	},
});
behave("ScrollingFrame", {
	get: {
		AbsoluteCanvasSize: (f) => { const c = canvasSize(f); return new Vector2(c.w, c.h); },
		AbsoluteWindowSize: (f) => { const g = geometry(f); return new Vector2(g.w, g.h); },
		CanvasPosition: (f) => {
			const c = canvasSize(f), g = geometry(f), at = f.p.CanvasPosition;
			return new Vector2(clampScroll(at.x, c.w - g.w), clampScroll(at.y, c.h - g.h));
		},
	},
	methods: { GetScrollVelocity: () => new Vector2(), ResetScrollVelocity: () => [] },
});
const boundsOf = (g) => { const r = geometry(g); return textBounds(g, r.w, r.scale); };
const textProps = {
	get: {
		TextBounds: (g) => { const t = boundsOf(g); return new Vector2(t.width, t.height); },
		TextFits: (g) => { const t = boundsOf(g), r = geometry(g); return t.width <= r.w + 0.5 && t.height <= r.h + 0.5; },
		ContentText: (g) => (g.p.RichText ? stripRich(g.p.Text) : g.p.Text),
		LocalizedText: (g) => g.p.Text,
	},
	set: { Font: (g, item) => { g.p.Font = item; g.setRaw("FontFace", g.machine.fontFromEnum(item)); } },
};
behave("TextLabel", textProps);
behave("TextButton", textProps);
behave("TextBox", {
	...textProps,
	methods: {
		CaptureFocus: (g) => { g.machine.focusTextBox(g); return []; },
		ReleaseFocus: (g, [submitted]) => { g.machine.releaseTextBox(submitted === true); return []; },
		IsFocused: (g) => g.machine.focused === g,
	},
});

// Every ancestor visible and enabled, and not clipped away.
export function isShown(gui) {
	for (let n = gui; n; n = n.parent) {
		if (isCollector(n)) return n.p.Enabled && n.inTree;
		if (isGuiObject(n) && !n.p.Visible) return false;
	}
	return false;
}
export function hits(gui, x, y) {
	for (let n = gui; n && !isCollector(n); n = n.parent) {
		if (!isGuiObject(n) || (n !== gui && !n.p.ClipsDescendants && n.className !== "ScrollingFrame" && n.className !== "CanvasGroup")) continue;
		const r = geometry(n);
		if (x < r.x || y < r.y || x > r.x + r.w || y > r.y + r.h) return false;
	}
	return true;
}
// Front to back.
export function objectsAt(playerGui, x, y) {
	const found = [];
	const guis = playerGui.children.filter((g) => g.className === "ScreenGui" && g.p.Enabled).map((g, i) => [g, i]).sort(([a, i], [b, j]) => a.p.DisplayOrder - b.p.DisplayOrder || i - j);
	const walk = (node) => {
		const kids = [...guiChildren(node)].map((c, i) => [c, i]).sort(([a, i], [b, j]) => a.p.ZIndex - b.p.ZIndex || i - j);
		for (const [c] of kids) {
			if (!c.p.Visible) continue;
			if (hits(c, x, y)) found.push(c);
			walk(c);
		}
	};
	for (const [gui] of guis) walk(gui);
	return found.reverse();
}
const atPoint = { methods: { GetGuiObjectsAtPosition: (g, [x, y]) => listToTable(objectsAt(g.className === "PlayerGui" ? g : { children: [g] }, x, y)) } };
behave("PlayerGui", atPoint);
behave("LayerCollector", atPoint);

// ---------------------------------------------------------------- Path2D

const straight = (points) => { let n = 0; for (let i = 1; i < points.length; i++) n += 1; return n; };
const pathSize = (path) => { const parent = path.parent && isGuiObject(path.parent) ? geometry(path.parent) : { w: 0, h: 0, x: 0, y: 0, scale: 1 }; return parent; };
const pixel = (udim2, g) => new Vector2(pad(udim2.X, g.w, g.scale), pad(udim2.Y, g.h, g.scale));
const point = (value) => (value instanceof Path2DControlPoint ? value : fail("Path2D: Path2DControlPoint expected"));
const pointIndex = (path, i) => (Number.isInteger(i) && i >= 1 && i <= (path.controlPoints?.length ?? 0) ? i : fail(`Path2D: control point index ${i} is out of range`));
function curve(path, t) {
	const points = path.controlPoints ?? [];
	if (points.length < 2) fail("Path2D needs at least 2 control points");
	const at = Math.min(Math.max(t, 0), 1) * straight(points), i = Math.min(points.length - 2, Math.floor(at)), k = at - i;
	const [a, b] = [points[i], points[i + 1]];
	const add = (p, q) => new UDim2(p.X.scale + q.X.scale, p.X.offset + q.X.offset, p.Y.scale + q.Y.scale, p.Y.offset + q.Y.offset);
	const mix = (p, q) => p.lerp(q, k);
	const [p0, p1, p2, p3] = [a.position, add(a.position, a.right), add(b.position, b.left), b.position];
	return mix(mix(mix(p0, p1), mix(p1, p2)), mix(mix(p1, p2), mix(p2, p3)));
}
const pathLength = (path) => { const g = pathSize(path); let sum = 0, last = null; for (let i = 0; i <= 60; i++) { const p = pixel(curve(path, i / 60), g); if (last) sum += Math.hypot(p.x - last.x, p.y - last.y); last = p; } return sum; };
const redraw = (path) => { path.machine.layoutVersion++; return []; };
behave("Path2D", {
	methods: {
		SetControlPoints: (path, [list]) => {
			if (!(list instanceof LuaTable)) fail("Path2D:SetControlPoints expects an array of Path2DControlPoint");
			const points = tableToList(list).map(point);
			if (points.length !== [...list.entries()].length) fail("Path2D:SetControlPoints: the array has holes");
			for (const p of points) if (![p.position.X.scale, p.position.Y.scale].every(Number.isFinite)) path.machine.engineWarn("nan", `Path2D control point is not finite (${path.fullName()})`);
			if (points.length > 50) path.machine.engineWarn("path2d", `Path2D has ${points.length} control points; the limit is 50 (${path.fullName()})`);
			path.controlPoints = points;
			return redraw(path);
		},
		GetControlPoints: (path) => listToTable(path.controlPoints ?? []),
		GetControlPoint: (path, [i]) => path.controlPoints[pointIndex(path, i) - 1],
		InsertControlPoint: (path, [i, p]) => { (path.controlPoints ??= []).splice(i - 1, 0, point(p)); return redraw(path); },
		RemoveControlPoint: (path, [i]) => { path.controlPoints.splice(pointIndex(path, i) - 1, 1); return redraw(path); },
		UpdateControlPoint: (path, [i, p]) => { path.controlPoints[pointIndex(path, i) - 1] = point(p); return redraw(path); },
		GetMaxControlPoints: () => 50,
		GetPositionOnCurve: (path, [t]) => curve(path, t),
		GetPositionOnCurveArcLength: (path, [t]) => curve(path, t),
		GetTangentOnCurve: (path, [t]) => { const g = pathSize(path), a = pixel(curve(path, Math.max(0, t - 0.01)), g), b = pixel(curve(path, Math.min(1, t + 0.01)), g); return new Vector2(b.x - a.x, b.y - a.y); },
		GetLength: (path) => pathLength(path),
		GetBoundingRect: (path) => {
			const g = pathSize(path), points = (path.controlPoints ?? []).map((p) => pixel(p.position, g));
			const xs = points.map((p) => p.x + g.x), ys = points.map((p) => p.y + g.y);
			return points.length ? new Rect(new Vector2(Math.min(...xs), Math.min(...ys)), new Vector2(Math.max(...xs), Math.max(...ys))) : new Rect();
		},
	},
});
export { Vector3 };
