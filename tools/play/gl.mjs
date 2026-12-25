// Draws the simulated Workspace every frame: parts as instances, beams, lights, writing on walls, outlines, bloom and grade.
import { panelOf } from "../preview/snapshot.mjs";

const LIGHTS = 20;
const FLOATS = 20; // rotation 9, position 3, size 3, colour 3, alpha, glow

const VERTEX = `#version 300 es
precision highp float;
layout(location=0) in vec3 aPos; layout(location=1) in vec3 aNormal;
layout(location=2) in vec3 r0; layout(location=3) in vec3 r1; layout(location=4) in vec3 r2; layout(location=5) in vec3 iAt; layout(location=6) in vec3 iSize; layout(location=7) in vec3 iColor; layout(location=8) in vec2 iMix;
uniform mat4 uView, uProj; out vec3 vPos, vNormal, vColor; out vec2 vMix; out float vDepth;
void main(){ vec3 p=aPos*iSize; vec3 n=aNormal/max(iSize,vec3(.001));
  vPos=vec3(dot(r0,p),dot(r1,p),dot(r2,p))+iAt; vNormal=normalize(vec3(dot(r0,n),dot(r1,n),dot(r2,n)));
  vec4 eye=uView*vec4(vPos,1.); vColor=iColor; vMix=iMix; vDepth=length(eye.xyz); gl_Position=uProj*eye; }`;
const LIT = `uniform vec3 uAmbient; uniform int uCount; uniform vec4 uLight[${LIGHTS}]; uniform vec3 uLightColor[${LIGHTS}]; uniform vec4 uCone[${LIGHTS}];
vec3 lit(vec3 at, vec3 n){ vec3 sum=uAmbient; for(int i=0;i<uCount;i++){ vec3 d=uLight[i].xyz-at; float len=length(d), range=uLight[i].w; if(len>=range) continue;
  vec3 l=d/max(len,.001); float fall=1.-len/range; fall*=fall; if(uCone[i].w>-1.) fall*=smoothstep(uCone[i].w,mix(uCone[i].w,1.,.25),dot(-l,uCone[i].xyz));
  sum+=uLightColor[i]*fall*(.25+.75*max(dot(n,l),0.)); } return sum; }`;
const FRAGMENT = `#version 300 es
precision highp float; in vec3 vPos, vNormal, vColor; in vec2 vMix; in float vDepth; out vec4 o; ${LIT}
uniform vec3 uSun, uSunColor, uFogColor; uniform vec2 uFog;
void main(){ vec3 n=normalize(vNormal), base=pow(vColor,vec3(2.2)); vec3 c=vMix.y>.5 ? base*1.75 : base*(lit(vPos,n)+uSunColor*max(dot(n,uSun),0.));
  c=mix(c,uFogColor,clamp((vDepth-uFog.x)/max(uFog.y-uFog.x,.001),0.,1.)); o=vec4(c*vMix.x,vMix.x); }`;
const BEAM_V = `#version 300 es
precision highp float; layout(location=0) in vec3 aPos; layout(location=1) in vec4 aColor; uniform mat4 uView,uProj; out vec4 vColor; void main(){ vColor=aColor; gl_Position=uProj*uView*vec4(aPos,1.); }`;
const BEAM_F = `#version 300 es
precision highp float; in vec4 vColor; out vec4 o; void main(){ o=vec4(pow(vColor.rgb,vec3(2.2))*1.75*vColor.a,0.); }`;
const PANEL_V = `#version 300 es
precision highp float; layout(location=0) in vec3 aPos; layout(location=1) in vec2 aUv; uniform mat4 uView,uProj; out vec3 vPos; out vec2 vUv; void main(){ vPos=aPos; vUv=aUv; gl_Position=uProj*uView*vec4(aPos,1.); }`;
const PANEL_F = `#version 300 es
precision highp float; in vec3 vPos; in vec2 vUv; out vec4 o; ${LIT} uniform vec3 uNormal; uniform sampler2D uTex;
void main(){ vec4 ink=texture(uTex,vUv); if(ink.a<.01) discard; o=vec4(pow(ink.rgb/max(ink.a,.001),vec3(2.2))*lit(vPos,uNormal)*ink.a,ink.a); }`;
const SCREEN = `#version 300 es
out vec2 vUv; void main(){ vec2 p=vec2((gl_VertexID<<1)&2,gl_VertexID&2); vUv=p; gl_Position=vec4(p*2.-1.,0.,1.); }`;
const BLUR = `#version 300 es
precision highp float; in vec2 vUv; out vec4 o; uniform sampler2D uTex; uniform vec2 uStep; uniform float uThreshold;
void main(){ vec3 s=vec3(0.); float t=0.; for(int i=-5;i<=5;i++){ float w=exp(-float(i*i)/11.); vec3 c=texture(uTex,vUv+uStep*float(i)).rgb; if(uThreshold>=0.) c*=smoothstep(uThreshold,uThreshold+.6,max(c.r,max(c.g,c.b))); s+=min(c,vec3(6.))*w; t+=w; } o=vec4(s/t,1.); }`;
const FINAL = `#version 300 es
precision highp float; in vec2 vUv; out vec4 o; uniform sampler2D uTex,uB1,uB2; uniform float uBloom,uExposure,uTime; uniform vec3 uTint,uGrade;
void main(){ vec3 c=texture(uTex,vUv).rgb+uBloom*(texture(uB1,vUv).rgb*.55+texture(uB2,vUv).rgb*.5); c*=exp2(uExposure); c=c*(1.+c*.12)/(1.+c*.35); c=pow(max(c,0.),vec3(1./2.2));
  c=(c-.5)*(1.+uGrade.y)+.5+uGrade.x; float l=dot(c,vec3(.299,.587,.114)); c=mix(vec3(l),c,1.+uGrade.z)*uTint; float g=fract(sin(dot(gl_FragCoord.xy+uTime,vec2(12.9898,78.233)))*43758.5453); o=vec4(c+(g-.5)*.022,1.); }`;
const MASK_F = `#version 300 es
precision highp float; uniform sampler2D uDepth; out vec4 o; in vec3 vPos; void main(){ ivec2 q=ivec2(gl_FragCoord.xy); if(gl_FragCoord.z>max(max(texelFetch(uDepth,q,0).r,max(texelFetch(uDepth,q+ivec2(1,0),0).r,texelFetch(uDepth,q-ivec2(1,0),0).r)),max(texelFetch(uDepth,q+ivec2(0,1),0).r,texelFetch(uDepth,q-ivec2(0,1),0).r))+.00003+min(2.*fwidth(gl_FragCoord.z),.00012)) discard; o=vec4(1.); }`;
const TRACE = `#version 300 es
precision highp float; in vec2 vUv; out vec4 o; uniform sampler2D uTex; uniform vec4 uFill,uEdge; uniform float uWidth;
void main(){ vec2 px=uWidth/vec2(textureSize(uTex,0)); float a=texture(uTex,vUv).r,near=0.; for(int i=0;i<8;i++){ float t=float(i)*.7854; near=max(near,texture(uTex,vUv+vec2(cos(t),sin(t))*px).r); }
  float rim=near*(1.-a); o=vec4(pow(uFill.rgb,vec3(2.2))*uFill.a*a+pow(uEdge.rgb,vec3(2.2))*1.6*uEdge.a*rim, uFill.a*a+uEdge.a*rim); }`;

function shapes() {
  const c = (x, y, z) => [x / 2, y / 2, z / 2];
  const [a, b, cc, d, e, f, g, h] = [c(-1, -1, -1), c(1, -1, -1), c(1, 1, -1), c(-1, 1, -1), c(-1, -1, 1), c(1, -1, 1), c(1, 1, 1), c(-1, 1, 1)];
  const fan = (list) => list.flatMap((q) => (q.length === 4 ? [[q[0], q[1], q[2]], [q[0], q[2], q[3]]] : [q]));
  const round = [];
  for (let i = 0; i < 20; i++) {
    const at = (k) => [Math.cos((k / 20) * Math.PI * 2) / 2, Math.sin((k / 20) * Math.PI * 2) / 2];
    const [y0, z0] = at(i), [y1, z1] = at(i + 1);
    round.push([[-0.5, y0, z0], [0.5, y0, z0], [0.5, y1, z1], [-0.5, y1, z1]], [[0.5, 0, 0], [0.5, y1, z1], [0.5, y0, z0]], [[-0.5, 0, 0], [-0.5, y0, z0], [-0.5, y1, z1]]);
  }
  const ball = [], rings = 8, sides = 14;
  const spot = (i, j) => { const v = (i / rings) * Math.PI, u = (j / sides) * Math.PI * 2; return [Math.sin(v) * Math.cos(u) / 2, Math.cos(v) / 2, Math.sin(v) * Math.sin(u) / 2]; };
  for (let i = 0; i < rings; i++) for (let j = 0; j < sides; j++) { if (i > 0) ball.push([spot(i, j), spot(i + 1, j), spot(i, j + 1)]); if (i < rings - 1) ball.push([spot(i, j + 1), spot(i + 1, j), spot(i + 1, j + 1)]); }
  return { Ball: ball, Block: fan([[b, a, d, cc], [e, f, g, h], [a, e, h, d], [f, b, cc, g], [d, h, g, cc], [a, b, f, e]]), Wedge: fan([[e, f, g, h], [a, b, f, e], [a, e, h], [f, b, g], [b, a, h, g]]), Cylinder: fan(round) };
}

export function createRenderer(canvas) {
  const gl = canvas.getContext("webgl2", { antialias: false, alpha: false, powerPreference: "high-performance" });
  if (!gl) return null;
  gl.getExtension("EXT_color_buffer_float"); gl.getExtension("EXT_color_buffer_half_float"); gl.getExtension("OES_texture_float_linear");
  const program = (vertex, fragment) => {
    const p = gl.createProgram();
    for (const [type, text] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) { const s = gl.createShader(type); gl.shaderSource(s, text); gl.compileShader(s); if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s)); gl.attachShader(p, s); }
    gl.linkProgram(p); if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
    const u = {}; for (let i = 0; i < gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i++) { const name = gl.getActiveUniform(p, i).name.replace("[0]", ""); u[name] = gl.getUniformLocation(p, name); }
    return { p, u };
  };
  const [solid, beam, writing, blur, final, mask, trace] = [program(VERTEX, FRAGMENT), program(BEAM_V, BEAM_F), program(PANEL_V, PANEL_F), program(SCREEN, BLUR), program(SCREEN, FINAL), program(VERTEX, MASK_F), program(SCREEN, TRACE)];

  const sub = (p, q) => [p[0] - q[0], p[1] - q[1], p[2] - q[2]], cross = (p, q) => [p[1] * q[2] - p[2] * q[1], p[2] * q[0] - p[0] * q[2], p[0] * q[1] - p[1] * q[0]], unit = (p) => { const l = Math.hypot(...p) || 1; return p.map((v) => v / l); };
  const kinds = {};
  for (const [name, tris] of Object.entries(shapes())) {
    const flat = [];
    for (const [p, q, s] of tris) { let n = unit(cross(sub(q, p), sub(s, p))); const mid = [0, 1, 2].map((i) => (p[i] + q[i] + s[i]) / 3); if (n[0] * mid[0] + n[1] * mid[1] + n[2] * mid[2] < 0) n = n.map((v) => -v); for (const v of [p, q, s]) flat.push(...v, ...n); }
    const vao = gl.createVertexArray(); gl.bindVertexArray(vao);
    gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(flat), gl.STATIC_DRAW);
    for (const i of [0, 1]) { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, 3, gl.FLOAT, false, 24, i * 12); }
    const instances = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, instances);
    [[2, 3, 0], [3, 3, 3], [4, 3, 6], [5, 3, 9], [6, 3, 12], [7, 3, 15], [8, 2, 18]].forEach(([slot, size, at]) => { gl.enableVertexAttribArray(slot); gl.vertexAttribPointer(slot, size, gl.FLOAT, false, FLOATS * 4, at * 4); gl.vertexAttribDivisor(slot, 1); });
    kinds[name] = { vao, instances, vertices: flat.length / 6, solid: { data: new Float32Array(4096 * FLOATS), count: 0 }, clear: { data: new Float32Array(256 * FLOATS), count: 0 }, held: { data: new Float32Array(128 * FLOATS), count: 0 } };
  }
  const dynamic = (layout, stride) => { const vao = gl.createVertexArray(), buffer = gl.createBuffer(); gl.bindVertexArray(vao); gl.bindBuffer(gl.ARRAY_BUFFER, buffer); layout.forEach(([slot, size, at]) => { gl.enableVertexAttribArray(slot); gl.vertexAttribPointer(slot, size, gl.FLOAT, false, stride * 4, at * 4); }); return { vao, buffer }; };
  const beams = { ...dynamic([[0, 3, 0], [1, 4, 3]], 7), data: new Float32Array(7 * 60000), count: 0 };
  const empty = gl.createVertexArray();

  let targets = null;
  const texture = (w, h, format = gl.RGBA16F) => { const t = gl.createTexture(), fb = gl.createFramebuffer(); gl.bindTexture(gl.TEXTURE_2D, t); gl.texStorage2D(gl.TEXTURE_2D, 1, format, w, h); const smooth = format === gl.DEPTH_COMPONENT24 ? gl.NEAREST : gl.LINEAR; for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, smooth], [gl.TEXTURE_MAG_FILTER, smooth], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v); gl.bindFramebuffer(gl.FRAMEBUFFER, fb); gl.framebufferTexture2D(gl.FRAMEBUFFER, format === gl.DEPTH_COMPONENT24 ? gl.DEPTH_ATTACHMENT : gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0); return { t, fb, w, h }; };
  const free = (o) => { gl.deleteTexture(o.t); gl.deleteFramebuffer(o.fb); };
  function resize(w, h) {
    if (targets && targets.w === w && targets.h === h) return targets;
    if (targets) { [targets.color, targets.depth, targets.shape, ...targets.levels.flat()].forEach(free); gl.deleteFramebuffer(targets.msaa); targets.buffers.forEach((b) => gl.deleteRenderbuffer(b)); }
    const msaa = gl.createFramebuffer(), samples = Math.min(4, gl.getParameter(gl.MAX_SAMPLES)), buffers = [];
    gl.bindFramebuffer(gl.FRAMEBUFFER, msaa);
    for (const [slot, format] of [[gl.COLOR_ATTACHMENT0, gl.RGBA16F], [gl.DEPTH_ATTACHMENT, gl.DEPTH_COMPONENT24]]) { const b = gl.createRenderbuffer(); gl.bindRenderbuffer(gl.RENDERBUFFER, b); gl.renderbufferStorageMultisample(gl.RENDERBUFFER, samples, format, w, h); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, slot, gl.RENDERBUFFER, b); buffers.push(b); }
    return (targets = { w, h, msaa, buffers, color: texture(w, h), depth: texture(w, h, gl.DEPTH_COMPONENT24), shape: texture(w, h, gl.RGBA8), levels: [3, 10].map((k) => [texture(Math.ceil(w / k), Math.ceil(h / k)), texture(Math.ceil(w / k), Math.ceil(h / k))]) });
  }

  // ---- reading the simulated world ----
  const put = (list, part) => {
    const { CFrame: c, Size: s, Color: k } = part.p, glow = part.p.Material.name === "Neon" ? 1 : 0;
    let i = list.count * FLOATS;
    if (i + FLOATS > list.data.length) { const bigger = new Float32Array(list.data.length * 2); bigger.set(list.data); list.data = bigger; }
    const d = list.data;
    d[i++] = c.r00; d[i++] = c.r01; d[i++] = c.r02; d[i++] = c.r10; d[i++] = c.r11; d[i++] = c.r12; d[i++] = c.r20; d[i++] = c.r21; d[i++] = c.r22; d[i++] = c.x; d[i++] = c.y; d[i++] = c.z; d[i++] = s.x; d[i++] = s.y; d[i++] = s.z; d[i++] = k.r; d[i++] = k.g; d[i++] = k.b;
    d[i++] = 1 - Math.max(part.p.Transparency, part.p.LocalTransparencyModifier ?? 0); d[i] = glow;
    list.count++;
  };
  const kindOf = (part) => (part.className === "WedgePart" ? kinds.Wedge : kinds[part.p.Shape?.name] ?? kinds.Block);
  let lights, outlines, panels, eye;
  function visit(node) {
    for (const child of node.children) {
      const name = child.className;
      if (child.rc.isPart) {
        const { CFrame: c } = child.p, away = Math.abs(c.x - eye[0]) + Math.abs(c.z - eye[2]);
        if (c.y < 3000 && away < 900) { const alpha = 1 - Math.max(child.p.Transparency, child.p.LocalTransparencyModifier ?? 0); if (alpha > 0.004) put(alpha > 0.995 ? kindOf(child).solid : kindOf(child).clear, child); }
      } else if (name === "PointLight" || name === "SpotLight") {
        const { Enabled: on, Brightness: b, Range: r } = child.p;
        if (on && b > 0.01 && r > 0) {
          const host = child.parent, cf = host.className === "Attachment" ? host.get("WorldCFrame") : host.p.CFrame, d = Math.hypot(cf.x - eye[0], cf.y - eye[1], cf.z - eye[2]) - r;
          if (d < 160) lights.push({ d, at: [cf.x, cf.y, cf.z, r], color: [child.p.Color.r, child.p.Color.g, child.p.Color.b].map((v) => v ** 2.2 * b), cone: name === "SpotLight" ? [-cf.r02, -cf.r12, -cf.r22, Math.cos((Math.min(170, child.p.Angle) * Math.PI) / 360)] : [0, 0, 0, -2] });
        }
      } else if (name === "Beam") { if (child.p.Enabled) ribbon(child); }
      else if (name === "Highlight") { if (child.p.Enabled && (child.p.Adornee ?? child.parent)) outlines.push(child); }
      else if (name === "SurfaceGui") panels.push(child);
      if (child.children.length) visit(child);
    }
  }
  const sample = (keys, t) => { let i = 1; while (i < keys.length - 1 && t > keys[i].time) i++; const a = keys[i - 1], b = keys[i] ?? a, k = b.time === a.time ? 0 : Math.min(1, Math.max(0, (t - a.time) / (b.time - a.time))); return a.value + (b.value - a.value) * k; };
  function ribbon(b) {
    const { Attachment0: a0, Attachment1: a1, Brightness: bright, Width0: w0, Width1: w1 } = b.p;
    if (!a0 || !a1 || bright < 0.004) return;
    const A = a0.get("WorldCFrame"), B = a1.get("WorldCFrame");
    if (A.y > 3000) return;
    const s0 = b.p.CurveSize0, s1 = b.p.CurveSize1, count = Math.max(1, Math.min(b.p.Segments, 30)), color = b.p.Color.keypoints[0].value, fades = b.p.Transparency.keypoints, face = b.p.FaceCamera;
    const P = [[A.x, A.y, A.z], [A.x + A.r00 * s0, A.y + A.r10 * s0, A.z + A.r20 * s0], [B.x - B.r00 * s1, B.y - B.r10 * s1, B.z - B.r20 * s1], [B.x, B.y, B.z]];
    const at = (t) => { const k = 1 - t; return [0, 1, 2].map((i) => k * k * k * P[0][i] + 3 * k * k * t * P[1][i] + 3 * k * t * t * P[2][i] + t * t * t * P[3][i]); };
    let last = null;
    for (let i = 0; i <= count; i++) {
      const t = i / count, p = at(t), w = (w0 + (w1 - w0) * t) / 2;
      const side = face ? unit(cross(sub(at(Math.min(1, t + 0.01)), at(Math.max(0, t - 0.01))), sub(eye, p))) : [A.r01 + (B.r01 - A.r01) * t, A.r11 + (B.r11 - A.r11) * t, A.r21 + (B.r21 - A.r21) * t];
      const row = [p[0] + side[0] * w, p[1] + side[1] * w, p[2] + side[2] * w, p[0] - side[0] * w, p[1] - side[1] * w, p[2] - side[2] * w, (1 - sample(fades, t)) * Math.min(bright, 4)];
      if (last && beams.count < 59990) for (const [r, o] of [[last, 0], [last, 3], [row, 3], [last, 0], [row, 3], [row, 0]]) { const j = beams.count++ * 7, d = beams.data; d[j] = r[o]; d[j + 1] = r[o + 1]; d[j + 2] = r[o + 2]; d[j + 3] = color.r; d[j + 4] = color.g; d[j + 5] = color.b; d[j + 6] = r[6]; }
      last = row;
    }
  }
  const drawKind = (program, which) => { for (const kind of Object.values(kinds)) { const list = kind[which]; if (!list.count) continue; gl.bindVertexArray(kind.vao); gl.bindBuffer(gl.ARRAY_BUFFER, kind.instances); gl.bufferData(gl.ARRAY_BUFFER, list.data.subarray(0, list.count * FLOATS), gl.DYNAMIC_DRAW); gl.drawArraysInstanced(gl.TRIANGLES, 0, kind.vertices, list.count); } };
  const written = new Map();
  function panelMesh(gui) {
    if (written.has(gui)) return written.get(gui);
    const panel = panelOf(gui); if (!panel) return null;
    const page = document.createElement("canvas"), k = Math.min(1, 2048 / panel.width); page.width = panel.width * k; page.height = panel.height * k;
    const pen = page.getContext("2d");
    for (const l of panel.labels) { pen.save(); pen.scale(k, k); pen.translate(l.x + l.w / 2, l.y + l.h / 2); pen.rotate((l.turn * Math.PI) / 180); pen.font = `${l.size / 1.354}px "Patrick Hand","Ink Free",cursive`; pen.textBaseline = "middle"; pen.globalAlpha = l.alpha; pen.fillStyle = `rgb(${l.color.map((v) => Math.round(v * 255)).join()})`; pen.fillText(l.text, -l.w / 2, 0); pen.restore(); }
    const t = gl.createTexture(); gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, t); gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, page); gl.generateMipmap(gl.TEXTURE_2D);
    const mesh = dynamic([[0, 3, 0], [1, 2, 3]], 5), flat = [];
    for (const [x, y] of [[-1, 1], [-1, -1], [1, -1], [-1, 1], [1, -1], [1, 1]]) flat.push(...[0, 1, 2].map((i) => panel.at[i] + panel.right[i] * x + panel.up[i] * y), (x + 1) / 2, (1 - y) / 2);
    gl.bindBuffer(gl.ARRAY_BUFFER, mesh.buffer); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(flat), gl.STATIC_DRAW);
    const made = { ...mesh, t, normal: panel.normal }; written.set(gui, made); return made;
  }
  const linear = (c) => [c.r ** 2.2, c.g ** 2.2, c.b ** 2.2];

  function draw(workspace, lighting, width, height, time) {
    const T = resize(width, height), camera = workspace.p.CurrentCamera, cf = camera.p.CFrame, light = lighting.p;
    eye = [cf.x, cf.y, cf.z];
    for (const kind of Object.values(kinds)) kind.solid.count = kind.clear.count = 0;
    lights = []; outlines = []; panels = []; beams.count = 0;
    visit(workspace);
    lights.sort((a, b) => a.d - b.d); lights.length = Math.min(lights.length, LIGHTS);
    const x = [cf.r00, cf.r10, cf.r20], y = [cf.r01, cf.r11, cf.r21], z = [cf.r02, cf.r12, cf.r22], dot = (p, q) => p[0] * q[0] + p[1] * q[1] + p[2] * q[2];
    const V = [x[0], y[0], z[0], 0, x[1], y[1], z[1], 0, x[2], y[2], z[2], 0, -dot(x, eye), -dot(y, eye), -dot(z, eye), 1];
    const near = 0.25, far = 1600, s = 1 / Math.tan((camera.p.FieldOfView * Math.PI) / 360);
    const P = [(s * height) / width, 0, 0, 0, 0, s, 0, 0, 0, 0, (far + near) / (near - far), -1, 0, 0, (2 * far * near) / (near - far), 0];
    const matrices = (u) => { gl.uniformMatrix4fv(u.uView, false, V); gl.uniformMatrix4fv(u.uProj, false, P); };
    const illuminate = (u) => { const a = light.Ambient, o = light.OutdoorAmbient; gl.uniform3f(u.uAmbient, Math.max(a.r, o.r), Math.max(a.g, o.g), Math.max(a.b, o.b)); gl.uniform1i(u.uCount, lights.length); if (lights.length) { gl.uniform4fv(u.uLight, lights.flatMap((l) => l.at)); gl.uniform3fv(u.uLightColor, lights.flatMap((l) => l.color)); gl.uniform4fv(u.uCone, lights.flatMap((l) => l.cone)); } };
    const fog = linear(light.FogColor);
    gl.bindFramebuffer(gl.FRAMEBUFFER, T.msaa); gl.viewport(0, 0, width, height); gl.clearColor(0, 0, 0, 1); gl.depthMask(true); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT); gl.enable(gl.DEPTH_TEST); gl.disable(gl.BLEND);
    gl.useProgram(solid.p); matrices(solid.u); illuminate(solid.u);
    const day = light.ClockTime > 6 && light.ClockTime < 18, angle = ((light.ClockTime - 6) / 12) * Math.PI;
    gl.uniform3fv(solid.u.uSun, unit(day ? [Math.cos(angle), Math.sin(angle), 0.35] : [0.3, 1, 0.2])); gl.uniform3fv(solid.u.uSunColor, Array(3).fill(light.Brightness * (day ? 0.35 : 0.08)));
    gl.uniform3fv(solid.u.uFogColor, fog); gl.uniform2f(solid.u.uFog, light.FogStart, light.FogEnd);
    drawKind(solid, "solid");
    gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); gl.depthMask(false);
    if (panels.length) { gl.useProgram(writing.p); matrices(writing.u); illuminate(writing.u); gl.uniform1i(writing.u.uTex, 0); gl.activeTexture(gl.TEXTURE0); for (const gui of panels) { const m = panelMesh(gui); if (!m) continue; gl.bindTexture(gl.TEXTURE_2D, m.t); gl.uniform3fv(writing.u.uNormal, m.normal); gl.bindVertexArray(m.vao); gl.drawArrays(gl.TRIANGLES, 0, 6); } }
    gl.useProgram(solid.p); drawKind(solid, "clear");
    if (beams.count) { gl.useProgram(beam.p); matrices(beam.u); gl.bindVertexArray(beams.vao); gl.bindBuffer(gl.ARRAY_BUFFER, beams.buffer); gl.bufferData(gl.ARRAY_BUFFER, beams.data.subarray(0, beams.count * 7), gl.DYNAMIC_DRAW); gl.drawArrays(gl.TRIANGLES, 0, beams.count); }
    gl.disable(gl.BLEND); gl.depthMask(true);
    gl.bindFramebuffer(gl.READ_FRAMEBUFFER, T.msaa);
    if (outlines.length) { gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, T.depth.fb); gl.blitFramebuffer(0, 0, width, height, 0, 0, width, height, gl.DEPTH_BUFFER_BIT, gl.NEAREST); }
    gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, T.color.fb); gl.blitFramebuffer(0, 0, width, height, 0, 0, width, height, gl.COLOR_BUFFER_BIT, gl.NEAREST);
    gl.disable(gl.DEPTH_TEST);
    for (const h of outlines) {
      const { FillColor: f, OutlineColor: o, FillTransparency: ft, OutlineTransparency: ot } = h.p;
      if (ft > 0.99 && ot > 0.99) continue;
      for (const kind of Object.values(kinds)) kind.held.count = 0;
      const gather = (n) => { for (const c of n.children) { if (c.rc.isPart && c.p.Transparency < 0.99 && c.p.CFrame.y < 3000) put(kindOf(c).held, c); if (c.children.length) gather(c); } };
      gather(h.p.Adornee ?? h.parent);
      gl.bindFramebuffer(gl.FRAMEBUFFER, T.shape.fb); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT);
      gl.useProgram(mask.p); matrices(mask.u); gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, T.depth.t); gl.uniform1i(mask.u.uDepth, 0); drawKind(mask, "held");
      gl.bindFramebuffer(gl.FRAMEBUFFER, T.color.fb); gl.useProgram(trace.p); gl.bindTexture(gl.TEXTURE_2D, T.shape.t); gl.uniform1i(trace.u.uTex, 0);
      gl.uniform4f(trace.u.uFill, f.r, f.g, f.b, 1 - ft); gl.uniform4f(trace.u.uEdge, o.r, o.g, o.b, 1 - ot); gl.uniform1f(trace.u.uWidth, Math.max(1.6, height / 480));
      gl.enable(gl.BLEND); gl.bindVertexArray(empty); gl.drawArrays(gl.TRIANGLES, 0, 3); gl.disable(gl.BLEND);
    }
    const effects = lighting.children.filter((e) => e.p.Enabled !== false), bloom = effects.find((e) => e.className === "BloomEffect");
    const grade = [0, 0, 0], tint = [1, 1, 1]; for (const e of effects) if (e.className === "ColorCorrectionEffect") { grade[0] += e.p.Brightness; grade[1] += e.p.Contrast; grade[2] = (1 + grade[2]) * (1 + e.p.Saturation) - 1; tint[0] *= e.p.TintColor.r; tint[1] *= e.p.TintColor.g; tint[2] *= e.p.TintColor.b; }
    gl.useProgram(blur.p); gl.bindVertexArray(empty); gl.activeTexture(gl.TEXTURE0); gl.uniform1i(blur.u.uTex, 0);
    let source = T.color, threshold = 0.85;
    for (const [a, b] of T.levels) { for (const [to, from, dx, dy] of [[a, source, 1, 0], [b, a, 0, 1]]) { gl.bindFramebuffer(gl.FRAMEBUFFER, to.fb); gl.viewport(0, 0, to.w, to.h); gl.bindTexture(gl.TEXTURE_2D, from.t); gl.uniform2f(blur.u.uStep, dx / to.w, dy / to.h); gl.uniform1f(blur.u.uThreshold, threshold); gl.drawArrays(gl.TRIANGLES, 0, 3); threshold = -1; } source = b; }
    gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, width, height); gl.useProgram(final.p);
    [T.color, T.levels[0][1], T.levels[1][1]].forEach((o, i) => { gl.activeTexture(gl.TEXTURE0 + i); gl.bindTexture(gl.TEXTURE_2D, o.t); gl.uniform1i(final.u[["uTex", "uB1", "uB2"][i]], i); });
    gl.uniform1f(final.u.uBloom, 0.35 + (bloom ? bloom.p.Intensity * 0.55 : 0)); gl.uniform1f(final.u.uExposure, light.ExposureCompensation); gl.uniform1f(final.u.uTime, (time * 60) % 512 | 0); gl.uniform3fv(final.u.uTint, tint); gl.uniform3fv(final.u.uGrade, grade);
    gl.drawArrays(gl.TRIANGLES, 0, 3); gl.activeTexture(gl.TEXTURE0);
  }
  return { draw };
}
