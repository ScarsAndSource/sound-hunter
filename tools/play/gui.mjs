// Draws every ScreenGui onto a 2D canvas, from the same geometry the simulator uses for clicks.
import { geometry } from "../roblox/layout.mjs";

const FACES = { TitilliumWeb: ['"Titillium Web",Bahnschrift,"Segoe UI",sans-serif', 1.521], PatrickHand: ['"Patrick Hand","Ink Free",cursive', 1.354] };
const css = (c, a = 1) => `rgba(${(c.r * 255) | 0},${(c.g * 255) | 0},${(c.b * 255) | 0},${a})`;
const VISUAL = /^(Frame|CanvasGroup|ScrollingFrame|TextLabel|TextButton|TextBox)$/;

export function createGui(canvas) {
  const pen = canvas.getContext("2d");
  let screen = [0, 0];
  const at = (keys, t) => { let i = 1; while (i < keys.length - 1 && t > keys[i].time) i++; const a = keys[i - 1], b = keys[i] ?? a, k = b.time === a.time ? 0 : Math.min(1, Math.max(0, (t - a.time) / (b.time - a.time))); return [a, b, k]; };

  function fillOf(node, g, color, alpha) {
    const gradient = node.children.find((c) => c.className === "UIGradient" && c.p.Enabled !== false);
    if (!gradient) return css(color, alpha);
    const turn = (gradient.p.Rotation * Math.PI) / 180, dx = Math.cos(turn), dy = Math.sin(turn), half = (Math.abs(g.w * dx) + Math.abs(g.h * dy)) / 2, cx = g.x + g.w / 2, cy = g.y + g.h / 2;
    const paint = pen.createLinearGradient(cx - dx * half, cy - dy * half, cx + dx * half, cy + dy * half);
    const colors = gradient.p.Color.keypoints, fades = gradient.p.Transparency.keypoints;
    for (const t of new Set([...colors, ...fades].map((k) => k.time))) {
      const [a, b, k] = at(colors, t), [c, d, q] = at(fades, t), mix = (key) => color[key] * (a.value[key] + (b.value[key] - a.value[key]) * k);
      paint.addColorStop(Math.min(1, Math.max(0, t)), css({ r: mix("r"), g: mix("g"), b: mix("b") }, alpha * (1 - (c.value + (d.value - c.value) * q))));
    }
    return paint;
  }

  function text(node, g) {
    const p = node.p, alpha = 1 - p.TextTransparency;
    if (alpha <= 0.004 || p.Text === "") return;
    const [face, line] = FACES[/(\w+)\.json$/.exec(p.FontFace.family)?.[1]] ?? FACES.TitilliumWeb, size = p.TextSize * g.scale;
    pen.font = `${p.FontFace.weight.value} ${size / line}px ${face}`;
    let runs = [{ text: p.Text, color: p.TextColor3 }];
    if (p.RichText) {
      runs = []; let color = p.TextColor3;
      for (const token of p.Text.split(/(<[^<>]*>)/)) { const tag = /color="#(\w{6})"/i.exec(token); if (tag) { const n = parseInt(tag[1], 16); color = { r: (n >> 16) / 255, g: ((n >> 8) & 255) / 255, b: (n & 255) / 255 }; } else if (/^<\//.test(token)) color = p.TextColor3; else if (token && token[0] !== "<") runs.push({ text: token.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&"), color }); }
    }
    const wide = (s) => pen.measureText(s).width;
    let lines = [runs];
    if (p.TextWrapped && !p.RichText) { lines = []; let now = ""; for (const word of p.Text.split(" ")) { const next = now ? `${now} ${word}` : word; if (now && wide(next) > g.w + 1) { lines.push([{ text: now, color: p.TextColor3 }]); now = word; } else now = next; } lines.push([{ text: now, color: p.TextColor3 }]); }
    else if (p.TextTruncate.name !== "None" && !p.RichText && wide(p.Text) > g.w) { let cut = p.Text; while (cut.length > 1 && wide(`${cut}…`) > g.w) cut = cut.slice(0, -1); lines = [[{ text: `${cut}…`, color: p.TextColor3 }]]; }
    if (p.MaxVisibleGraphemes >= 0) lines = [[{ text: p.Text.slice(0, p.MaxVisibleGraphemes), color: p.TextColor3 }]];
    const tall = lines.length * size, top = p.TextYAlignment.name === "Top" ? g.y : p.TextYAlignment.name === "Bottom" ? g.y + g.h - tall : g.y + (g.h - tall) / 2;
    pen.textBaseline = "alphabetic";
    lines.forEach((parts, row) => {
      const total = parts.reduce((sum, r) => sum + wide(r.text), 0), align = p.TextXAlignment.name;
      let x = align === "Left" ? g.x : align === "Right" ? g.x + g.w - total : g.x + (g.w - total) / 2;
      const y = top + row * size + size * (line === 1.354 ? 0.77 : 0.745);
      for (const r of parts) {
        if (p.TextStrokeTransparency < 0.99) { pen.strokeStyle = css(p.TextStrokeColor3, (1 - p.TextStrokeTransparency) * alpha); pen.lineWidth = 2; pen.lineJoin = "round"; pen.strokeText(r.text, x, y); }
        pen.fillStyle = css(r.color, alpha); pen.fillText(r.text, x, y); x += wide(r.text);
      }
    });
  }

  function path(node, g) {
    const points = node.controlPoints;
    if (!node.p.Visible || !points || points.length < 2) return;
    pen.beginPath();
    for (let i = 0; i < points.length; i++) { const { X, Y } = points[i].position, x = g.x + X.scale * g.w + X.offset * g.scale, y = g.y + Y.scale * g.h + Y.offset * g.scale; i ? pen.lineTo(x, y) : pen.moveTo(x, y); }
    pen.strokeStyle = css(node.p.Color3); pen.lineWidth = Math.max(0.6, node.p.Thickness * g.scale); pen.lineJoin = "round"; pen.stroke();
  }

  const order = (a, b) => (a.p.ZIndex ?? 1) - (b.p.ZIndex ?? 1);
  function children(node, g) {
    let list = node.children.filter((c) => c.className === "Path2D" || VISUAL.test(c.className));
    if (!list.length) return;
    let mixed = false; for (const c of list) if ((c.p.ZIndex ?? 1) !== (list[0].p.ZIndex ?? 1)) { mixed = true; break; }
    if (mixed) list = list.sort(order);
    for (const c of list) c.className === "Path2D" ? path(c, g) : object(c);
  }
  function object(node) {
    const p = node.p;
    if (!p.Visible) return;
    const g = geometry(node);
    if (g.x > screen[0] + 400 || g.y > screen[1] + 900 || g.x + g.w < -900 || g.y + g.h < -900) return;
    const turned = p.Rotation % 360 !== 0, clip = p.ClipsDescendants && !turned;
    if (turned) { pen.save(); pen.translate(g.x + g.w / 2, g.y + g.h / 2); pen.rotate((p.Rotation * Math.PI) / 180); pen.translate(-g.x - g.w / 2, -g.y - g.h / 2); }
    const alpha = 1 - p.BackgroundTransparency, corner = node.children.find((c) => c.className === "UICorner"), stroke = node.children.find((c) => c.className === "UIStroke" && c.p.Enabled);
    const box = () => { pen.beginPath(); const r = corner ? Math.min(corner.p.CornerRadius.scale * Math.min(g.w, g.h) + corner.p.CornerRadius.offset * g.scale, Math.min(g.w, g.h) / 2) : 0; r > 0 ? pen.roundRect(g.x, g.y, g.w, g.h, r) : pen.rect(g.x, g.y, g.w, g.h); };
    if (alpha > 0.004 && g.w > 0 && g.h > 0) { pen.fillStyle = fillOf(node, g, p.BackgroundColor3, alpha); if (corner) { box(); pen.fill(); } else pen.fillRect(g.x, g.y, g.w, g.h); }
    if (stroke && stroke.p.Transparency < 1) { box(); pen.strokeStyle = css(stroke.p.Color, 1 - stroke.p.Transparency); pen.lineWidth = stroke.p.Thickness * g.scale; pen.stroke(); }
    if (clip) { pen.save(); pen.beginPath(); pen.rect(g.x, g.y, g.w, g.h); pen.clip(); }
    if (p.Text !== undefined) text(node, g);
    children(node, g);
    if (clip) pen.restore();
    if (turned) pen.restore();
  }

  return {
    draw(playerGui, width, height, ratio) {
      screen = [width, height];
      if (canvas.width !== Math.round(width * ratio) || canvas.height !== Math.round(height * ratio)) { canvas.width = Math.round(width * ratio); canvas.height = Math.round(height * ratio); }
      pen.setTransform(ratio, 0, 0, ratio, 0, 0); pen.clearRect(0, 0, width, height);
      const screens = playerGui.children.filter((s) => s.className === "ScreenGui" && s.p.Enabled).sort((a, b) => a.p.DisplayOrder - b.p.DisplayOrder);
      for (const one of screens) children(one, geometry(one));
    },
  };
}
