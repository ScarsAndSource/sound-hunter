// Without WebGL2: the same corridor as plain projected lines, lit by the same rings.
(function (root) {
  "use strict";
  const SH = (root.SH = root.SH || {});
  const L = [];
  const add = (a, b) => { const n = Math.max(1, Math.round(Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]) / 4)); for (let i = 0; i < n; i++) L.push([0, 1, 2].map((k) => a[k] + (b[k] - a[k]) * i / n), [0, 1, 2].map((k) => a[k] + (b[k] - a[k]) * (i + 1) / n)); };
  const quad = (x, y0, y1, z0, z1) => { add([x, y0, z0], [x, y1, z0]); add([x, y0, z1], [x, y1, z1]); add([x, y1, z0], [x, y1, z1]); add([x, y0, z0], [x, y0, z1]); };
  for (const x of [-7, 7]) for (const y of [0, 11]) { add([x, y, -4], [x, y, 70.5]); add([x, y, 83.5], [x, y, 150]); }
  for (const z of [70.5, 83.5, 150]) for (const x of [-7, 7]) add([x, 0, z], [x, 11, z]);
  for (let z = 2; z < 38; z += 2) quad(-5.2, 0, 7.4, z, z + 2);
  for (let z = 48; z < 68; z += 2) quad(-5.2, 0, 7.4, z, z + 2);
  for (let z = 106; z < 146; z += 2) quad(-5.2, 0, 7.4, z, z + 2);
  for (const z of [10, 34, 58, 94, 118, 142]) quad(7, 0, 8.4, z - 2.3, z + 2.3);
  for (let z = 0; z < 150; z += 6) add([-5.2, 0, z], [7, 0, z]);
  for (const x of [-3, 1, 5]) add([x, 0, -4], [x, 0, 150]);
  for (let i = 0; i < 12; i++) { const z = 150 + i * 1.5; add([-7, i, z], [-7, i + 1, z]); add([-7, i + 1, z], [7, i + 1, z]); add([7, i, z], [7, i + 1, z]); }

  class Flat {
    constructor(canvas) { this.canvas = canvas; this.c = canvas.getContext("2d"); this.flat = true; }
    prepare() { return true; } has() { return true; }
    clear() { this.c.fillStyle = "#000"; this.c.fillRect(0, 0, this.canvas.width, this.canvas.height); }
    corridor(s, rect, exact, clip) {
      const c = this.c, W = this.canvas.width, H = this.canvas.height, R = SH.rotation(s.yaw, s.pitch, 0);
      const proj = (p) => { const d = [p[0] - s.cam[0], p[1] - s.cam[1], p[2] - s.cam[2]], z = R[6] * d[0] + R[7] * d[1] + R[8] * d[2]; return [R[0] * d[0] + R[1] * d[1] + R[2] * d[2], R[3] * d[0] + R[4] * d[1] + R[5] * d[2], z]; };
      const put = (v) => [W / 2 + v[0] / v[2] * s.focal * H / 2, H / 2 - v[1] / v[2] * s.focal * H / 2];
      c.save(); if (clip) { c.beginPath(); c.rect(0, H - clip[1] - clip[3], W, clip[3]); c.clip(); }
      c.lineWidth = Math.max(1, H / 700);
      for (let i = 0; i < L.length; i += 2) {
        const a = L[i], b = L[i + 1], m = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2]; let e = 0, col = null;
        for (const r of s.rings) { const d = Math.hypot(m[0] - r.x, m[1] - r.y, m[2] - r.z); if (d > r.radius) continue; const lag = r.age - d / 95; const v = s.calm ? Math.sin(Math.min(1, r.age / 2.6) * 3.14) * .7 : lag < 0 ? 0 : Math.exp(-lag * 2.7) * (1 - d / r.radius * .7) * (r.gain || 1); if (v > e) { e = v; col = r.c; } }
        if (e < .03) continue;
        const p = proj(a), q = proj(b); if (p[2] < .3 || q[2] < .3) continue;
        c.strokeStyle = `rgba(${col.map((v) => Math.round(v * 255)).join()},${Math.min(1, e)})`; c.beginPath(); c.moveTo(...put(p)); c.lineTo(...put(q)); c.stroke();
      }
      const g = s.glowL[3];
      if (g > .03 && s.listener[1] > s.cam[2] + 1) {
        const body = [[[0, 5, 0], [0, 8.1, 0]], [[0, 8, 0], [-1.7, 5, 0]], [[-1.7, 5, 0], [-1.3, 2, 0]], [[0, 8, 0], [1.7, 5, 0]], [[1.7, 5, 0], [1.3, 2, 0]], [[0, 5, 0], [-.9, 2.7, 0]], [[-.9, 2.7, 0], [-.6, 0, 0]], [[0, 5, 0], [.9, 2.7, 0]], [[.9, 2.7, 0], [.6, 0, 0]]];
        const at = (v) => proj([v[0] + s.listener[0], v[1], v[2] + s.listener[1]]);
        c.strokeStyle = `rgba(255,38,56,${Math.min(1, g)})`; c.lineWidth *= 3; c.beginPath();
        for (const [a, b] of body) { c.moveTo(...put(at(a))); c.lineTo(...put(at(b))); }
        const h = at([0, 9.3, -1.5]), o = put(h), r = s.focal * H / 2 / h[2]; for (const k of [1.1, .7, .35]) { c.moveTo(o[0] + r * k, o[1]); c.arc(o[0], o[1], r * k, 0, 7); } c.stroke();
      }
      c.restore();
      return true;
    }
    floor(s, rect) {
      const c = this.c, H = this.canvas.height, y0 = H - rect[1] - rect[3]; c.save(); c.beginPath(); c.rect(rect[0], y0, rect[2], rect[3]); c.clip();
      for (let i = 0; i < 14; i++) { const [x, y, age, r] = s.steps.subarray(i * 4, i * 4 + 4); if (age < 0) continue; const f = age * 95; c.strokeStyle = `rgba(61,245,255,${Math.max(0, 1 - f / r)})`; c.lineWidth = 2; if (f < r) { c.beginPath(); c.arc(rect[0] + x * s.scale, y0 + y * s.scale, f * s.scale, 0, 7); c.stroke(); } c.fillStyle = `rgba(237,230,214,${Math.exp(-age)})`; c.fillRect(rect[0] + x * s.scale - 4, y0 + y * s.scale - 8, 8, 16); }
      c.restore(); return true;
    }
    plate(s, rect) {
      const c = this.c, H = this.canvas.height, y0 = H - rect[1] - rect[3], P = Math.PI / 2; if (!this.g) this.g = Array.from({ length: 5000 }, () => [Math.random() * 2 - 1, Math.random() * 2 - 1]);
      const [n, m] = s.mode, f = (x, y) => Math.cos(n * (x + 1) * P) * Math.cos(m * (y + 1) * P) - Math.cos(m * (x + 1) * P) * Math.cos(n * (y + 1) * P), M = s.proj;
      c.fillStyle = `rgb(${Array.from(s.tint, (v) => Math.round(v * 255)).join()})`;
      for (const p of this.g) {
        const v = f(p[0], p[1]), gx = (f(p[0] + .004, p[1]) - v) / .004, gy = (f(p[0], p[1] + .004) - v) / .004, l = gx * gx + gy * gy + .35;
        p[0] += -gx * v / l * .12 + (Math.random() - .5) * Math.abs(v) * s.drive * .05; p[1] += -gy * v / l * .12 + (Math.random() - .5) * Math.abs(v) * s.drive * .05;
        if (Math.abs(p[0]) > 1 || Math.abs(p[1]) > 1) { p[0] = Math.random() * 2 - 1; p[1] = Math.random() * 2 - 1; }
        const w = M[3] * p[0] + M[11] * p[1] + M[15], x = (M[0] * p[0] + M[8] * p[1] + M[12]) / w, y = (M[1] * p[0] + M[9] * p[1] + M[13]) / w;
        c.fillRect(rect[0] + (x * .5 + .5) * rect[2], y0 + (.5 - y * .5) * rect[3], 1.5, 1.5);
      }
      return true;
    }
    specimen() { return true; }
  }
  SH.Flat = Flat;
})(window);
