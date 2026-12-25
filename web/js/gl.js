// Renderer. The scene is marched into a G-buffer only when something moves; sound is then lit on top every frame.
(function (root) {
  "use strict";
  const SH = (root.SH = root.SH || {});
  const FAR = 200, ITEM_FAR = 24, MAX_RINGS = 9;

  class Program {
    constructor(gl, vs, fs, varyings) {
      this.gl = gl;
      const make = (type, src) => { const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s); return s; };
      this.vs = make(gl.VERTEX_SHADER, vs);
      this.fs = make(gl.FRAGMENT_SHADER, fs);
      this.id = gl.createProgram();
      gl.attachShader(this.id, this.vs);
      gl.attachShader(this.id, this.fs);
      if (varyings) gl.transformFeedbackVaryings(this.id, varyings, gl.INTERLEAVED_ATTRIBS);
      gl.bindAttribLocation(this.id, 0, varyings || vs.includes("aState") ? "aState" : "aPos");
      gl.linkProgram(this.id);
      this.key = Program.count = (Program.count || 0) + 1;
      this.u = null;
    }
    // Driver compile runs in parallel where it can; ask before touching the program or the page stalls.
    ready() {
      if (this.u) return true;
      if (this.failed) return false;
      const gl = this.gl, ext = SH.parallel;
      if (ext && !gl.getProgramParameter(this.id, ext.COMPLETION_STATUS_KHR)) return false;
      if (!gl.getProgramParameter(this.id, gl.LINK_STATUS)) {
        this.failed = true;
        if (!gl.isContextLost()) console.warn("shader:", gl.getShaderInfoLog(this.fs) || gl.getShaderInfoLog(this.vs) || gl.getProgramInfoLog(this.id));
        return false;
      }
      this.u = {};
      const n = gl.getProgramParameter(this.id, gl.ACTIVE_UNIFORMS);
      for (let i = 0; i < n; i++) {
        const name = gl.getActiveUniform(this.id, i).name;
        this.u[name.replace("[0]", "")] = gl.getUniformLocation(this.id, name);
      }
      return true;
    }
    use() { this.gl.useProgram(this.id); return this.u; }
  }

  function rotation(yaw, pitch, roll) {
    const cy = Math.cos(yaw), sy = Math.sin(yaw), cp = Math.cos(pitch), sp = Math.sin(pitch), cr = Math.cos(roll || 0), sr = Math.sin(roll || 0);
    const f = [sy * cp, sp, cy * cp], r0 = [cy, 0, -sy];
    const u0 = [f[1] * r0[2] - f[2] * r0[1], f[2] * r0[0] - f[0] * r0[2], f[0] * r0[1] - f[1] * r0[0]];
    const r = r0.map((v, i) => v * cr + u0[i] * sr), u = u0.map((v, i) => v * cr - r0[i] * sr);
    return new Float32Array([...r, ...u, ...f]);
  }

  // One marched view: two G-buffers (a finished one, and one being refined in strips) and its light.
  class View {
    constructor(gl) {
      this.gl = gl; this.w = this.h = 0; this.key = ""; this.front = 0; this.strip = 0; this.valid = false; this.fine = false; this.stillFor = 0;
      this.G = [this.target(), this.target()]; this.L = this.target(); this.B = [this.target(), this.target()];
      this.dim = [[1, 1], [1, 1]];
    }
    target() { const gl = this.gl; return { tex: gl.createTexture(), fb: gl.createFramebuffer() }; }
    alloc(t, w, h, internal, format, type, filter) {
      const gl = this.gl;
      gl.bindTexture(gl.TEXTURE_2D, t.tex);
      gl.texImage2D(gl.TEXTURE_2D, 0, internal, w, h, 0, format, type, null);
      for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, filter], [gl.TEXTURE_MAG_FILTER, filter], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
      gl.bindFramebuffer(gl.FRAMEBUFFER, t.fb);
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t.tex, 0);
    }
    resize(w, h) {
      if (w === this.w && h === this.h) return;
      const gl = this.gl;
      this.w = w; this.h = h; this.valid = this.fine = false; this.strip = 0;
      for (const g of this.G) this.alloc(g, w, h, gl.RGBA16UI, gl.RGBA_INTEGER, gl.UNSIGNED_SHORT, gl.NEAREST);
      this.alloc(this.L, w, h, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, gl.LINEAR);
      this.bw = Math.max(8, Math.round(w / h * 180)); this.bh = 180;
      for (const b of this.B) this.alloc(b, this.bw, this.bh, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, gl.LINEAR);
    }
  }

  class Engine {
    constructor(canvas, options) {
      options = options || {};
      const gl = canvas.getContext("webgl2", { alpha: false, antialias: false, depth: false, stencil: false, powerPreference: "high-performance", preserveDrawingBuffer: !!options.keep });
      if (!gl) throw new Error("no webgl2");
      this.gl = gl; this.canvas = canvas; this.bodies = options.bodies || 2;
      SH.parallel = gl.getExtension("KHR_parallel_shader_compile");
      const S = SH.glsl;
      this.vao = gl.createVertexArray();
      this.p = {
        quick: new Program(gl, S.QUAD, S.quick(this.bodies)),
        corridor: new Program(gl, S.QUAD, S.corridor(this.bodies)),
        light: new Program(gl, S.QUAD, S.light(FAR, MAX_RINGS, this.bodies)),
        blur: new Program(gl, S.QUAD, S.BLUR),
        compose: new Program(gl, S.QUAD, S.COMPOSE),
      };
      this.later = {
        floor: () => new Program(gl, S.QUAD, S.FLOOR),
        item: () => new Program(gl, S.QUAD, S.item()),
        itemLight: () => new Program(gl, S.QUAD, S.light(ITEM_FAR, MAX_RINGS, this.bodies)),
        sandStep: () => new Program(gl, S.SAND_STEP, S.NONE_FRAG, ["vState"]),
        sandDraw: () => new Program(gl, S.SAND_DRAW, S.SAND_FRAG),
        line: () => new Program(gl, S.LINE_VERT, S.LINE_FRAG),
      };
      this.hall = new View(gl); this.item = new View(gl);
      // March scale while moving, and once still. Lower levels are for slower machines.
      this.levels = [[0.34, 0.6, 46], [0.45, 0.8, 58], [0.6, 1, 72], [0.8, 1.25, 84], [1, 1.5, 96]];
      this.level = options.level === undefined ? 2 : options.level;
      this.ringP = new Float32Array(MAX_RINGS * 4); this.ringC = new Float32Array(MAX_RINGS * 4);
    }
    // Compile the rest once the corridor is up.
    prepare() { if (!this.has("corridor")) return false; for (const k in this.later) if (!this.p[k]) { this.p[k] = this.later[k](); return false; } return true; }
    has(...names) { return names.every((n) => this.p[n] && this.p[n].ready()); }
    tex(unit, t, loc) { const gl = this.gl; gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(gl.TEXTURE_2D, t); gl.uniform1i(loc, unit); }
    quad() { const gl = this.gl; gl.bindVertexArray(this.vao); gl.drawArrays(gl.TRIANGLES, 0, 3); }

    camera(u, s, w, h) {
      const gl = this.gl;
      gl.uniform2f(u.uRes, w, h); gl.uniform2f(u.uShift, s.shift ? s.shift[0] : 0, s.shift ? s.shift[1] : 0);
      gl.uniform3fv(u.uCam, s.cam); gl.uniformMatrix3fv(u.uRot, false, rotation(s.yaw || 0, s.pitch || 0, s.roll || 0)); gl.uniform1f(u.uFocal, s.focal);
    }
    march(view, program, s, target, w, h, steps, y0, y1) {
      const gl = this.gl, u = program.use();
      gl.bindFramebuffer(gl.FRAMEBUFFER, view.G[target].fb);
      gl.viewport(0, 0, w, h);
      gl.enable(gl.SCISSOR_TEST); gl.scissor(0, y0, w, y1 - y0);
      this.camera(u, s, w, h);
      gl.uniform1i(u.uSteps, steps); gl.uniform1f(u.uInk, s.ink || 1);
      if (program !== this.p.item) {
        gl.uniform4fv(u.uListener, s.listener); gl.uniform1f(u.uReach, s.reach || 0);
        gl.uniform4fv(u.uBody, s.bodies); gl.uniform4fv(u.uPose, s.poses);
      } else { gl.uniform1i(u.uItem, s.item); gl.uniform1f(u.uMorph, s.morph || 0); }
      this.quad();
      gl.disable(gl.SCISSOR_TEST);
      view.dim[target] = [w, h];
    }

    // s: camera, scene state, rings [{x,y,z,age,r,g,b,radius}], kick, alpha. rect: where on the canvas, in pixels.
    scene(view, s, rect, exact, clip) {
      const gl = this.gl, isHall = view === this.hall;
      const march = isHall ? (this.p.corridor.ready() || !SH.parallel ? this.p.corridor : this.p.quick) : this.p.item, light = isHall ? this.p.light : this.p.itemLight;
      if (!march || !light || !march.ready() || !light.ready() || !this.p.blur.ready() || !this.p.compose.ready()) return false;
      gl.disable(gl.BLEND);
      const [, , W, H] = rect, q = this.levels[this.level];
      const still = exact || (isHall ? q[1] : q[0] * 1.3), cap = Math.min(1, 2600 / Math.max(W, H) / still);
      const fw = Math.round(W * still * cap), fh = Math.round(H * still * cap);
      view.resize(fw, fh);
      const key = march.key + [s.cam, s.yaw, s.pitch, s.roll, s.listener, s.reach, s.bodies, s.poses, s.item, s.morph].map((v) => (v && v.length ? Array.from(v, (n) => n.toFixed(3)).join() : v === undefined ? "" : (+v).toFixed(4))).join("|");
      if (key !== view.key || !view.valid) {
        const k = exact || !isHall ? 1 : Math.min(1, q[0] / q[1]);
        const w = Math.max(8, Math.round(fw * k)), h = Math.max(8, Math.round(fh * k));
        this.march(view, march, s, view.front, w, h, exact ? 220 : q[2], 0, h);
        view.key = key; view.valid = true; view.fine = !!exact; view.strip = 0; view.stillFor = 0;
      } else if (!view.fine) {
        // Standing still: sharpen the picture a strip at a time, then swap it in.
        if (++view.stillFor > 4) {
          const N = 10, back = 1 - view.front, y0 = Math.floor(fh * view.strip / N), y1 = Math.floor(fh * (view.strip + 1) / N);
          this.march(view, march, s, back, fw, fh, q[2] + 40, y0, y1);
          if (++view.strip === N) { view.front = back; view.fine = true; view.strip = 0; }
        }
      }
      const [w, h] = view.dim[view.front];
      // Light
      let u = light.use();
      gl.bindFramebuffer(gl.FRAMEBUFFER, view.L.fb); gl.viewport(0, 0, w, h);
      this.camera(u, s, w, h);
      this.tex(0, view.G[view.front].tex, u.uG);
      const P = this.ringP, C = this.ringC; P.fill(-1);
      const rings = s.rings.slice(-MAX_RINGS);
      rings.forEach((r, i) => { P.set([r.x, r.y, r.z, r.age], i * 4); C.set([r.c[0] * (r.gain || 1), r.c[1] * (r.gain || 1), r.c[2] * (r.gain || 1), r.radius], i * 4); });
      gl.uniform4fv(u.uRing, P); gl.uniform4fv(u.uRingC, C);
      gl.uniform1f(u.uCalm, s.calm ? 1 : 0); gl.uniform1f(u.uSpeed, s.speed || 95);
      gl.uniform1f(u.uLine, Math.max(1, (s.line || 1) * h / H)); gl.uniform1f(u.uGrain, (s.grain || 5) * Math.max(1, h / 900));
      gl.uniform4fv(u.uGlowL, s.glowL || [0, 0, 0, 0]); gl.uniform4fv(u.uGlowB, s.glowB || new Float32Array(this.bodies * 4));
      gl.uniform4fv(u.uPrint, s.prints || new Float32Array(32));
      gl.uniform1f(u.uSelf, s.self || 0); gl.uniform3fv(u.uSelfC, s.selfC || [1, 1, 1]);
      this.quad();
      // Bloom
      u = this.p.blur.use();
      gl.viewport(0, 0, view.bw, view.bh);
      gl.uniform2f(u.uScale, w / view.w / view.bw, h / view.h / view.bh);
      gl.bindFramebuffer(gl.FRAMEBUFFER, view.B[0].fb); this.tex(0, view.L.tex, u.uT);
      gl.uniform2f(u.uStep, 1.6 / view.bw * w / view.w, 0); this.quad();
      gl.uniform2f(u.uScale, 1 / view.bw, 1 / view.bh);
      gl.bindFramebuffer(gl.FRAMEBUFFER, view.B[1].fb); this.tex(0, view.B[0].tex, u.uT);
      gl.uniform2f(u.uStep, 0, 1.6 / view.bh); this.quad();
      // Compose
      u = this.p.compose.use();
      gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(rect[0], rect[1], W, H);
      gl.uniform2f(u.uRes, W, H); gl.uniform2f(u.uOrigin, rect[0], rect[1]);
      gl.uniform2f(u.uFill, (w - .5) / view.w, (h - .5) / view.h);
      gl.uniform1f(u.uTime, s.time || 0); gl.uniform1f(u.uKick, s.calm ? 0 : s.kick || 0); gl.uniform1f(u.uAlpha, s.alpha === undefined ? 1 : s.alpha); gl.uniform1f(u.uGlow, s.glow === undefined ? .55 : s.glow);
      this.tex(0, view.L.tex, u.uL); this.tex(1, view.B[1].tex, u.uB);
      if (clip) { gl.enable(gl.SCISSOR_TEST); gl.scissor(...clip); }
      this.quad();
      gl.disable(gl.SCISSOR_TEST);
      return true;
    }
    corridor(s, rect, exact, clip) { return this.scene(this.hall, s, rect, exact, clip); }
    specimen(s, rect, exact) { return this.scene(this.item, s, rect, exact); }

    floor(s, rect) {
      if (!this.has("floor")) return false;
      const gl = this.gl, u = this.p.floor.use();
      gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(...rect); gl.disable(gl.BLEND);
      gl.uniform2f(u.uRes, rect[2], rect[3]); gl.uniform2f(u.uOrigin, rect[0], rect[1]);
      gl.uniform1f(u.uScale, s.scale); gl.uniform1f(u.uTime, s.time); gl.uniform1f(u.uTurn, s.turn ? 1 : 0); gl.uniform1f(u.uCalm, s.calm ? 1 : 0);
      gl.uniform1fv(u.uBand, s.bands); gl.uniform3fv(u.uTint, s.tint);
      gl.uniform4fv(u.uStep, s.steps); gl.uniform4fv(u.uStepB, s.stepsB);
      this.quad();
      return true;
    }

    sandInit(count) {
      const gl = this.gl, data = new Float32Array(count * 4);
      for (let i = 0; i < count; i++) data.set([Math.random() * 2 - 1, Math.random() * 2 - 1, 0, (i + .5) / count], i * 4);
      const make = () => { const b = gl.createBuffer(), v = gl.createVertexArray(); gl.bindVertexArray(v); gl.bindBuffer(gl.ARRAY_BUFFER, b); gl.bufferData(gl.ARRAY_BUFFER, data, gl.DYNAMIC_COPY); gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 4, gl.FLOAT, false, 0, 0); return { b, v }; };
      this.sand = { count, buf: [make(), make()], now: 0, tf: gl.createTransformFeedback() };
      const lb = gl.createBuffer(), lv = gl.createVertexArray();
      gl.bindVertexArray(lv); gl.bindBuffer(gl.ARRAY_BUFFER, lb);
      const L = [], y = -.004, e = 1.03;
      [[-e, -e, e, -e], [e, -e, e, e], [e, e, -e, e], [-e, e, -e, -e]].forEach(([a, b, c, d]) => L.push(a, y, b, c, y, d));
      for (let i = -10; i <= 10; i++) { const t = i / 10 * e, k = i % 5 === 0 ? .06 : .03; L.push(t, y, e, t, y, e + k, e, y, t, e + k, y, t); }
      gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(L), gl.STATIC_DRAW);
      gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 0, 0);
      this.frame = { v: lv, n: L.length / 3 };
      gl.bindVertexArray(null); gl.bindBuffer(gl.ARRAY_BUFFER, null);
    }
    sandStep(s) {
      const gl = this.gl, S = this.sand, from = S.buf[S.now], to = S.buf[1 - S.now];
      const u = this.p.sandStep.use();
      gl.uniform2fv(u.uMode, s.mode); gl.uniform1f(u.uDt, s.dt); gl.uniform1f(u.uDrive, s.drive); gl.uniform1f(u.uSeed, Math.random());
      gl.enable(gl.RASTERIZER_DISCARD);
      gl.bindVertexArray(from.v);
      gl.bindTransformFeedback(gl.TRANSFORM_FEEDBACK, S.tf); gl.bindBufferBase(gl.TRANSFORM_FEEDBACK_BUFFER, 0, to.b);
      gl.beginTransformFeedback(gl.POINTS); gl.drawArrays(gl.POINTS, 0, S.count); gl.endTransformFeedback();
      gl.bindBufferBase(gl.TRANSFORM_FEEDBACK_BUFFER, 0, null); gl.bindTransformFeedback(gl.TRANSFORM_FEEDBACK, null);
      gl.disable(gl.RASTERIZER_DISCARD);
      S.now = 1 - S.now;
    }
    plate(s, rect) {
      if (!this.has("sandStep", "sandDraw", "line")) return false;
      if (!this.sand) this.sandInit(s.count);
      const gl = this.gl, S = this.sand;
      for (let i = 0; i < (s.iterations || 1); i++) this.sandStep(s);
      gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(...rect);
      gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE);
      let u = this.p.line.use();
      gl.uniformMatrix4fv(u.uProj, false, s.proj); gl.uniform4f(u.uCol, .3 * (s.alpha ?? 1), .3 * (s.alpha ?? 1), .28 * (s.alpha ?? 1), 1);
      gl.bindVertexArray(this.frame.v); if (!s.bare) gl.drawArrays(gl.LINES, 0, this.frame.n);
      u = this.p.sandDraw.use();
      gl.uniformMatrix4fv(u.uProj, false, s.proj); gl.uniform1f(u.uSize, s.size); gl.uniform1f(u.uLift, s.lift ?? .22); gl.uniform3fv(u.uTint, s.tint); gl.uniform1f(u.uAlpha, s.alpha ?? 1);
      gl.bindVertexArray(S.buf[S.now].v); gl.drawArrays(gl.POINTS, 0, S.count);
      gl.disable(gl.BLEND); gl.bindVertexArray(null);
      return true;
    }
    clear() { const gl = this.gl; gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.disable(gl.SCISSOR_TEST); gl.clearColor(0, 0, 0, 1); gl.clear(gl.COLOR_BUFFER_BIT); }
  }

  // Projection for the plate: tilt towards the viewer, then perspective.
  function plateMatrix(aspect, o) {
    const ct = Math.cos(o.tilt), st = Math.sin(o.tilt), cs = Math.cos(o.spin), ss = Math.sin(o.spin), f = o.focal, d = o.distance;
    // world: spin about y, then tilt about x, then push away
    const X = [cs, 0, -ss], Z = [ss, 0, cs];
    const col = (v) => { const y = v[1] * ct + v[2] * -st, z = v[1] * st + v[2] * ct; return [v[0], y, z]; };
    const a = col(X), b = col([0, 1, 0]), c = col(Z);
    // clip.w = d - z
    const m = (v) => [v[0] * f / aspect, v[1] * f, 0, -v[2]];
    const t = [(o.x || 0) * d, (o.y || 0) * d, 0, d];
    return new Float32Array([...m(a), ...m(b), ...m(c), ...t]);
  }

  SH.Engine = Engine; SH.rotation = rotation; SH.plateMatrix = plateMatrix; SH.MAX_RINGS = MAX_RINGS;
})(window);
