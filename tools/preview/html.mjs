/*
	Snapshot of a ScreenGui tree -> HTML that lays pixels where Roblox would.
	Input nodes: { cls, name, x, y, w, h, scale, props, children } with x..h in absolute viewport pixels and
	`scale` the product of the UIScales above the node. Props hold plain values:
	Color3 [r, g, b] in 0..1; UDim2 [xs, xo, ys, yo]; UDim [s, o]; enums as their item name;
	sequences as [[time, value]]; FontFace { family, weight, style }.
*/

const n = (value, digits = 3) => {
  const text = Number(value).toFixed(digits);
  return text.includes(".") ? text.replace(/\.?0+$/, "") : text;
};
const px = (value) => `${n(value)}px`;
const clamp = (value, low = 0, high = 1) => Math.min(high, Math.max(low, value));
export const escapeHtml = (text) =>
  String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

const rgba = (color, alpha = 1) => {
  const [r, g, b] = (color ?? [1, 1, 1]).map((c) => Math.round(clamp(c) * 255));
  return alpha >= 1 ? `rgb(${r},${g},${b})` : `rgba(${r},${g},${b},${n(clamp(alpha))})`;
};
const mix = (a, b, t) => a.map((value, i) => value + (b[i] - value) * t);
const times = (a, b) => a.map((value, i) => value * b[i]);

function sample(sequence, t, blend) {
  if (t <= sequence[0][0]) return sequence[0][1];
  for (let i = 1; i < sequence.length; i++) {
    const [t1, v1] = sequence[i];
    const [t0, v0] = sequence[i - 1];
    if (t <= t1) return blend(v0, v1, t1 === t0 ? 1 : (t - t0) / (t1 - t0));
  }
  return sequence.at(-1)[1];
}

const isShown = (node) => node.props.Visible !== false && node.props.Enabled !== false;
const modifiers = (node, cls) => node.children.filter((child) => child.cls === cls);
const gradientOf = (node) => modifiers(node, "UIGradient").find((g) => g.props.Enabled !== false);

// A UIGradient multiplies the colour below it and stacks its transparency on top.
export function gradientCss(gradient, width, height, base, alpha) {
  const colors = gradient.props.Color ?? [[0, [1, 1, 1]], [1, [1, 1, 1]]];
  const fades = gradient.props.Transparency ?? [[0, 0], [1, 0]];
  const rotation = gradient.props.Rotation ?? 0;
  const [ox, oy] = gradient.props.Offset ?? [0, 0];
  const angle = (rotation * Math.PI) / 180;
  const dx = Math.cos(angle);
  const dy = Math.sin(angle);
  const length = Math.abs(width * dx) + Math.abs(height * dy) || 1;
  const shift = (ox * width * dx + oy * height * dy) / length;
  const stops = [...new Set([...colors, ...fades].map(([t]) => t))].sort((a, b) => a - b);
  const parts = stops.map((t) => {
    const color = times(base, sample(colors, t, mix));
    const fade = sample(fades, t, (a, b, k) => a + (b - a) * k);
    return `${rgba(color, alpha * (1 - fade))} ${n((t + shift) * 100, 2)}%`;
  });
  return `linear-gradient(${n(rotation + 90, 2)}deg,${parts.join(",")})`;
}

function cornerRadius(node) {
  const corner = modifiers(node, "UICorner")[0];
  if (!corner) return 0;
  const [scale, offset] = corner.props.CornerRadius ?? [0, 8];
  const short = Math.min(node.w, node.h);
  return Math.min(short / 2, scale * short + offset * node.scale);
}

const isText = (node) => /^Text(Label|Button|Box)$/.test(node.cls);

// Roblox sizes text so that one line of the font (ascent + descent) is TextSize pixels tall.
const FONTS = {
  Oswald: { css: "RbxOswald,RbxOswaldAlt,'Arial Narrow',Impact,sans-serif", line: 1.482, stretch: (weight) => (weight >= 600 ? 84 : weight >= 400 ? 80 : 76) },
  RobotoMono: { css: "RbxMono,RbxMonoAlt,Consolas,monospace", line: 1.319 },
  PatrickHand: { css: "'Patrick Hand','Ink Free','Segoe Print',cursive", line: 1.354 },
  TitilliumWeb: { css: "'Titillium Web',Bahnschrift,'Segoe UI',sans-serif", line: 1.521 },
  Merriweather: { css: "Merriweather,Georgia,serif", line: 1.257 },
  other: { css: "'Source Sans Pro','Source Sans 3',Arial,sans-serif", line: 1.257 },
};
function fontOf(face) {
  const family = /([^/]+)\.json$/.exec(face?.family ?? "")?.[1] ?? "other";
  return FONTS[family] ?? FONTS.other;
}

const RICH = { b: "font-weight:700", i: "font-style:italic", u: "text-decoration:underline", s: "text-decoration:line-through", uppercase: "text-transform:uppercase", uc: "text-transform:uppercase", smallcaps: "font-variant:small-caps", sc: "font-variant:small-caps" };
function cssColor(text) {
  const match = /^rgb\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)$/i.exec(text);
  if (match) return `rgb(${match[1]},${match[2]},${match[3]})`;
  return /^#[0-9a-f]{3,6}$/i.test(text) ? text : null;
}
export function richText(source, scale, lineRatio) {
  let out = "";
  const open = [];
  for (const token of source.split(/(<[^<>]*>)/)) {
    if (!token) continue;
    const tag = /^<\s*(\/?)\s*([a-z]+)([^>]*?)(\/?)>$/i.exec(token);
    if (!tag) {
      out += escapeHtml(token.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, "&"));
      continue;
    }
    const name = tag[2].toLowerCase();
    if (name === "br") out += "\n";
    else if (tag[1]) {
      if (open.at(-1) !== name) return null; // Roblox shows the raw text when tags do not match
      open.pop();
      out += "</span>";
    } else {
      const styles = [RICH[name] ?? ""];
      for (const [, key, , value] of tag[3].matchAll(/([a-z]+)\s*=\s*(["'])(.*?)\2/gi)) {
        if (name === "font" && key === "color" && cssColor(value)) styles.push(`color:${cssColor(value)};-webkit-text-fill-color:${cssColor(value)}`);
        if (name === "font" && key === "size") styles.push(`font-size:${px((Number(value) * scale) / lineRatio)}`);
        if (name === "font" && key === "transparency") styles.push(`opacity:${n(1 - Number(value))}`);
        if (name === "font" && key === "weight") styles.push(`font-weight:${{ thin: 100, light: 300, regular: 400, medium: 500, semibold: 600, bold: 700, heavy: 800 }[value.toLowerCase()] ?? value}`);
        if (name === "font" && key === "face" && /mono/i.test(value)) styles.push("font-family:RbxMono,RbxMonoAlt,monospace");
      }
      open.push(name);
      out += `<span style="${escapeHtml(styles.filter(Boolean).join(";"))}">`;
    }
  }
  return open.length ? null : out;
}

function textHtml(node, warn) {
  const p = node.props;
  let text = p.Text ?? "";
  let color = p.TextColor3;
  let alpha = 1 - (p.TextTransparency ?? 0);
  if (node.cls === "TextBox" && text === "") {
    text = p.PlaceholderText ?? "";
    color = p.PlaceholderColor3 ?? [0.7, 0.7, 0.7];
  }
  if (text === "") return "";
  if (p.MaxVisibleGraphemes >= 0) text = [...text].slice(0, p.MaxVisibleGraphemes).join("");
  const stroke = modifiers(node, "UIStroke").find((s) => s.props.Enabled !== false && s.props.ApplyStrokeMode !== "Border");
  if (alpha <= 0.001 && !(stroke && (stroke.props.Transparency ?? 0) < 1)) return "";

  const font = fontOf(p.FontFace);
  const size = (p.TextSize ?? 14) * node.scale;
  const justify = { Left: "flex-start", Center: "center", Right: "flex-end" }[p.TextXAlignment ?? "Center"];
  const align = { Top: "flex-start", Center: "center", Bottom: "flex-end" }[p.TextYAlignment ?? "Center"];
  const wraps = p.TextWrapped || p.TextScaled;
  const outer = [`justify-content:${justify}`, `align-items:${align}`];
  const padding = modifiers(node, "UIPadding")[0]?.props;
  if (padding) {
    const side = (value, whole) => px((value?.[0] ?? 0) * whole + (value?.[1] ?? 0) * node.scale);
    outer.push(`padding:${side(padding.PaddingTop, node.h)} ${side(padding.PaddingRight, node.w)} ${side(padding.PaddingBottom, node.h)} ${side(padding.PaddingLeft, node.w)}`);
  }
  const inner = [
    `font:${p.FontFace?.style === "Italic" ? "italic " : ""}${p.FontFace?.weight ?? 400} ${px(size / font.line)}/${px(size * (p.LineHeight ?? 1))} ${font.css}`,
    ...(font.stretch ? [`font-stretch:${font.stretch(p.FontFace?.weight ?? 400)}%`] : []),
    `text-align:${(p.TextXAlignment ?? "Center").toLowerCase()}`,
    `color:${rgba(color, alpha)}`,
  ];
  if (wraps) inner.push("white-space:pre-wrap", "max-width:100%", "overflow-wrap:break-word");
  if (p.TextTruncate && p.TextTruncate !== "None") inner.push("overflow:hidden", "text-overflow:ellipsis", "max-width:100%");
  const outline = stroke
    ? [(stroke.props.Thickness ?? 1) * node.scale, stroke.props.Color, 1 - (stroke.props.Transparency ?? 0)]
    : (p.TextStrokeTransparency ?? 1) < 1
      ? [1, p.TextStrokeColor3 ?? [0, 0, 0], 1 - p.TextStrokeTransparency]
      : null;
  if (outline) inner.push(`-webkit-text-stroke:${px(outline[0] * 2)} ${rgba(outline[1], outline[2])}`, "paint-order:stroke fill");
  const gradient = gradientOf(node);
  if (gradient) {
    // The gradient spans the label, not the glyphs, so it is painted at label size and clipped to the text.
    inner.push(`--g:${gradientCss(gradient, node.w, node.h, color ?? [1, 1, 1], alpha)}`);
    outer.push("--grad:1");
  }
  const content = (p.RichText && richText(text, node.scale, font.line)) || escapeHtml(text);
  if (!p.TextWrapped && !p.TextScaled && node.textBounds && node.textBounds[0] > node.w + 1.5) {
    warn(`text wider than its label: ${node.path} "${text.slice(0, 40)}" (${n(node.textBounds[0], 0)} > ${n(node.w, 0)})`);
  }
  if (wraps && !p.TextScaled && node.textBounds && node.textBounds[1] > node.h + 2) {
    warn(`wrapped text taller than its label: ${node.path} "${text.slice(0, 40)}" (${n(node.textBounds[1], 0)} > ${n(node.h, 0)})`);
  }
  const fit = p.TextScaled ? fitAttributes(node, font) : "";
  return `<div class="t${gradient ? " g" : ""}" style="${outer.join(";")}"${fit}><span style="${inner.join(";")}">${content}</span></div>`;
}

function fitAttributes(node, font) {
  const limit = modifiers(node, "UITextSizeConstraint")[0]?.props;
  const max = Math.min(100, limit?.MaxTextSize ?? 100) * node.scale;
  return ` data-fit="${n(max)},${n((limit?.MinTextSize ?? 1) * node.scale)},${font.line}"`;
}

function strokeHtml(node, stroke, radius) {
  const t = (stroke.props.Thickness ?? 1) * node.scale;
  const alpha = 1 - (stroke.props.Transparency ?? 0);
  if (alpha <= 0.001 || t <= 0) return "";
  const color = stroke.props.Color ?? [0, 0, 0];
  const round = radius > 0 || stroke.props.LineJoinMode !== "Miter" ? radius + t : 0;
  const box = `inset:${px(-t)};border-radius:${px(round)}`;
  const gradient = gradientOf(stroke);
  if (gradient) {
    return `<div class="r" style="${box};padding:${px(t)};background:${gradientCss(gradient, node.w + 2 * t, node.h + 2 * t, color, alpha)}"></div>`;
  }
  return `<div class="k" style="${box};border:${px(t)} solid ${rgba(color, alpha)}"></div>`;
}

function pathSvg(node, parent) {
  const points = node.props.ControlPoints ?? [];
  if (!isShown(node) || points.length < 2) return "";
  const at = ([xs, xo, ys, yo]) => [xs * parent.w + xo * parent.scale, ys * parent.h + yo * parent.scale];
  const list = points.map((point) => {
    const position = at(point.position);
    const add = (tangent) => {
      const [x, y] = at(tangent ?? [0, 0, 0, 0]);
      return [position[0] + x, position[1] + y];
    };
    return { position, left: add(point.left), right: add(point.right) };
  });
  const pair = (value) => `${n(value[0], 2)} ${n(value[1], 2)}`;
  let d = `M${pair(list[0].position)}`;
  const count = node.props.Closed ? list.length + 1 : list.length;
  for (let i = 1; i < count; i++) {
    const from = list[i - 1];
    const to = list[i % list.length];
    const straight = pair(from.right) === pair(from.position) && pair(to.left) === pair(to.position);
    d += straight ? `L${pair(to.position)}` : `C${pair(from.right)} ${pair(to.left)} ${pair(to.position)}`;
  }
  const alpha = 1 - (node.props.Transparency ?? 0);
  return `<svg style="z-index:${node.props.ZIndex ?? 1}"><path d="${d}" stroke="${rgba(node.props.Color3 ?? [0, 0, 0], alpha)}" stroke-width="${n((node.props.Thickness ?? 1) * parent.scale)}"/></svg>`;
}

function childrenHtml(node, context) {
  return node.children.map((child) => (child.cls === "Path2D" ? pathSvg(child, node) : nodeHtml(child, node, context))).join("");
}

const VISUAL = /^(Frame|CanvasGroup|ScrollingFrame|Text(Label|Button|Box)|Image(Label|Button)|ViewportFrame|VideoFrame)$/;

function nodeHtml(node, parent, context) {
  if (!VISUAL.test(node.cls)) {
    // A Folder between GUI objects draws nothing, but what is inside it still shows.
    return /^(Folder|Configuration)$/.test(node.cls) ? node.children.map((c) => nodeHtml(c, parent, context)).join("") : "";
  }
  if (!isShown(node)) return "";
  const p = node.props;
  const rotation = context.rotation + (p.Rotation ?? 0);
  if (rotation % 360 !== 0 && context.clipped) context.warn(`rotated inside a clipping frame, Roblox will not clip it: ${node.path}`);
  const style = [`left:${px(node.x - parent.x)}`, `top:${px(node.y - parent.y)}`, `width:${px(node.w)}`, `height:${px(node.h)}`];
  if (p.ZIndex !== 1 && p.ZIndex !== undefined) style.push(`z-index:${p.ZIndex}`);
  if (p.Rotation) style.push(`transform:rotate(${n(p.Rotation)}deg)`);

  const radius = cornerRadius(node);
  const alpha = 1 - (p.BackgroundTransparency ?? 0);
  const gradient = gradientOf(node);
  let background = "";
  if (alpha > 0.001) {
    background = gradient ? gradientCss(gradient, node.w, node.h, p.BackgroundColor3 ?? [1, 1, 1], alpha) : rgba(p.BackgroundColor3, alpha);
  }
  const strokes = modifiers(node, "UIStroke").filter((s) => s.props.Enabled !== false && !(isText(node) && s.props.ApplyStrokeMode !== "Border"));
  let content = strokes.map((s) => strokeHtml(node, s, radius)).join("");
  if ((p.BorderSizePixel ?? 0) > 0 && alpha > 0.001) {
    content += `<div class="k" style="inset:${-p.BorderSizePixel}px;border:${p.BorderSizePixel}px solid ${rgba(p.BorderColor3 ?? [0.1, 0.1, 0.1], alpha)}"></div>`;
  }
  if (isText(node)) content += textHtml(node, context.warn);
  if (/^Image/.test(node.cls) && p.Image && (p.ImageTransparency ?? 0) < 1) {
    content += imageHtml(node, radius, context);
  }
  if (node.cls === "ViewportFrame") content += `<div class="v">${escapeHtml(node.name)}</div>`;

  const group = node.cls === "CanvasGroup";
  const clips = (p.ClipsDescendants || group || node.cls === "ScrollingFrame") && (group || rotation % 360 === 0);
  const inner = childrenHtml(node, { ...context, rotation, clipped: !group && (context.clipped || clips) });
  if (group) {
    if (p.GroupTransparency) style.push(`opacity:${n(1 - p.GroupTransparency)}`);
    if (gradient?.props.Transparency) {
      style.push(`-webkit-mask-image:${gradientCss({ props: { ...gradient.props, Color: undefined } }, node.w, node.h, [0, 0, 0], 1)}`);
    }
  }
  if (inner && clips) content += `<div class="c" style="border-radius:${px(group ? radius : 0)}">${inner}</div>`;
  else content += inner;
  if (node.cls === "ScrollingFrame") content += scrollbarHtml(node);

  // Invisible leaves are dropped: they only make the file bigger.
  if (!content && !background) return "";
  if (background) style.push(`background:${background}`);
  if (radius) style.push(`border-radius:${px(radius)}`);
  const label = context.names && node.name !== node.cls ? ` title="${escapeHtml(node.name)}"` : "";
  return `<div class="o" style="${style.join(";")}"${label}>${content}</div>`;
}

function scrollbarHtml(node) {
  const p = node.props;
  const canvas = p.AbsoluteCanvasSize?.[1] ?? 0;
  if (canvas <= node.h + 1 || (p.ScrollBarThickness ?? 12) <= 0 || (p.ScrollBarImageTransparency ?? 0) >= 1) return "";
  const height = Math.max(16, (node.h * node.h) / canvas);
  const top = ((p.CanvasPosition?.[1] ?? 0) / canvas) * node.h;
  const color = rgba(p.ScrollBarImageColor3 ?? [0, 0, 0], 1 - (p.ScrollBarImageTransparency ?? 0));
  return `<div class="k" style="right:0;top:${px(top)};width:${px((p.ScrollBarThickness ?? 12) * node.scale)};height:${px(height)};background:${color}"></div>`;
}

// Engine textures cannot be shipped with a preview, so an image is a tinted block with its file name.
function imageHtml(node, radius, context) {
  const p = node.props;
  context.warn(`image not drawn: ${node.path} ${p.Image}`);
  const color = rgba(p.ImageColor3, (1 - (p.ImageTransparency ?? 0)) * 0.5);
  return `<div class="k" style="inset:0;border-radius:${px(radius)};background:radial-gradient(closest-side,${color},transparent)"></div>`;
}

export function renderGuis(guis, { width, height, warn = () => {}, names = true } = {}) {
  return guis
    .filter((gui) => gui.props.Enabled !== false)
    .map((gui, index) => ({ gui, index, order: gui.props.DisplayOrder ?? 0 }))
    .sort((a, b) => a.order - b.order || a.index - b.index)
    .map(({ gui, order }, index) => {
      const screen = { ...gui, x: 0, y: 0, w: width, h: height, scale: gui.scale ?? 1 };
      const body = childrenHtml(screen, { rotation: 0, clipped: false, warn, names });
      return `<section data-gui="${escapeHtml(gui.name)}" data-order="${order}" style="z-index:${index + 1}">${body}</section>`;
    })
    .join("\n");
}

export const GUI_CSS = `
/* Oswald and Roboto Mono are drawn with the installed fonts nearest to them, scaled to the same cap height and width. */
@font-face{font-family:RbxOswald;font-weight:200 700;src:local("Oswald"),local("Oswald Regular")}
@font-face{font-family:RbxOswaldAlt;font-weight:200 700;font-stretch:75% 100%;size-adjust:112.7%;ascent-override:105.9%;descent-override:25.6%;line-gap-override:0%;src:local("Bahnschrift")}
@font-face{font-family:RbxMono;font-weight:100 700;src:local("Roboto Mono"),local("RobotoMono-Regular")}
@font-face{font-family:RbxMonoAlt;font-weight:200 700;size-adjust:102.4%;ascent-override:102.3%;descent-override:26.5%;line-gap-override:0%;src:local("Cascadia Mono")}
.stage{position:relative;overflow:hidden;background:#000;user-select:none}
.stage section{position:absolute;inset:0;overflow:hidden;pointer-events:none}
.stage .o,.stage svg,.k,.r,.c,.t,.v{position:absolute;box-sizing:border-box}
.stage .o{z-index:1;isolation:isolate}
.stage svg{left:0;top:0;width:100%;height:100%;overflow:visible;fill:none;stroke-linejoin:round}
.t{inset:0;display:flex}
.t>span{white-space:pre;flex:none;font-kerning:normal}
.t.g>span{-webkit-text-fill-color:transparent;-webkit-background-clip:text;background-clip:text;background-image:var(--g)}
.c{inset:0;overflow:hidden}
.r{-webkit-mask:linear-gradient(#000 0 0) content-box,linear-gradient(#000 0 0);-webkit-mask-composite:xor;mask-composite:exclude}
.v{inset:0;display:grid;place-items:center;border:1px dashed #666;color:#888;font:11px monospace}
`;

// Runs in the page: TextScaled needs real glyph sizes, and gradients on text must span the label.
export const GUI_SCRIPT = `
document.fonts.ready.then(() => {
  for (const box of document.querySelectorAll(".t[data-fit]")) {
    const span = box.firstChild, [max, min, line] = box.dataset.fit.split(",").map(Number);
    const style = getComputedStyle(box);
    const w = box.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
    const h = box.clientHeight - parseFloat(style.paddingTop) - parseFloat(style.paddingBottom);
    let low = min, high = max;
    for (let i = 0; i < 12; i++) {
      const size = i ? (low + high) / 2 : max;
      span.style.fontSize = size / line + "px"; span.style.lineHeight = size + "px";
      const fits = span.scrollWidth <= w + 0.5 && span.offsetHeight <= h + 0.5;
      if (fits) { low = size; if (!i) break; } else high = size;
    }
    span.style.fontSize = low / line + "px"; span.style.lineHeight = low + "px";
  }
  for (const box of document.querySelectorAll(".t.g")) {
    const span = box.firstChild;
    span.style.backgroundSize = box.clientWidth + "px " + box.clientHeight + "px";
    span.style.backgroundPosition = -span.offsetLeft + "px " + -span.offsetTop + "px";
    span.style.backgroundRepeat = "no-repeat";
  }
  document.documentElement.dataset.ready = "1";
});
`;
