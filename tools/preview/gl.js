// Browser side. A small WebGL2 renderer for a frozen Roblox scene: parts, beams, lights, fog, neon and bloom.
// view = createView(canvas, scene); view.draw(); drag orbits, wheel zooms, double click returns to the game camera.
function createView(canvas, scene, options = {}) {
  const gl = canvas.getContext("webgl2", { antialias: false, preserveDrawingBuffer: true });
  if (!gl) return null;
  gl.getExtension("EXT_color_buffer_float");
  gl.getExtension("EXT_color_buffer_half_float");
  gl.getExtension("OES_texture_float_linear");
  const MAX_LIGHTS = 24;

  const program = (vertex, fragment) => {
    const result = gl.createProgram();
    for (const [type, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
      const shader = gl.createShader(type);
      gl.shaderSource(shader, "#version 300 es\nprecision highp float;\n" + source);
      gl.compileShader(shader);
      if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(shader));
      gl.attachShader(result, shader);
    }
    gl.linkProgram(result);
    if (!gl.getProgramParameter(result, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(result));
    const uniforms = {};
    for (let i = 0; i < gl.getProgramParameter(result, gl.ACTIVE_UNIFORMS); i++) {
      const name = gl.getActiveUniform(result, i).name.replace("[0]", "");
      uniforms[name] = gl.getUniformLocation(result, name);
    }
    return { use: () => gl.useProgram(result), u: uniforms };
  };

  const solid = program(
    `layout(location=0) in vec3 aPos; layout(location=1) in vec3 aNormal; layout(location=2) in vec4 aColor; layout(location=3) in vec2 aMix;
     uniform mat4 uView, uProj; out vec3 vPos, vNormal; out vec4 vColor; out vec2 vMix; out float vDepth;
     void main(){ vec4 eye = uView*vec4(aPos,1.); vPos=aPos; vNormal=aNormal; vColor=aColor; vMix=aMix; vDepth=length(eye.xyz); gl_Position=uProj*eye; }`,
    `in vec3 vPos, vNormal; in vec4 vColor; in vec2 vMix; in float vDepth; out vec4 outColor;
     uniform vec3 uAmbient, uSun, uSunColor, uFogColor; uniform vec2 uFog; uniform int uCount;
     uniform vec4 uLight[${MAX_LIGHTS}]; uniform vec3 uLightColor[${MAX_LIGHTS}]; uniform vec4 uLightCone[${MAX_LIGHTS}];
     void main(){
       vec3 n = normalize(vNormal);
       vec3 light = uAmbient + uSunColor*max(dot(n,uSun),0.);
       for (int i=0;i<uCount;i++){
         vec3 d = uLight[i].xyz - vPos; float len = length(d); float range = uLight[i].w;
         if (len >= range) continue;
         vec3 l = d/max(len,.001); float fall = 1.-len/range; fall *= fall;
         if (uLightCone[i].w > -1.) fall *= smoothstep(uLightCone[i].w, mix(uLightCone[i].w,1.,.25), dot(-l,uLightCone[i].xyz));
         light += uLightColor[i]*fall*(.25+.75*max(dot(n,l),0.));
       }
       float glow = vMix.x;
       vec3 base = pow(vColor.rgb, vec3(2.2));
       vec3 color = mix(base*light, base*1.7+.04*base, glow);
       float fog = clamp((vDepth-uFog.x)/max(uFog.y-uFog.x,.001),0.,1.);
       color = mix(color, uFogColor*(1.-vMix.y), fog);
       float a = vColor.a;
       outColor = vec4(color*a, a*(1.-vMix.y)); // vMix.y = 1 adds light instead of covering what is behind
     }`);
  const LIGHTS = `uniform vec3 uAmbient; uniform int uCount; uniform vec4 uLight[${MAX_LIGHTS}]; uniform vec3 uLightColor[${MAX_LIGHTS}]; uniform vec4 uLightCone[${MAX_LIGHTS}];`;
  const writing = program(
    `layout(location=0) in vec3 aPos; layout(location=1) in vec3 aUv; uniform mat4 uView, uProj; out vec3 vPos; out vec2 vUv; void main(){ vPos=aPos; vUv=aUv.xy; gl_Position=uProj*uView*vec4(aPos,1.); }`,
    `in vec3 vPos; in vec2 vUv; out vec4 outColor; ${LIGHTS} uniform vec3 uNormal; uniform float uLit; uniform sampler2D uTex;
     void main(){ vec3 light=uAmbient;
       for (int i=0;i<uCount;i++){ vec3 d=uLight[i].xyz-vPos; float len=length(d), range=uLight[i].w; if(len>=range) continue; vec3 l=d/max(len,.001); float fall=1.-len/range; fall*=fall;
         if(uLightCone[i].w>-1.) fall*=smoothstep(uLightCone[i].w, mix(uLightCone[i].w,1.,.25), dot(-l,uLightCone[i].xyz)); light+=uLightColor[i]*fall*(.25+.75*max(dot(uNormal,l),0.)); }
       vec4 ink=texture(uTex,vUv); if(ink.a<.01) discard; outColor=vec4(pow(ink.rgb/max(ink.a,.001),vec3(2.2))*mix(vec3(1.),light,uLit)*ink.a, ink.a); }`);
  const screenVertex = `out vec2 vUv; void main(){ vec2 p=vec2((gl_VertexID<<1)&2,gl_VertexID&2); vUv=p; gl_Position=vec4(p*2.-1.,0.,1.); }`;
  const blur = program(screenVertex,
    `in vec2 vUv; out vec4 o; uniform sampler2D uTex; uniform vec2 uStep; uniform float uThreshold;
     void main(){ vec3 sum=vec3(0.); float total=0.;
       for(int i=-6;i<=6;i++){ float w=exp(-float(i*i)/14.); vec3 c=texture(uTex,vUv+uStep*float(i)).rgb;
         if(uThreshold>=0.){ float m=max(c.r,max(c.g,c.b)); c*=smoothstep(uThreshold,uThreshold+.6,m); }
         sum+=min(c,vec3(8.))*w; total+=w; }
       o=vec4(sum/total,1.); }`);
  const final = program(screenVertex,
    `in vec2 vUv; out vec4 o; uniform sampler2D uTex,uB1,uB2,uB3; uniform float uBloom,uExposure; uniform vec3 uTint; uniform vec3 uGrade;
     void main(){ vec3 c=texture(uTex,vUv).rgb + uBloom*(texture(uB1,vUv).rgb*.5+texture(uB2,vUv).rgb*.4+texture(uB3,vUv).rgb*.35);
       c*=exp2(uExposure); c=c*(1.+c*.12)/(1.+c*.35); c=pow(max(c,0.),vec3(1./2.2));
       c=(c-.5)*(1.+uGrade.y)+.5+uGrade.x; float l=dot(c,vec3(.299,.587,.114)); c=mix(vec3(l),c,1.+uGrade.z)*uTint;
       float grain=fract(sin(dot(gl_FragCoord.xy,vec2(12.9898,78.233)))*43758.5453); o=vec4(c+(grain-.5)/255.,1.); }`);

  // Highlights: the shape is drawn into a mask, then the mask is filled and its rim traced.
  const mask = program(
    `layout(location=0) in vec3 aPos; uniform mat4 uView, uProj; void main(){ gl_Position=uProj*uView*vec4(aPos,1.); }`,
    `out vec4 o; uniform sampler2D uDepth; uniform float uOccluded;
     void main(){ ivec2 q=ivec2(gl_FragCoord.xy); if(uOccluded>.5 && gl_FragCoord.z>max(max(texelFetch(uDepth,q,0).r,max(texelFetch(uDepth,q+ivec2(1,0),0).r,texelFetch(uDepth,q-ivec2(1,0),0).r)),max(texelFetch(uDepth,q+ivec2(0,1),0).r,texelFetch(uDepth,q-ivec2(0,1),0).r))+.00002+min(2.*fwidth(gl_FragCoord.z),.00012)) discard; o=vec4(1.); }`);
  const trace = program(screenVertex,
    `in vec2 vUv; out vec4 o; uniform sampler2D uTex; uniform vec4 uFill, uEdge; uniform float uWidth;
     void main(){ vec2 px=uWidth/vec2(textureSize(uTex,0)); float inside=texture(uTex,vUv).r, near=0.;
       for(int i=0;i<12;i++){ float a=float(i)*.5236; near=max(near,texture(uTex,vUv+vec2(cos(a),sin(a))*px).r); }
       float rim=near*(1.-inside); o=vec4(uFill.rgb*uFill.a*inside+uEdge.rgb*uEdge.a*rim, uFill.a*inside+uEdge.a*rim); }`);

  // ---- geometry: every shape becomes triangles in world space ----
  const STRIDE = 12;
  const faces = (list) => list.flatMap((q) => (q.length === 4 ? [[q[0], q[1], q[2]], [q[0], q[2], q[3]]] : [q]));
  const UNIT = {};
  const corner = (x, y, z) => [x / 2, y / 2, z / 2];
  const cube = { a: corner(-1, -1, -1), b: corner(1, -1, -1), c: corner(1, 1, -1), d: corner(-1, 1, -1), e: corner(-1, -1, 1), f: corner(1, -1, 1), g: corner(1, 1, 1), h: corner(-1, 1, 1) };
  const { a, b, c, d, e, f, g, h } = cube;
  UNIT.Block = faces([[b, a, d, c], [e, f, g, h], [a, e, h, d], [f, b, c, g], [d, h, g, c], [a, b, f, e]]);
  UNIT.Wedge = faces([[e, f, g, h], [a, b, f, e], [a, e, h], [f, b, g], [b, a, h, g]]);
  UNIT.CornerWedge = faces([[a, b, f, e], [b, a, c], [f, b, c], [e, f, c], [a, e, c]]);
  const cylinder = [];
  for (let i = 0; i < 24; i++) {
    const at = (k) => [Math.cos((k / 24) * Math.PI * 2) / 2, Math.sin((k / 24) * Math.PI * 2) / 2];
    const [y0, z0] = at(i), [y1, z1] = at(i + 1);
    cylinder.push([[-0.5, y0, z0], [0.5, y0, z0], [0.5, y1, z1], [-0.5, y1, z1]], [[0.5, 0, 0], [0.5, y1, z1], [0.5, y0, z0]], [[-0.5, 0, 0], [-0.5, y0, z0], [-0.5, y1, z1]]);
  }
  UNIT.Cylinder = faces(cylinder);
  const ball = [];
  const onBall = (i, j) => { const u = (i / 16) * Math.PI * 2, v = (j / 10) * Math.PI; return [Math.sin(v) * Math.cos(u) / 2, Math.cos(v) / 2, Math.sin(v) * Math.sin(u) / 2]; };
  for (let i = 0; i < 16; i++) for (let j = 0; j < 10; j++) ball.push([onBall(i, j), onBall(i + 1, j), onBall(i + 1, j + 1), onBall(i, j + 1)]);
  UNIT.Ball = faces(ball);

  const sub = (p, q) => [p[0] - q[0], p[1] - q[1], p[2] - q[2]];
  const add = (p, q, k = 1) => [p[0] + q[0] * k, p[1] + q[1] * k, p[2] + q[2] * k];
  const cross = (p, q) => [p[1] * q[2] - p[2] * q[1], p[2] * q[0] - p[0] * q[2], p[0] * q[1] - p[1] * q[0]];
  const dot = (p, q) => p[0] * q[0] + p[1] * q[1] + p[2] * q[2];
  const unit = (p) => { const l = Math.hypot(...p) || 1; return [p[0] / l, p[1] / l, p[2] / l]; };
  const lerp = (x, y, t) => x + (y - x) * t;
  const sampleSeq = (seq, t) => {
    let i = 1;
    while (i < seq.length - 1 && t > seq[i][0]) i++;
    const [t0, v0] = seq[i - 1], [t1, v1] = seq[i] ?? seq[i - 1], k = t1 === t0 ? 0 : Math.min(1, Math.max(0, (t - t0) / (t1 - t0)));
    return Array.isArray(v0) ? v0.map((v, n) => lerp(v, v1[n], k)) : lerp(v0, v1, k);
  };

  // part = [shape, x, y, z, r00..r22, sx, sy, sz, r, g, b, alpha, glow]
  function partTriangles(part) {
    const [shape, x, y, z, a0, a1, a2, b0, b1, b2, c0, c1, c2, sx, sy, sz, r, g2, b3, alpha, glow] = part;
    const out = [];
    const world = (p) => { const X = p[0] * sx, Y = p[1] * sy, Z = p[2] * sz; return [x + a0 * X + a1 * Y + a2 * Z, y + b0 * X + b1 * Y + b2 * Z, z + c0 * X + c1 * Y + c2 * Z]; };
    for (const tri of UNIT[shape] ?? UNIT.Block) {
      let [p, q, s] = tri.map(world);
      let normal = unit(cross(sub(q, p), sub(s, p)));
      if (dot(normal, sub(p, [x, y, z])) < 0) normal = normal.map((v) => -v);
      for (const v of [p, q, s]) {
        const from = sub(v, [x, y, z]), along = dot(from, [a0, b0, c0]);
        const smooth = shape === "Ball" ? from : shape === "Cylinder" && Math.abs(dot(normal, [a0, b0, c0])) < 0.5 ? add(from, [a0, b0, c0], -along) : null;
        const nn = smooth ? unit(smooth) : normal;
        out.push(v[0], v[1], v[2], nn[0], nn[1], nn[2], r, g2, b3, alpha, glow, 0);
      }
    }
    return out;
  }
  function beamTriangles(beam, eye) {
    const out = [], count = Math.max(1, Math.min(beam.segments, 40));
    const at = (t) => { const k = 1 - t; return [0, 1, 2].map((i) => k * k * k * beam.p[0][i] + 3 * k * k * t * beam.p[1][i] + 3 * k * t * t * beam.p[2][i] + t * t * t * beam.p[3][i]); };
    const rows = [];
    for (let i = 0; i <= count; i++) {
      const t = i / count, p = at(t), tangent = unit(sub(at(Math.min(1, t + 0.01)), at(Math.max(0, t - 0.01))));
      const side = beam.face ? unit(cross(tangent, unit(sub(eye, p)))) : unit([0, 1, 2].map((n) => lerp(beam.side0[n], beam.side1[n], t)));
      const w = lerp(beam.w0, beam.w1, t) / 2;
      rows.push([add(p, side, w), add(p, side, -w), sampleSeq(beam.colors, t), 1 - sampleSeq(beam.fades, t)]);
    }
    for (let i = 0; i < count; i++) {
      const [l0, r0, k0, f0] = rows[i], [l1, r1, k1, f1] = rows[i + 1];
      for (const [v, k, fade] of [[l0, k0, f0], [r0, k0, f0], [r1, k1, f1], [l0, k0, f0], [r1, k1, f1], [l1, k1, f1]]) out.push(...v, 0, 1, 0, ...k, fade, 1, beam.emission);
    }
    return out;
  }

  const buffer = (data, usage) => {
    const vao = gl.createVertexArray(), vbo = gl.createBuffer();
    gl.bindVertexArray(vao); gl.bindBuffer(gl.ARRAY_BUFFER, vbo);
    if (data) gl.bufferData(gl.ARRAY_BUFFER, data, usage);
    [[0, 3, 0], [1, 3, 3], [2, 4, 6], [3, 2, 10]].forEach(([slot, size, offset]) => { gl.enableVertexAttribArray(slot); gl.vertexAttribPointer(slot, size, gl.FLOAT, false, STRIDE * 4, offset * 4); });
    return { vao, vbo };
  };
  let opaque, opaqueCount, seeThrough, moving;
  function setParts(parts) {
    const flat = [];
    seeThrough = [];
    for (const part of parts) {
      if (part[19] >= 0.995) for (const v of partTriangles(part)) flat.push(v);
      else seeThrough.push({ at: [part[1], part[2], part[3]], data: partTriangles(part) });
    }
    opaque = buffer(new Float32Array(flat), gl.STATIC_DRAW);
    opaqueCount = flat.length / STRIDE;
  }
  setParts(scene.parts);
  moving = buffer(null);
  const highlights = (scene.highlights ?? []).map((h) => {
    const flat = h.parts.flatMap(partTriangles);
    return { ...h, count: flat.length / STRIDE, mesh: buffer(new Float32Array(flat), gl.STATIC_DRAW) };
  });

  // ---- writing on walls: a 2D canvas becomes the texture of a quad. Call again once the fonts have arrived. ----
  let panels = [];
  function writePanels() {
    panels = (scene.panels ?? []).map((panel) => {
      const page = document.createElement("canvas");
      page.width = Math.min(2048, panel.width); page.height = panel.height * page.width / panel.width;
      const pen = page.getContext("2d"), k = page.width / panel.width;
      for (const label of panel.labels) {
        pen.save(); pen.scale(k, k); pen.translate(label.x + label.w / 2, label.y + label.h / 2); pen.rotate(label.turn * Math.PI / 180);
        pen.font = `${label.size / 1.354}px "Patrick Hand","Ink Free",cursive`; pen.textBaseline = "middle"; pen.globalAlpha = label.alpha;
        pen.fillStyle = `rgb(${label.color.map((v) => Math.round(v * 255)).join()})`; pen.fillText(label.text, -label.w / 2, 0); pen.restore();
      }
      const texture = gl.createTexture();
      gl.bindTexture(gl.TEXTURE_2D, texture); gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, page); gl.generateMipmap(gl.TEXTURE_2D);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
      const data = [];
      for (const [x, y] of [[-1, 1], [-1, -1], [1, -1], [-1, 1], [1, -1], [1, 1]]) data.push(...add(add(panel.at, panel.right, x), panel.up, y), (x + 1) / 2, (1 - y) / 2, 0, 0, 0, 0, 0, 0, 0);
      return { ...panel, texture, mesh: buffer(new Float32Array(data.length ? data : [0]), gl.STATIC_DRAW) };
    });
  }
  writePanels();

  // ---- camera ----
  const game = scene.camera;
  const start = { eye: game.cf.slice(0, 3), forward: unit([-game.cf[5], -game.cf[8], -game.cf[11]]), up: unit([game.cf[4], game.cf[7], game.cf[10]]) };
  let orbit = null, zoom = 1;
  const pivot = add(start.eye, start.forward, options.pivot ?? game.focus ?? 24);
  function camera() {
    if (!orbit) return start;
    const back = sub(start.eye, pivot), radius = Math.hypot(...back) * zoom;
    const yaw = Math.atan2(back[0], back[2]) + orbit.yaw;
    const pitch = Math.min(1.55, Math.max(-1.55, Math.asin(back[1] / Math.hypot(...back)) + orbit.pitch));
    const eye = add(pivot, [Math.sin(yaw) * Math.cos(pitch), Math.sin(pitch), Math.cos(yaw) * Math.cos(pitch)], radius);
    return { eye, forward: unit(sub(pivot, eye)), up: [0, 1, 0] };
  }
  function matrices(width, height) {
    const view = camera(), z = view.forward.map((v) => -v), x = unit(cross(view.up, z)), y = cross(z, x);
    const eye = view.eye;
    const V = [x[0], y[0], z[0], 0, x[1], y[1], z[1], 0, x[2], y[2], z[2], 0, -dot(x, eye), -dot(y, eye), -dot(z, eye), 1];
    const near = 0.2, far = 4000, scale = 1 / Math.tan((game.fov * Math.PI) / 360);
    const P = [(scale * height) / width, 0, 0, 0, 0, scale, 0, 0, 0, 0, (far + near) / (near - far), -1, 0, 0, (2 * far * near) / (near - far), 0];
    return { V, P, eye, x, y, z };
  }

  // ---- targets ----
  let targets = null;
  function makeTargets(width, height) {
    if (targets?.width === width && targets.height === height) return targets;
    const texture = (w, h) => {
      const t = gl.createTexture(), fb = gl.createFramebuffer();
      gl.bindTexture(gl.TEXTURE_2D, t);
      gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA16F, w, h);
      for (const [key, value] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, key, value);
      gl.bindFramebuffer(gl.FRAMEBUFFER, fb);
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0);
      return { t, fb, w, h };
    };
    const depth = { t: gl.createTexture(), fb: gl.createFramebuffer() };
    gl.bindTexture(gl.TEXTURE_2D, depth.t);
    gl.texStorage2D(gl.TEXTURE_2D, 1, gl.DEPTH_COMPONENT24, width, height);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
    gl.bindFramebuffer(gl.FRAMEBUFFER, depth.fb);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, depth.t, 0);
    const msaa = gl.createFramebuffer(), samples = Math.min(4, gl.getParameter(gl.MAX_SAMPLES));
    gl.bindFramebuffer(gl.FRAMEBUFFER, msaa);
    for (const [attachment, format] of [[gl.COLOR_ATTACHMENT0, gl.RGBA16F], [gl.DEPTH_ATTACHMENT, gl.DEPTH_COMPONENT24]]) {
      const rb = gl.createRenderbuffer();
      gl.bindRenderbuffer(gl.RENDERBUFFER, rb);
      gl.renderbufferStorageMultisample(gl.RENDERBUFFER, samples, format, width, height);
      gl.framebufferRenderbuffer(gl.FRAMEBUFFER, attachment, gl.RENDERBUFFER, rb);
    }
    const levels = [2, 6, 16].map((k) => [texture(Math.ceil(width / k), Math.ceil(height / k)), texture(Math.ceil(width / k), Math.ceil(height / k))]);
    return (targets = { width, height, msaa, depth, shape: texture(width, height), color: texture(width, height), levels });
  }

  const L = scene.light;
  const linear = (color) => color.map((v) => Math.pow(v, 2.2));
  function draw() {
    const width = canvas.width, height = canvas.height, t = makeTargets(width, height), m = matrices(width, height);
    gl.bindFramebuffer(gl.FRAMEBUFFER, t.msaa);
    gl.viewport(0, 0, width, height);
    const sky = options.sky ?? L.sky ?? [0, 0, 0];
    gl.clearColor(...linear(sky), 1);
    gl.depthMask(true); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.enable(gl.DEPTH_TEST); gl.disable(gl.CULL_FACE); gl.disable(gl.BLEND);
    solid.use();
    const u = solid.u;
    gl.uniformMatrix4fv(u.uView, false, m.V); gl.uniformMatrix4fv(u.uProj, false, m.P);
    gl.uniform3fv(u.uAmbient, L.ambient); gl.uniform3fv(u.uSun, unit(L.sun)); gl.uniform3fv(u.uSunColor, L.sunColor);
    gl.uniform3fv(u.uFogColor, linear(L.fogColor)); gl.uniform2f(u.uFog, L.fogStart, L.fogEnd);
    const lights = scene.lights.map((l) => ({ l, d: Math.hypot(...sub(l.p, m.eye)) - l.range })).sort((p, q) => p.d - q.d).slice(0, MAX_LIGHTS).map((o) => o.l);
    gl.uniform1i(u.uCount, lights.length);
    if (lights.length) {
      gl.uniform4fv(u.uLight, lights.flatMap((l) => [...l.p, l.range]));
      gl.uniform3fv(u.uLightColor, lights.flatMap((l) => linear(l.color).map((v) => v * l.brightness)));
      gl.uniform4fv(u.uLightCone, lights.flatMap((l) => (l.cone ? [...l.dir, Math.cos((l.cone * Math.PI) / 360)] : [0, 0, 0, -2])));
    }
    gl.bindVertexArray(opaque.vao);
    gl.drawArrays(gl.TRIANGLES, 0, opaqueCount);
    if (panels.length) {
      writing.use();
      gl.uniformMatrix4fv(writing.u.uView, false, m.V); gl.uniformMatrix4fv(writing.u.uProj, false, m.P);
      gl.uniform3fv(writing.u.uAmbient, L.ambient); gl.uniform1i(writing.u.uCount, lights.length); gl.uniform1i(writing.u.uTex, 0);
      if (lights.length) {
        gl.uniform4fv(writing.u.uLight, lights.flatMap((l) => [...l.p, l.range]));
        gl.uniform3fv(writing.u.uLightColor, lights.flatMap((l) => linear(l.color).map((v) => v * l.brightness)));
        gl.uniform4fv(writing.u.uLightCone, lights.flatMap((l) => (l.cone ? [...l.dir, Math.cos((l.cone * Math.PI) / 360)] : [0, 0, 0, -2])));
      }
      gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); gl.depthMask(false); gl.activeTexture(gl.TEXTURE0);
      for (const panel of panels) {
        gl.uniform3fv(writing.u.uNormal, panel.normal); gl.uniform1f(writing.u.uLit, panel.lit);
        gl.bindTexture(gl.TEXTURE_2D, panel.texture); gl.bindVertexArray(panel.mesh.vao); gl.drawArrays(gl.TRIANGLES, 0, 6);
      }
      gl.disable(gl.BLEND); gl.depthMask(true); solid.use();
    }
    // Back to front, so overlapping glass and glow blend in the right order.
    const far = (p) => Math.hypot(...sub(p, m.eye));
    const queue = [...seeThrough, ...scene.beams.map((beam) => ({ at: beam.p[1].map((v, i) => (v + beam.p[2][i]) / 2), data: beamTriangles(beam, m.eye) }))]
      .map((o) => ({ data: o.data, d: far(o.at) })).sort((p, q) => q.d - p.d);
    let total = 0;
    for (const o of queue) total += o.data.length;
    if (total) {
      const all = new Float32Array(total);
      let offset = 0;
      for (const o of queue) { all.set(o.data, offset); offset += o.data.length; }
      gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); gl.depthMask(false);
      gl.bindVertexArray(moving.vao); gl.bindBuffer(gl.ARRAY_BUFFER, moving.vbo);
      gl.bufferData(gl.ARRAY_BUFFER, all, gl.DYNAMIC_DRAW);
      gl.drawArrays(gl.TRIANGLES, 0, total / STRIDE);
      gl.disable(gl.BLEND); gl.depthMask(true);
    }
    gl.bindFramebuffer(gl.READ_FRAMEBUFFER, t.msaa); gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, t.color.fb);
    gl.blitFramebuffer(0, 0, width, height, 0, 0, width, height, gl.COLOR_BUFFER_BIT, gl.NEAREST);
    gl.disable(gl.DEPTH_TEST);
    blur.use();
    let source = t.color, threshold = L.bloomThreshold;
    for (const [first, second] of t.levels) {
      for (const [target, from, dx, dy] of [[first, source, 1, 0], [second, first, 0, 1]]) {
        gl.bindFramebuffer(gl.FRAMEBUFFER, target.fb); gl.viewport(0, 0, target.w, target.h);
        gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, from.t); gl.uniform1i(blur.u.uTex, 0);
        gl.uniform2f(blur.u.uStep, dx / target.w, dy / target.h); gl.uniform1f(blur.u.uThreshold, threshold);
        gl.drawArrays(gl.TRIANGLES, 0, 3);
        threshold = -1;
      }
      source = second;
    }
    gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, width, height);
    final.use();
    [t.color, ...t.levels.map((l) => l[1])].forEach((tex, i) => { gl.activeTexture(gl.TEXTURE0 + i); gl.bindTexture(gl.TEXTURE_2D, tex.t); gl.uniform1i(final.u[["uTex", "uB1", "uB2", "uB3"][i]], i); });
    gl.uniform1f(final.u.uBloom, L.bloom); gl.uniform1f(final.u.uExposure, L.exposure);
    gl.uniform3fv(final.u.uTint, L.tint); gl.uniform3fv(final.u.uGrade, L.grade);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    if (highlights.length) {
      gl.bindFramebuffer(gl.READ_FRAMEBUFFER, t.msaa); gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, t.depth.fb);
      gl.blitFramebuffer(0, 0, width, height, 0, 0, width, height, gl.DEPTH_BUFFER_BIT, gl.NEAREST);
    }
    for (const h of highlights) {
      gl.bindFramebuffer(gl.FRAMEBUFFER, t.shape.fb);
      gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT);
      mask.use();
      gl.uniformMatrix4fv(mask.u.uView, false, m.V); gl.uniformMatrix4fv(mask.u.uProj, false, m.P);
      gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, t.depth.t); gl.uniform1i(mask.u.uDepth, 0);
      gl.uniform1f(mask.u.uOccluded, h.occluded ? 1 : 0);
      gl.bindVertexArray(h.mesh.vao); gl.drawArrays(gl.TRIANGLES, 0, h.count);
      gl.bindFramebuffer(gl.FRAMEBUFFER, null);
      trace.use();
      gl.bindTexture(gl.TEXTURE_2D, t.shape.t); gl.uniform1i(trace.u.uTex, 0);
      gl.uniform4f(trace.u.uFill, ...h.fill); gl.uniform4f(trace.u.uEdge, ...h.edge); gl.uniform1f(trace.u.uWidth, 2.2);
      gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
      gl.drawArrays(gl.TRIANGLES, 0, 3); gl.disable(gl.BLEND);
    }
    for (const tag of options.tags ?? []) {
      const rel = sub(tag.p, m.eye), depth = -dot(rel, m.z), k = m.P[5] * height / 2 / Math.max(depth, 0.01);
      tag.el.style.display = depth > 0.3 ? "" : "none";
      tag.el.style.transform = `translate(${width / 2 + dot(rel, m.x) * k}px,${height / 2 - dot(rel, m.y) * k}px)` + (tag.studs ? ` scale(${k})` : "");
    }
  }

  let drag = null, pending = false;
  const redraw = () => { if (!pending) { pending = true; requestAnimationFrame(() => { pending = false; draw(); }); } };
  const surface = options.surface ?? canvas;
  surface.addEventListener("pointerdown", (event) => { drag = [event.clientX, event.clientY]; surface.setPointerCapture(event.pointerId); });
  surface.addEventListener("pointerup", () => (drag = null));
  surface.addEventListener("pointermove", (event) => {
    if (!drag) return;
    orbit ??= { yaw: 0, pitch: 0 };
    orbit.yaw -= (event.clientX - drag[0]) * 0.006; orbit.pitch += (event.clientY - drag[1]) * 0.005;
    drag = [event.clientX, event.clientY]; redraw();
  });
  surface.addEventListener("wheel", (event) => { event.preventDefault(); orbit ??= { yaw: 0, pitch: 0 }; zoom = Math.min(6, Math.max(0.05, zoom * Math.exp(event.deltaY * 0.001))); redraw(); }, { passive: false });
  surface.addEventListener("dblclick", () => { orbit = null; zoom = 1; redraw(); });
  return { draw, redraw, setParts, writePanels, release: () => gl.getExtension("WEBGL_lose_context")?.loseContext() };
}
