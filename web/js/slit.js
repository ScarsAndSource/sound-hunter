// Headlines cut into horizontal slits. Each slit slides on a travelling wave; a loud noise throws them.
(function (root) {
  "use strict";
  const SH = (root.SH = root.SH || {});
  const PAD = 0.16; // room at the sides for slits to slide into, in em

  class Slit {
    constructor(el) {
      this.el = el;
      this.fit = "fit" in el.dataset;
      this.colour = "red" in el.dataset ? "#ff2638" : "ink" in el.dataset ? "#000" : "#ede6d6";
      this.kickV = 0; this.wave = Math.random() * 9; this.shown = false;
      this.label = el.textContent;
      el.setAttribute("aria-label", el.getAttribute("aria-label") || this.label);
      el.classList.add("slit");
      el.textContent = "";
      this.canvas = document.createElement("canvas");
      this.canvas.setAttribute("aria-hidden", "true");
      el.appendChild(this.canvas);
      this.ctx = this.canvas.getContext("2d");
      this.src = document.createElement("canvas");
      this.seen = new IntersectionObserver(([e]) => { this.shown = e.isIntersecting; if (this.shown) this.draw(0, true); }, { rootMargin: "80px" });
      this.seen.observe(el);
      this.layout();
    }
    setText(lines, label) {
      if (this.el.dataset.lines === lines) return;
      this.el.dataset.lines = lines;
      this.el.setAttribute("aria-label", label || lines.replace(/\|/g, " ").toLowerCase());
      this.layout(); this.kick(1);
    }
    layout() {
      const el = this.el, style = getComputedStyle(el), dpr = Math.min(2, devicePixelRatio || 1);
      el.style.fontSize = "";
      let size = parseFloat(style.fontSize);
      const family = style.fontFamily, c = this.src.getContext("2d");
      const font = (s) => `700 condensed ${s}px ${family}`;
      let lines = el.dataset.lines.split("|");
      const room = el.clientWidth || el.parentElement.clientWidth || innerWidth;
      const width = (s, ls) => { c.font = font(s); return Math.max(...ls.map((l) => c.measureText(l).width)); };
      if (this.fit) {
        if (innerWidth > 760 && lines.length > 1) lines = [lines.join(" ")];
        size = Math.min(size * 20, 100 * room / width(100, lines));
        size = Math.min(size, innerHeight * (lines.length > 1 ? .3 : .62));
      } else size = Math.min(size, 100 * room / (width(100, lines) + 100 * PAD));
      c.font = font(size);
      // Full-width words are pulled tall, the way a slit camera pulls whatever passes slowly
      const tall = this.fit ? Math.min(1.75, innerHeight * .4 / lines.length / (size * .72)) : 1;
      const m = c.measureText("HX"), cap = m.actualBoundingBoxAscent * tall, lead = cap * 1.13, pad = size * PAD;
      this.w = Math.ceil(width(size, lines) + pad * 2); this.h = Math.ceil(cap + lead * (lines.length - 1) + size * .03);
      this.src.width = this.w * dpr; this.src.height = this.h * dpr;
      c.setTransform(dpr, 0, 0, dpr * tall, 0, 0); c.font = font(size); c.fillStyle = this.colour; c.textBaseline = "alphabetic";
      lines.forEach((l, i) => c.fillText(l, pad, (cap + i * lead) / tall));
      this.canvas.width = this.src.width; this.canvas.height = this.src.height;
      this.canvas.style.cssText = `width:${this.w}px;height:${this.h}px;margin-left:${-pad}px`;
      this.dpr = dpr; this.pitch = Math.max(3, Math.round(cap / 22)) ; this.em = size; this.lead = lead;
      this.draw(0, true);
    }
    kick(v) { this.kickV = Math.min(1.6, this.kickV + v); }
    draw(dt, force) {
      if (!this.shown && !force) return;
      this.kickV *= Math.exp(-dt * 3.2);
      this.wave += dt * (1 + this.kickV * 14);
      if (!force && this.kickV < .004 && !SH.tremble) return;
      const c = this.ctx, d = this.dpr, W = this.canvas.width, rows = Math.ceil(this.h / this.pitch), k = SH.calm ? 0 : this.kickV;
      c.clearRect(0, 0, W, this.canvas.height);
      for (let i = 0; i < rows; i++) {
        const y = i * this.pitch, u = y / this.em;
        // Resting cuts, so the word always looks as if it has been through something
        const g = Math.sin(i * 12.9898) * 43758.5453, h = g - Math.floor(g);
        let x = (h > .82 ? (h - .91) * .5 : 0) * this.em * .34;
        x += Math.sin(u * 21 - this.wave * 5) * Math.sin(u * 5.3 + this.wave * 1.7) * this.em * .1 * k;
        if (h > .5) x += Math.sin(this.wave * 9 + i * 2.4) * this.em * .13 * k * k;
        if (!SH.calm && SH.tremble) x += Math.sin(this.wave * 23 + i) * SH.tremble * this.em * .012;
        const gap = Math.min(this.pitch * .72, Math.max(.8, this.pitch * .1) + k * this.pitch * .5 * h);
        const sy = Math.round(y * d), sh = Math.max(1, Math.round((this.pitch - gap) * d));
        if (sy + sh > this.src.height) continue;
        c.drawImage(this.src, 0, sy, W, sh, x * d, sy, W, sh);
      }
    }
  }
  SH.Slit = Slit;
})(window);
