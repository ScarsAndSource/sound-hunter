// The school from above, in studs, drawn as a surveyor would. Rings light the walls they reach.
(function (root) {
  "use strict";
  const SH = (root.SH = root.SH || {});
  const CYAN = "61,245,255", RED = "255,38,56";
  const HUES = ["61,245,255", "88,255,178", "158,110,255", "255,120,240", "186,255,74", "140,206,255", "52,138,255"];

  // The real ground floor, cut from the game's own map
  const school = SH.school, ROOMS = school.rooms.map(([name, x0, y0, x1, y1]) => [x0, y0, x1 - x0, y1 - y0, name]);
  const segs = school.segs.map((e) => [e[0], e[1], e[2], e[3], e[4] ? .42 : 1]), nodes = school.nodes;
  const next = nodes.map(() => []);
  for (const [a, b] of school.links) { next[a].push(b); next[b].push(a); }
  const near = (x, y) => { let best = 0, d = 1e9; nodes.forEach((n, i) => { const e = Math.hypot(n[0] - x, n[1] - y); if (e < d && next[i].length) { d = e; best = i; } }); return best; };
  const spot = (x, y) => nodes[near(x, y)].slice();
  function route(from, to) {
    const a = near(from[0], from[1]), b = near(to[0], to[1]), cost = nodes.map(() => 1e9), back = nodes.map(() => -1), open = new Set([a]); cost[a] = 0;
    while (open.size) {
      let i = -1; for (const o of open) if (i < 0 || cost[o] < cost[i]) i = o;
      if (i === b) break; open.delete(i);
      for (const j of next[i]) { const c = cost[i] + Math.hypot(nodes[i][0] - nodes[j][0], nodes[i][1] - nodes[j][1]); if (c < cost[j]) { cost[j] = c; back[j] = i; open.add(j); } }
    }
    const path = []; for (let i = b; i >= 0; i = back[i]) path.unshift(nodes[i].slice());
    return path;
  }
  const randomSpot = () => nodes[Math.floor(Math.random() * nodes.length)].slice();

  class Plan {
    constructor(canvas, options) {
      Object.assign(this, { canvas, ctx: canvas.getContext("2d"), rings: [], ink: false, base: 0, ox: 0, oy: 0, scale: 4, px: .5, py: .5 }, options);
      this.resize();
    }
    resize() {
      const d = Math.min(2, devicePixelRatio || 1); this.w = this.canvas.clientWidth; this.h = this.canvas.clientHeight; this.d = d;
      this.canvas.width = Math.round(this.w * d); this.canvas.height = Math.round(this.h * d);
    }
    X(x) { return this.w * this.px + (x - this.ox) * this.scale; }
    Y(y) { return this.h * this.py + (y - this.oy) * this.scale; }
    world(cx, cy) { return [(cx - this.w * this.px) / this.scale + this.ox, (cy - this.h * this.py) / this.scale + this.oy]; }
    ping(x, y, radius, hue, gain) { this.rings.push({ x, y, radius, hue: hue || CYAN, age: 0, gain: gain || 1 }); if (this.rings.length > 14) this.rings.shift(); }
    begin(dt) {
      const c = this.ctx; c.setTransform(this.d, 0, 0, this.d, 0, 0);
      c.fillStyle = this.ink ? "#ede6d6" : "#000"; c.fillRect(0, 0, this.w, this.h);
      for (const r of this.rings) r.age += dt;
      this.rings = this.rings.filter((r) => r.age < r.radius / 95 + 1.6);
    }
    walls() {
      const c = this.ctx, bins = new Map(), ink = this.ink;
      for (const s of segs) {
        const mx = (s[0] + s[2]) / 2, my = (s[1] + s[3]) / 2; let best = this.base * s[4], hue = ink ? "0,0,0" : "237,230,214";
        for (const r of this.rings) {
          const d = Math.hypot(mx - r.x, my - r.y); if (d > r.radius) continue;
          let e;
          if (SH.calm) e = Math.sin(Math.min(1, r.age / 2) * Math.PI) * .8;
          else { const lag = r.age - d / 95; if (lag < 0) continue; e = Math.exp(-lag * 2.6); }
          e *= (1 - Math.pow(d / r.radius, 5)) * s[4] * r.gain;
          if (e > best) { best = e; hue = r.hue; }
        }
        if (best < .03) continue;
        const key = hue + "|" + Math.ceil(best * 10); let p = bins.get(key); if (!p) bins.set(key, p = new Path2D());
        p.moveTo(this.X(s[0]), this.Y(s[1])); p.lineTo(this.X(s[2]), this.Y(s[3]));
      }
      c.lineCap = "round";
      for (const [key, p] of bins) { const [hue, a] = key.split("|"); c.strokeStyle = `rgba(${ink && hue !== RED ? "0,0,0" : hue},${a / 10})`; c.lineWidth = 1 + a / 10 * .9; c.stroke(p); }
    }
    waves() {
      if (SH.calm) return;
      const c = this.ctx;
      for (const r of this.rings) {
        const f = r.age * 95; if (f > r.radius) continue;
        for (let i = 0; i < 4; i++) { const q = f - i * 2.2; if (q < 0) break; c.beginPath(); c.arc(this.X(r.x), this.Y(r.y), q * this.scale, 0, 7); c.strokeStyle = `rgba(${this.ink && r.hue !== RED ? "0,0,0" : r.hue},${(1 - Math.pow(f / r.radius, 3)) * [.95, .4, .2, .1][i] * r.gain})`; c.lineWidth = i ? 1 : 1.8; c.stroke(); }
      }
    }
    body(x, y, yaw, colour, tall) {
      const c = this.ctx, s = Math.max(this.scale, 2.6); c.save(); c.translate(this.X(x), this.Y(y)); c.rotate(yaw); c.scale(s, s); c.fillStyle = colour;
      if (tall) {
        // A horn, seen from above, and arms that are too long
        c.strokeStyle = colour; c.lineWidth = .55; c.lineCap = "round"; c.beginPath(); c.moveTo(-1.2, .6); c.lineTo(-2.9, -1.2); c.lineTo(-2.2, -4.2); c.moveTo(1.2, .6); c.lineTo(2.9, -1.2); c.lineTo(2.2, -4.2); c.stroke();
        c.fillRect(-1.4, .2, 2.8, .9); c.beginPath(); c.moveTo(-.25, .4); c.lineTo(.25, .4); c.lineTo(1.3, -2.1); c.lineTo(-1.3, -2.1); c.fill();
      }
      else { c.fillRect(-1.95, -.5, 3.9, 1); c.fillRect(-.6, -.75, 1.2, 1.35); }
      c.restore();
    }
    text(s, x, y, colour, size, align) { const c = this.ctx; c.font = `${size || 13}px Consolas, "SF Mono", Menlo, monospace`; c.fillStyle = colour; c.textAlign = align || "left"; c.fillText(s, x, y); }
  }
  SH.Plan = Plan; SH.plan = { ROOMS, route, randomSpot, spot, den: school.den, HUES, RED, CYAN };
})(window);
