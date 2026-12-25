// Reads a simulated client DataModel into the plain data that html.mjs and gl.js draw.
// Everything goes through luaIndex, the same door scripts use, so it does not depend on the simulator's insides.

const get = (object, key) => {
  try {
    return object?.luaIndex(key);
  } catch {
    return undefined; // the property does not exist on this class
  }
};
const typeOf = (value) => value?.luaTypeName ?? typeof value;
const round = (value) => Math.round(value * 1000) / 1000 || 0;

export const vec3 = (v) => [get(v, "X"), get(v, "Y"), get(v, "Z")].map(round);
const vec2 = (v) => [get(v, "X"), get(v, "Y")];
const color3 = (v) => [get(v, "R"), get(v, "G"), get(v, "B")].map(round);
const udim = (v) => [get(v, "Scale"), get(v, "Offset")];

// JS array from a Lua table, whatever the table class offers.
export function list(table) {
  if (Array.isArray(table)) return table;
  const out = [];
  if (!table?.get) return out;
  for (let i = 1; table.get(i) !== undefined; i++) out.push(table.get(i));
  return out;
}

export function cframe(cf) {
  const axis = (key) => ["X", "Y", "Z"].map((k) => Math.round(get(get(cf, key), k) * 1e5) / 1e5 || 0);
  const [x, y, look] = [axis("RightVector"), axis("UpVector"), axis("LookVector")];
  return [...vec3(get(cf, "Position")), x[0], y[0], -look[0] || 0, x[1], y[1], -look[1] || 0, x[2], y[2], -look[2] || 0];
}

export function plain(value) {
  switch (typeOf(value)) {
    case "Color3": return color3(value);
    case "Vector2": return vec2(value);
    case "Vector3": return vec3(value);
    case "CFrame": return cframe(value);
    case "UDim": return udim(value);
    case "UDim2": return [...udim(get(value, "X")), ...udim(get(value, "Y"))];
    case "EnumItem": return get(value, "Name");
    case "ColorSequence":
    case "NumberSequence": return list(get(value, "Keypoints")).map((k) => [get(k, "Time"), plain(get(k, "Value"))]);
    case "Font": return { family: get(value, "Family"), weight: get(get(value, "Weight"), "Value"), style: get(get(value, "Style"), "Name") };
    case "boolean": case "number": case "string": return value;
    default: return undefined;
  }
}

const GUI_OBJECT = ["Visible", "ZIndex", "Rotation", "BackgroundColor3", "BackgroundTransparency", "BorderSizePixel", "BorderColor3", "ClipsDescendants"];
const TEXT = ["Text", "TextColor3", "TextTransparency", "TextSize", "FontFace", "TextXAlignment", "TextYAlignment", "TextWrapped", "TextScaled", "RichText", "LineHeight", "MaxVisibleGraphemes", "TextTruncate", "TextStrokeTransparency", "TextStrokeColor3"];
const IMAGE = ["Image", "ImageColor3", "ImageTransparency"];
const PROPS = {
  ScreenGui: ["Enabled", "DisplayOrder"],
  BillboardGui: ["Enabled"],
  SurfaceGui: ["Enabled"],
  Frame: GUI_OBJECT,
  CanvasGroup: [...GUI_OBJECT, "GroupTransparency"],
  ScrollingFrame: [...GUI_OBJECT, "CanvasPosition", "AbsoluteCanvasSize", "ScrollBarThickness", "ScrollBarImageColor3", "ScrollBarImageTransparency"],
  ViewportFrame: GUI_OBJECT,
  ImageLabel: [...GUI_OBJECT, ...IMAGE],
  ImageButton: [...GUI_OBJECT, ...IMAGE],
  TextLabel: [...GUI_OBJECT, ...TEXT],
  TextButton: [...GUI_OBJECT, ...TEXT],
  TextBox: [...GUI_OBJECT, ...TEXT, "PlaceholderText", "PlaceholderColor3"],
  Path2D: ["Visible", "ZIndex", "Color3", "Thickness", "Closed", "Transparency"],
  UIStroke: ["Enabled", "Color", "Thickness", "Transparency", "ApplyStrokeMode", "LineJoinMode"],
  UIGradient: ["Enabled", "Color", "Transparency", "Rotation", "Offset"],
  UICorner: ["CornerRadius"],
  UIPadding: ["PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight"],
  UITextSizeConstraint: ["MaxTextSize", "MinTextSize"],
};

const childrenOf = (instance) => instance?.children ?? [];

export function guiTree(instance, scale = 1, path = "") {
  const cls = get(instance, "ClassName");
  const node = { cls, name: get(instance, "Name"), x: 0, y: 0, w: 0, h: 0, scale, props: {}, children: [] };
  node.path = path ? `${path}.${node.name}` : node.name;
  for (const key of PROPS[cls] ?? []) node.props[key] = plain(get(instance, key));
  if (node.props.Visible === false || node.props.Enabled === false) return node; // nothing below it can show
  const position = get(instance, "AbsolutePosition");
  if (position) {
    [node.x, node.y] = vec2(position);
    [node.w, node.h] = vec2(get(instance, "AbsoluteSize"));
  }
  const children = childrenOf(instance);
  for (const child of children) {
    if (get(child, "ClassName") === "UIScale") node.scale *= get(child, "Scale") ?? 1;
  }
  if (cls === "Path2D") {
    node.props.ControlPoints = (instance.controlPoints ?? []).map((point) => ({
      position: plain(get(point, "Position")),
      left: plain(get(point, "LeftTangent")),
      right: plain(get(point, "RightTangent")),
    }));
  }
  if (/^Text/.test(cls)) {
    const bounds = get(instance, "TextBounds");
    if (bounds) node.textBounds = vec2(bounds);
  }
  node.children = children.map((child) => guiTree(child, node.scale, node.path));
  return node;
}

function* descendants(instance) {
  for (const child of childrenOf(instance)) {
    yield child;
    yield* descendants(child);
  }
}

const isPart = (cls) => /^(Part|WedgePart|CornerWedgePart|MeshPart|TrussPart|Seat|SpawnLocation)$/.test(cls);
const attachmentWorld = (attachment) => cframe(get(attachment, "WorldCFrame"));

function partOf(instance, cls) {
  const size = vec3(get(instance, "Size"));
  const alpha = 1 - Math.max(get(instance, "Transparency") ?? 0, get(instance, "LocalTransparencyModifier") ?? 0);
  if (alpha <= 0.004) return null;
  let shape = cls === "WedgePart" ? "Wedge" : cls === "CornerWedgePart" ? "CornerWedge" : (plain(get(instance, "Shape")) ?? "Block");
  for (const child of childrenOf(instance)) {
    if (get(child, "ClassName") !== "SpecialMesh") continue;
    const scale = vec3(get(child, "Scale"));
    const kind = plain(get(child, "MeshType"));
    if (kind === "Sphere") shape = "Ball";
    if (kind === "Cylinder") shape = "Cylinder";
    scale.forEach((value, i) => (size[i] *= value));
  }
  const glow = plain(get(instance, "Material")) === "Neon" ? 1 : 0;
  return [shape, ...cframe(get(instance, "CFrame")), ...size, ...color3(get(instance, "Color")), round(alpha), glow];
}

function beamOf(instance) {
  const a0 = get(instance, "Attachment0");
  const a1 = get(instance, "Attachment1");
  if (get(instance, "Enabled") === false || !a0 || !a1) return null;
  const from = attachmentWorld(a0);
  const to = attachmentWorld(a1);
  const along = (cf, distance) => [0, 1, 2].map((i) => round(cf[i] + cf[3 + i * 3] * distance)); // beams bend along the attachment's X axis
  const fades = plain(get(instance, "Transparency"));
  if (fades.every(([, value]) => value >= 0.996)) return null;
  return {
    p: [from.slice(0, 3), along(from, get(instance, "CurveSize0") ?? 0), along(to, -(get(instance, "CurveSize1") ?? 0)), to.slice(0, 3)],
    side0: [from[5], from[8], from[11]], side1: [to[5], to[8], to[11]],
    w0: get(instance, "Width0"), w1: get(instance, "Width1"),
    colors: plain(get(instance, "Color")), fades,
    face: get(instance, "FaceCamera") === true, segments: get(instance, "Segments") ?? 10, emission: get(instance, "LightEmission") ?? 0,
  };
}

const NORMALS = { Front: [2, -1], Back: [2, 1], Right: [0, 1], Left: [0, -1], Top: [1, 1], Bottom: [1, -1] };
function lightOf(instance, cls) {
  const parent = get(instance, "Parent");
  if (get(instance, "Enabled") === false || !(get(instance, "Brightness") > 0) || !(get(instance, "Range") > 0)) return null;
  const parentClass = get(parent, "ClassName");
  const cf = parentClass === "Attachment" ? attachmentWorld(parent) : isPart(parentClass) ? cframe(get(parent, "CFrame")) : null;
  if (!cf) return null;
  const light = { p: cf.slice(0, 3), color: color3(get(instance, "Color")), brightness: get(instance, "Brightness"), range: get(instance, "Range") };
  if (cls !== "PointLight") {
    const [axis, sign] = NORMALS[plain(get(instance, "Face"))] ?? NORMALS.Front;
    light.dir = [0, 1, 2].map((i) => round(cf[3 + i * 3 + axis] * sign));
    light.cone = Math.min(170, get(instance, "Angle") ?? 90);
  }
  return light;
}

// Writing on a wall: the text labels of a SurfaceGui, placed by their offsets, on one face of a part.
export function panelOf(gui) {
  const board = get(gui, "Adornee") ?? get(gui, "Parent");
  if (get(gui, "Enabled") === false || !isPart(get(board, "ClassName"))) return null;
  const cf = cframe(get(board, "CFrame"));
  const size = vec3(get(board, "Size"));
  const axis = (i, k) => [0, 1, 2].map((r) => cf[3 + r * 3 + i] * k);
  const face = { Back: [0, 1, 2, 1, 1], Front: [0, 1, 2, -1, -1], Right: [2, 1, 0, -1, 1], Left: [2, 1, 0, 1, -1] }[plain(get(gui, "Face"))];
  if (!face) return null;
  const [across, up, out, mirror, side] = face;
  const pixels = get(gui, "PixelsPerStud") ?? 50;
  const normal = axis(out, side);
  return {
    at: [0, 1, 2].map((i) => cf[i] + normal[i] * (size[out] / 2 + 0.02)),
    right: axis(across, (size[across] / 2) * mirror), up: axis(up, size[up] / 2), normal,
    width: size[across] * pixels, height: size[up] * pixels, lit: get(gui, "LightInfluence") ?? 0,
    labels: childrenOf(gui).filter((label) => get(label, "ClassName") === "TextLabel").map((label) => {
      const [, x, , y] = plain(get(label, "Position"));
      const [, w, , h] = plain(get(label, "Size"));
      return { x, y, w, h, text: get(label, "Text"), size: get(label, "TextSize"), color: color3(get(label, "TextColor3")), alpha: 1 - get(label, "TextTransparency"), turn: get(label, "Rotation") ?? 0 };
    }),
  };
}

function lighting(service, camera) {
  const effects = [...childrenOf(service), ...childrenOf(camera)].filter((e) => get(e, "Enabled") !== false);
  const effect = (cls) => effects.find((e) => get(e, "ClassName") === cls);
  const bloom = effect("BloomEffect");
  const grade = effect("ColorCorrectionEffect");
  const atmosphere = effect("Atmosphere");
  const clock = get(service, "ClockTime") ?? 0;
  const day = clock > 6 && clock < 18;
  const angle = ((clock - 6) / 12) * Math.PI;
  const mix = (color) => color.map((v) => v * 1.0);
  const ambient = color3(get(service, "Ambient"));
  const outdoor = color3(get(service, "OutdoorAmbient"));
  const brightness = get(service, "Brightness") ?? 0;
  const density = atmosphere ? (get(atmosphere, "Density") ?? 0) : 0;
  const haze = atmosphere ? color3(get(atmosphere, "Color")) : null;
  return {
    ambient: mix(ambient.map((v, i) => Math.max(v, outdoor[i]))),
    sun: day ? [Math.cos(angle), Math.sin(angle), 0.35] : [0.3, 1, 0.2],
    sunColor: Array(3).fill(brightness * (day ? 0.35 : 0.08)),
    fogColor: haze && density > 0 ? haze.map((v) => v * Math.max(...ambient, 0.02)) : color3(get(service, "FogColor")),
    fogStart: get(service, "FogStart") ?? 0,
    fogEnd: density > 0 ? Math.min(get(service, "FogEnd") ?? 1e5, 180 / density) : (get(service, "FogEnd") ?? 1e5),
    bloom: 0.35 + (bloom ? (get(bloom, "Intensity") ?? 1) * 0.55 : 0),
    bloomThreshold: bloom ? Math.min(1.4, (get(bloom, "Threshold") ?? 2) * 0.5) : 0.9,
    exposure: get(service, "ExposureCompensation") ?? 0,
    tint: grade ? color3(get(grade, "TintColor")) : [1, 1, 1],
    grade: grade ? [get(grade, "Brightness"), get(grade, "Contrast"), get(grade, "Saturation")] : [0, 0, 0],
  };
}

const SPAN = { BoxHandleAdornment: 1, SphereHandleAdornment: 1, CylinderHandleAdornment: 1, LineHandleAdornment: 1, ConeHandleAdornment: 1 };
function adornmentOf(instance, cls) {
  const adornee = get(instance, "Adornee") ?? get(instance, "Parent");
  if (get(instance, "Visible") === false || !isPart(get(adornee, "ClassName"))) return null;
  const alpha = 1 - (get(instance, "Transparency") ?? 0);
  if (alpha <= 0.004) return null;
  const base = cframe(get(adornee, "CFrame"));
  const own = cframe(get(instance, "CFrame"));
  const cell = (m, r, c) => m[3 + r * 3 + c];
  const turn = [0, 1, 2].flatMap((r) => [0, 1, 2].map((c) => [0, 1, 2].reduce((sum, k) => sum + cell(base, r, k) * cell(own, k, c), 0)));
  const at = [0, 1, 2].map((r) => base[r] + [0, 1, 2].reduce((sum, k) => sum + cell(base, r, k) * own[k], 0));
  const radius = (get(instance, "Radius") ?? 0.5) * 2;
  const height = get(instance, "Height") ?? 1;
  let size = [radius, radius, radius];
  let shape = "Ball";
  if (cls === "BoxHandleAdornment") [shape, size] = ["Block", vec3(get(instance, "Size"))];
  if (cls === "CylinderHandleAdornment") [shape, size] = ["Block", [radius, radius, height]];
  if (cls === "LineHandleAdornment") {
    const length = get(instance, "Length") ?? 5;
    [shape, size] = ["Block", [0.06, 0.06, length]];
    [0, 1, 2].forEach((r) => (at[r] -= (turn[r * 3 + 2] * length) / 2));
  }
  return [shape, ...at.map(round), ...turn.map(round), ...size, ...color3(get(instance, "Color3")), round(alpha), 1];
}

export function sceneData(workspace, lightingService) {
  const camera = get(workspace, "CurrentCamera");
  const parts = [];
  const beams = [];
  const lights = [];
  const billboards = [];
  const highlights = [];
  const panels = [];
  const unsupported = {};
  for (const instance of descendants(workspace)) {
    const cls = get(instance, "ClassName");
    if (isPart(cls)) {
      const part = partOf(instance, cls);
      if (part) parts.push(part);
    } else if (cls === "Beam") {
      const beam = beamOf(instance);
      if (beam) beams.push(beam);
    } else if (/^(Point|Spot|Surface)Light$/.test(cls)) {
      const light = lightOf(instance, cls);
      if (light) lights.push(light);
    } else if (SPAN[cls]) {
      const part = adornmentOf(instance, cls);
      if (part) parts.push(part);
    } else if (cls === "SurfaceGui") {
      const panel = panelOf(instance);
      if (panel) panels.push(panel);
    } else if (cls === "BillboardGui") {
      billboards.push(instance);
    } else if (cls === "Highlight") {
      const target = get(instance, "Adornee") ?? get(instance, "Parent");
      if (get(instance, "Enabled") === false || !target) continue;
      const shape = [target, ...descendants(target)].flatMap((part) => (isPart(get(part, "ClassName")) ? [partOf(part, get(part, "ClassName"))] : [])).filter(Boolean);
      const paint = (color, transparency) => [...color3(get(instance, color)), round(1 - get(instance, transparency))];
      const highlight = { parts: shape, fill: paint("FillColor", "FillTransparency"), edge: paint("OutlineColor", "OutlineTransparency"), occluded: plain(get(instance, "DepthMode")) === "Occluded" };
      if (shape.length && highlight.fill[3] + highlight.edge[3] > 0.01) highlights.push(highlight);
    } else if (/^(ParticleEmitter|Trail|Decal|Texture|SelectionBox|WireframeHandleAdornment)$/.test(cls) && get(instance, "Enabled") !== false) {
      unsupported[cls] = (unsupported[cls] ?? 0) + 1;
    }
  }
  const focus = camera ? cframe(get(camera, "Focus")) : null;
  const cf = camera ? cframe(get(camera, "CFrame")) : [0, 5, 20, 1, 0, 0, 0, 1, 0, 0, 0, 1];
  const reach = focus ? Math.hypot(focus[0] - cf[0], focus[1] - cf[1], focus[2] - cf[2]) : 0;
  return {
    data: {
      camera: { cf, fov: get(camera, "FieldOfView") ?? 70, focus: reach > 4 && reach < 200 ? round(reach) : 24 },
      parts, beams, lights, highlights, panels,
      light: lighting(lightingService, camera),
    },
    billboards,
    unsupported,
  };
}
