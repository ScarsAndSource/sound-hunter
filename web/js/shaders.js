// GLSL for the whole site and the key art. Distances are studs, as in the game.
(function (root) {
  "use strict";

  const HEAD = `#version 300 es
precision highp float;
precision highp int;
`;

  const QUAD = HEAD + `
void main() {
  vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
  gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}`;

  const COMMON = `
float hash11(float p) { p = fract(p * .1031); p *= p + 33.33; return fract(p * (p + p)); }
float hash21(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
vec3 hash23(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yzz) * q.zyx); }
mat2 rot(float a) { float c = cos(a), s = sin(a); return mat2(c, -s, s, c); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash21(i), hash21(i + vec2(1, 0)), f.x), mix(hash21(i + vec2(0, 1)), hash21(i + 1.), f.x), f.y);
}
// Signed displacement of a vibrating square plate, p in [-1, 1]. Zero is where sand collects.
float chladni(vec2 p, vec2 nm) {
  vec2 u = (p + 1.) * 1.5707963;
  return cos(nm.x * u.x) * cos(nm.y * u.y) - cos(nm.y * u.x) * cos(nm.x * u.y);
}
`;

  const SDF = `
float box(vec3 p, vec3 b) { vec3 q = abs(p) - b; return length(max(q, 0.)) + min(max(q.x, max(q.y, q.z)), 0.); }
float corner(vec2 q) { return length(max(q, 0.)) + min(max(q.x, q.y), 0.); }
float cap(vec3 p, vec3 a, vec3 b, float r) { vec3 pa = p - a, ba = b - a; return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0., 1.)) - r; }
float cone(vec3 p, vec3 a, vec3 b, float r1, float r2) { vec3 pa = p - a, ba = b - a; float h = clamp(dot(pa, ba) / dot(ba, ba), 0., 1.); return length(pa - ba * h) - mix(r1, r2, h); }
float cyl(vec3 p, float r, float h) { return corner(vec2(length(p.xz) - r, abs(p.y) - h)); }
float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.) / k; return min(a, b) - h * h * k * .25; }
#define U(dd, mm) { float _d = (dd); if (_d < d) { d = _d; m = float(mm); } }
`;

  // A corridor in the Abandoned School. Hall 14 wide, 11 high; a crossing at z 77; stairs from z 150.
  const CORRIDOR_MAP = `
uniform vec4 uListener;            // x, z, yaw, stride phase. z < -500 hides it
uniform float uReach;              // 0 arms hang, 1 arms lifted towards the viewer
uniform vec4 uBody[BODIES];        // x, z, yaw, stride phase
uniform vec4 uPose[BODIES];        // right arm raise, left arm raise, crouch, lean

float bodyMap(vec3 p, vec4 b, vec4 pose) {
  vec3 q = p - vec3(b.x, 0., b.y);
  float bound = length(q - vec3(0, 2.6 - pose.z * 1.1, 0)) - 4.;
  if (bound > 1.) return bound;
  q.xz = rot(b.z) * q.xz;
  float c = pose.z;
  q.y += c * 1.1;
  q.yz = rot(-pose.w) * q.yz;
  float s = sin(b.w) * .8;
  float d = 1e3;
  for (int i = 0; i < 2; i++) {
    float e = i == 0 ? 1. : -1.;
    vec3 l = q - vec3(e * .5, 2. , 0.);
    l.yz = rot(s * e + c * .9 * (e > 0. ? 1. : -.4)) * l.yz;
    d = min(d, box(l + vec3(0, 1., 0), vec3(.46, .98, .46)));
    vec3 a = q - vec3(e * 1.5, 3.8, 0.);
    a.yz = rot(-s * e - (e > 0. ? pose.x : pose.y)) * a.yz;
    d = min(d, box(a + vec3(0, .8, 0), vec3(.46, .98, .46)));
  }
  d = min(d, box(q - vec3(0, 3., 0), vec3(.99, .99, .48)));
  d = min(d, cyl(q - vec3(0, 4.62, 0), .5, .42) - .13);
  return d;
}

vec3 listenerLocal(vec3 p) { vec3 q = p - vec3(uListener.x, 0., uListener.y); q.xz = rot(uListener.z) * q.xz; return q; }
vec3 hornLocal(vec3 q) {
  float s = sin(uListener.w) * .22;
  vec3 h = q - vec3(-s * .4, 9.0, -1.5);
  h.xy = rot(.2 + s) * h.xy;
  h.yz = rot(.1) * h.yz;
  return h;
}
float hornRadius(float a) { return .13 + .16 * a + .8 * a * a * a; }

// Two metres too tall, folded to fit under the ceiling. Where a face should be, a horn.
float listenerMap(vec3 p, out float part) {
  part = 0.;
  vec3 q = p - vec3(uListener.x, 0., uListener.y);
  float bound = length(q - vec3(0, 5., 0)) - 6.6;
  if (bound > 1.) return bound;
  q.xz = rot(uListener.z) * q.xz;
  float s = sin(uListener.w), d = 1e3;
  float sway = s * .22;
  vec3 hip = vec3(sway, 5.1, .1), chest = vec3(sway * .3, 8.1, -.55), neck = vec3(-sway * .4, 9.0, -1.5);
  float torso = cone(q, hip, chest, .34, .82);
  torso += .055 * sin(q.y * 9. + abs(q.x) * 3.) * smoothstep(6., 6.8, q.y);
  d = smin(torso, cone(q, hip - vec3(.35, 0, 0), hip + vec3(.35, 0, 0), .34, .34), .5);
  for (int i = 0; i < 2; i++) {
    float e = i == 0 ? 1. : -1.;
    float st = s * e;
    vec3 k = vec3(e * .85, 2.75, -.75 + st * .6), f = vec3(e * .62, .12 + max(st, 0.) * .5, -.1 + st * 1.5);
    d = smin(d, cone(q, hip + vec3(e * .4, 0, 0), k, .25, .15), .25);
    d = smin(d, cone(q, k, f, .16, .11), .12);
    d = smin(d, cone(q, f, f + vec3(e * .1, -.05, -1.1), .12, .05), .15);
    vec3 sh = chest + vec3(e * .95, .15, 0), el = mix(vec3(e * 1.75, 5.1, -.2 - st * .5), vec3(e * 2.0, 6.3, -1.7), uReach);
    vec3 ha = mix(vec3(e * 1.35, 2.2, -1.1 - st * 1.1), vec3(e * 1.5, 6.6 + e * .5, -4.3), uReach);
    d = smin(d, cone(q, chest, sh, .4, .24), .3);
    d = smin(d, cone(q, sh, el, .2, .12), .15);
    d = smin(d, cone(q, el, ha, .13, .09), .1);
    vec3 dir = normalize(ha - el);
    for (int j = 0; j < 4; j++) {
      float w = (float(j) - 1.5) * .3;
      vec3 kn = ha + dir * .75 + vec3(w * .8, w * w * -.4 , 0.);
      d = min(d, cone(q, ha, kn, .07, .055));
      d = min(d, cone(q, kn, kn + normalize(dir + vec3(w, -.5, -.2)) * .85, .055, .015));
    }
  }
  d = smin(d, cone(q, chest, neck, .3, .17), .3);
  // The head: a listening horn, mouth towards whatever it is facing.
  vec3 h = hornLocal(q);
  float a = clamp((.25 - h.z) / 2.0, 0., 1.), r = hornRadius(a);
  float horn = max(abs(length(h.xy) - r) * .6 - .03, max(-h.z - 1.75, h.z - .25));
  if (horn < d) part = 1.;
  return min(d, horn);
}

vec2 map(vec3 p) {
  float m = 1.;
  float hy = abs(p.y - 5.5) - 5.5;
  float space = max(corner(vec2(abs(p.x) - 7., hy)), max(p.z - 151., -p.z - 40.));
  space = min(space, corner(vec2(abs(p.z - 77.) - 6.5, hy)));
  // Doorways on the right are shallow and shut; the two on the left are open.
  float base = p.z > 77. ? 94. : 10.;
  float k = clamp(round((p.z - base) / 24.), 0., 2.), dz = p.z - base - k * 24.;
  float frame = corner(vec2(abs(dz) - 2.3, p.y - 8.4));
  space = min(space, max(frame, abs(p.x - 7.) - .6));
  float oz = p.z - (p.z > 72. ? 101. : 43.);
  float open = corner(vec2(abs(oz) - 2.4, p.y - 8.4));
  space = min(space, max(open, abs(p.x + 14.) - 7.8));
  space = min(space, max(max(abs(p.x + 17.) - 9., abs(oz) - 9.), hy));
  space = min(space, max(abs(p.x) - 7., max(abs(p.z - 162.) - 12., abs(p.y - 13.) - 13.)));
  float d = -space;

  // Architraves
  U(max(max(frame - .45, -frame), abs(p.x - 7.) - .16), 5)
  U(max(max(open - .45, -open), abs(p.x + 7.) - .16), 5)
  U(box(vec3(p.x - 7.55, p.y - 3.9, dz - 1.75), vec3(.14, .1, .34)), 6)
  U(box(vec3(p.x - 6.15, p.y - 9.5, dz + 2.1), vec3(.85, .42, .06)), 6)

  // Lockers
  if (p.x < 0.) {
    vec2 seg = p.z < 43. ? vec2(2., 18.) : p.z < 77. ? vec2(48., 10.) : p.z < 101. ? vec2(86., 5.) : vec2(106., 20.);
    float row = box(p - vec3(-6.1, 3.7, seg.x + seg.y), vec3(.9, 3.7, seg.y));
    if (row < 2.6) {
      float u = (p.z - seg.x) * .5, c0 = floor(u), side = fract(u) > .5 ? 1. : -1.;
      for (int i = 0; i < 2; i++) {
        float c = c0 + (i == 0 ? 0. : side);
        if (c < 0. || c >= seg.y) continue;
        float h = hash11(c + seg.x * 1.7);
        vec3 q = p - vec3(-5.2, 3.7, seg.x + c * 2.);
        if (h > .74) {
          row = max(row, -box(q - vec3(-.75, .05, 1.), vec3(.84, 3.4, .88)));
          vec3 e = q - vec3(0, .05, .1);
          e.xz = rot(-(.25 + (h - .74) * 4.6)) * e.xz;
          U(box(e - vec3(0., 0., .9), vec3(.05, 3.4, .9)), 8)
          U(box(q - vec3(-.8, 1.9, 1.), vec3(.8, .04, .88)), 4)
        }
        float g = hash11(c * 3.1 + seg.x);
        if (g > .72) U(box(q - vec3(-.9, 4.35 + g * .3, 1.), vec3(.6, .3 + g * .35, .55 + g * .3)), 9)
      }
    }
    U(row, 4)
  } else {
    // Noticeboards, one bench, one chair on its side, a bucket
    float bz = p.z - (p.z > 77. ? 106. : 22.), bk = clamp(round(bz / 24.), 0., 1.);
    U(box(vec3(p.x - 6.95, p.y - 5.8, bz - bk * 24.), vec3(.14, 1.7, 3.4)), 7)
    vec3 b = p - vec3(5.6, 0., 47.);
    float bench = box(b - vec3(0, 1.75, 0), vec3(.75, .12, 3.4));
    bench = min(bench, box(vec3(b.x, b.y - .85, abs(b.z) - 2.7), vec3(.6, .85, .12)));
    U(bench, 9)
    vec3 c = p - vec3(3.2, 1.02, 27.);
    float cb = length(c) - 3.4;
    if (cb < .5) {
      c.xz = rot(.7) * c.xz; c.xy = rot(1.5708) * c.xy;
      float ch = box(c - vec3(0, .2, 0), vec3(1., .09, 1.));
      ch = min(ch, box(vec3(abs(c.x) - .9, c.y + .85, abs(c.z) - .9), vec3(.08, 1., .08)));
      ch = min(ch, box(vec3(abs(c.x) - .9, c.y - 1.2, c.z - .92), vec3(.08, 1., .08)));
      ch = min(ch, box(c - vec3(0, 1.8, .92), vec3(.9, .42, .06)));
      U(ch, 9)
    } else U(cb, 9)
    vec3 bu = p - vec3(4.6, .8, 65.);
    U(max(abs(length(bu.xz) - .62 - bu.y * .12) - .04, abs(bu.y) - .8), 9)
  }

  // Ceiling: strip lights that have not worked for years, and pipes
  if (p.y > 6.) {
    float fk = clamp(round((p.z - 8.) / 16.), 0., 8.);
    vec3 f = p - vec3(0, 10.6, 8. + fk * 16.);
    if (fk == 2. || fk == 6.) { f.z -= 2.6; f.y -= .1; f.yz = rot(fk == 2. ? -.42 : -.3) * f.yz; f.z += 2.6; }
    U(box(f, vec3(.75, .15, 2.6)), 3)
    float j = abs(p.z - round(p.z / 13.) * 13.) - .22;
    float pipe = length(p.xy - vec2(6.2, 10.25)) - .3;
    pipe = min(pipe, max(length(p.xy - vec2(6.2, 10.25)) - .4, j));
    pipe = min(pipe, length(p.xy - vec2(5.5, 10.6)) - .15);
    U(max(pipe, p.z - 151.), 10)
  }

  // Stairs
  if (p.z > 138.) {
    float si = clamp(floor((p.z - 150.) / 1.5), 0., 11.);
    for (int i = -1; i < 2; i++) {
      float s = clamp(si + float(i), 0., 11.);
      U(box(p - vec3(0, (s + 1.) * .5, 162. + s * .75), vec3(7., (s + 1.) * .5, 12. - s * .75)), 11)
    }
    vec3 r = p; r.x = abs(r.x) - 4.6;
    vec2 q = vec2(r.z - 150., r.y - 3.6);
    float slope = abs(dot(q, vec2(-.5547, .83205)));
    U(max(length(vec2(r.x, slope)) - .11, max(-q.x - .4, q.x - 19.)), 12)
    float bi = clamp(floor((p.z - 150.) / 1.5), 0., 11.);
    U(box(r - vec3(0, bi + 2.4, 150.75 + bi * 1.5), vec3(.05, 1.7, .05)), 12)
  }

#ifndef LITE
  for (int i = 0; i < BODIES; i++) if (uBody[i].y > -500.) U(bodyMap(p, uBody[i], uPose[i]), 20 + i)
  if (uListener.y > -500.) { float part; float l = listenerMap(p, part); if (l < d) { d = l; m = 30. + part; } }
#endif
  return vec2(d, m);
}

float ln(float d, float px) { return smoothstep(px * 1.1, px * .25, abs(d)); }
float grid(float x, float s, float px) { return ln((fract(x / s + .5) - .5) * s, px) * clamp(s / px / 7. - .3, 0., 1.); }
float rect(vec2 p, vec2 b, float px) { return ln(corner(abs(p) - b), px); }

float detail(vec3 p, vec3 n, float m, float px) {
  float v = 0.;
  if (m < 1.5) {
    if (n.y > .7) {
      v = max(grid(p.x + 1., 2., px), grid(p.z, 2., px)) * .8;
      vec2 c = floor((p.xz + vec2(2., 1.)) / 2.), f = fract((p.xz + vec2(2., 1.)) / 2.) - .5;
      float h = hash21(c);
      if (h > .86) v = max(v, ln(dot(f, vec2(cos(h * 90.), sin(h * 90.))) * 2. + sin(f.x * 9.) * .08, px) * .8);
    } else if (n.y < -.7) {
      v = max(grid(p.x + 1.75, 3.5, px), grid(p.z, 4., px)) * .5;
    } else {
      float u = abs(n.x) > .5 ? p.z : p.x;
      v = max(ln(p.y - 3.9, px), ln(p.y - 4.15, px)) * .9;
      v = max(v, ln(p.y - .55, px));
      float ro = floor(p.y / .65);
      if (p.y < 3.9 && p.y > .55) v = max(v, max(grid(p.y, .65, px), grid(u + mod(ro, 2.) * .65, 1.3, px)) * .4);
      // Something dragged its hand along the plaster.
      for (int i = 0; i < 4; i++) {
        float g = float(i), cu = u - 57. , a = 6.6 + g * .34 + sin(cu * .35 + g * .4) * .3 + cu * .06 * (p.x > 0. ? 1. : -1.);
        v = max(v, ln(p.y - a, px * (1.4 + hash11(floor(u * 3.) + g) )) * step(abs(cu + g * .5), 5.5 - g * .6) * step(.12, hash11(floor(u * 7.) + g)));
      }
    }
  } else if (m < 4.5 && m > 3.5 || m > 7.5 && m < 8.5) {
    float seg = p.z < 43. ? 2. : p.z < 77. ? 48. : p.z < 101. ? 86. : 106.;
    float w = fract((p.z - seg) * .5) * 2. - 1.;
    if (abs(n.x) > .6 || m > 7.5) {
      if (m < 5.) v = rect(vec2(w, p.y - 3.75), vec2(.93, 3.42), px);
      else w = clamp((p.x + 4.3), -1., 1.);
      for (int i = 0; i < 4; i++) {
        float y = 6.35 - float(i) * .24;
        v = max(v, ln(p.y - y, px) * step(abs(w), .5));
        v = max(v, ln(p.y - 1.3 - float(i) * .24, px) * step(abs(w), .5));
      }
      v = max(v, rect(vec2(w - .62, p.y - 3.9), vec2(.1, .34), px));
      v = max(v, rect(vec2(w, p.y - 5.1), vec2(.26, .13), px));
    }
  } else if (m > 6.5 && m < 7.5) {
    float bz = p.z - (p.z > 77. ? 106. : 22.); bz -= clamp(round(bz / 24.), 0., 1.) * 24.;
    vec2 q = vec2(bz, p.y - 5.8);
    v = rect(q, vec2(3.2, 1.5), px);
    for (int i = 0; i < 6; i++) {
      float g = float(i);
      vec2 o = vec2(-2.5 + g * 1.0, (hash11(g + 3.) - .5) * 1.3), sz = vec2(.34 + hash11(g) * .16, .48);
      vec2 l = rot((hash11(g + 9.) - .5) * .5) * (q - o);
      v = max(v, rect(l, sz, px));
      if (corner(abs(l) - sz) < 0.) v = max(v, grid(l.y, .17, px) * step(abs(l.x), sz.x * .72) * .6);
    }
  } else if (m > 10.5 && m < 11.5) {
    v = n.y > .7 ? ln(fract((p.z - 150.) / 1.5) * 1.5 - .22, px) : 0.;
  } else if (m > 30.5 && m < 31.5) {
    vec3 h = hornLocal(listenerLocal(p));
    float a = clamp((.25 - h.z) / 2.0, 0., 1.);
    v = ln((fract(a * 8. + .3) - .5) / 4., px * 1.4) * smoothstep(.15, .6, a) + ln(1.72 + h.z, px * 2.);
  } else if (m > 29.5 && m < 30.5) {
    vec3 q = listenerLocal(p);
    if (abs(q.x) < 1. && q.y > 5.6 && q.y < 8.3) v = ln((fract(q.y * 2.6 - abs(q.x) * .9) - .5) / 2.6, px * 1.2) * smoothstep(.06, .2, abs(q.x));
  }
  // Door leaves sit in the recess of the wall itself
  if (m < 1.5 && p.x > 7.3) {
    float base = p.z > 77. ? 94. : 10., dz = p.z - base - clamp(round((p.z - base) / 24.), 0., 2.) * 24.;
    v = max(rect(vec2(dz, p.y - 5.9), vec2(1.1, 1.5), px), rect(vec2(dz, p.y - 5.9), vec2(1.25, 1.65), px));
    v = max(v, rect(vec2(dz, p.y - 2.), vec2(1.5, 1.2), px));
    if (abs(dz) < 1.1 && abs(p.y - 5.9) < 1.5) v = max(v, max(grid(dz + p.y, .5, px), grid(dz - p.y, .5, px)) * .5);
  }
  return v;
}`;

  // The four pickups, one at a time.
  const ITEM_MAP = `
uniform int uItem;
uniform float uMorph;
vec2 map(vec3 p) {
  float d = 1e3, m = 1.;
  if (uItem == 0) {
    d = box(p - vec3(0, -.2, 0), vec3(1.62, .98, .42)) - .07;
    U(max(length(p.xy - vec2(-.68, -.25)) - .74, abs(p.z + .5) - .05), 2)
    U(corner(vec2(length(p.xy - vec2(.5, -.72)) - .17, abs(p.z + .52) - .16)), 3)
    U(corner(vec2(length(p.xy - vec2(1.15, -.72)) - .17, abs(p.z + .52) - .16)), 3)
    vec3 h = p - vec3(0, .86, 0);
    U(max(max(box(h, vec3(1.3, .5, .12)), -box(h + vec3(0, .1, 0), vec3(1.14, .44, .3))), -h.y), 4)
    U(cap(p, vec3(1.45, .85, .2), vec3(2.05, 3.1, .5), .028), 5)
    U(length(p - vec3(2.05, 3.1, .5)) - .075, 5)
  } else if (uItem == 1) {
    for (int i = 0; i < 2; i++) {
      float e = i == 0 ? 1. : -1.;
      vec3 q = p - vec3(e * .82, 0., e * .35);
      q.xz = rot(e * .16) * q.xz;
      if (i == 1) { q.y -= .0; }
      vec3 s = q - vec3(0, .55, .55);
      float shaft = corner(vec2(length(s.xz * vec2(1., .86)) - .5 - .05 * s.y, abs(s.y) - 1.05)) - .05;
      vec3 f = q - vec3(0, -1.02, -.35);
      float foot = (length(f / vec3(.56, .62, 1.25)) - 1.) * .56;
      foot = max(foot, -(q.y + 1.32));
      float b = smin(shaft, foot, .5);
      b = max(b, -corner(vec2(length(s.xz * vec2(1., .86)) - .43, -(s.y - .2))));
      U(b, 6 + i)
      vec3 so = q - vec3(0, -1.42, -.3);
      float w = .56 - .07 * smoothstep(-.2, .5, so.z) ;
      U(corner(vec2(length(vec2(so.x, max(abs(so.z) - .75, 0.))) - w, abs(so.y) - .1)) - .02, 8 + i)
    }
  } else if (uItem == 2) {
    vec3 c = p - vec3(0, -.95, .3);
    d = cyl(c, .56, .85) - .05; m = 1.;
    U(cyl(c - vec3(0, 1.02, 0), .3, .16), 2)
    U(cyl(c - vec3(0, 1.34, 0), .16, .2), 3)
    vec3 h = p - vec3(0, .72, .3);
    float a = clamp((-h.z + .5) / 2.6, 0., 1.), r = .13 + 1.05 * a * a * a + .1 * a;
    U(max(abs(length(h.xy) - r) * .6 - .03, max(-h.z - 2.1, h.z - .5)), 4)
    U(cyl(h.xzy - vec3(0, .62, 0), .3, .16), 3)
    U(box(h - vec3(0, .45, .35), vec3(.09, .3, .35)), 5)
  } else {
    vec3 q = p; q.z += .1;
    float e = (length(q / vec3(1.12, 1.55, .85)) - 1.) * .85;
    d = max(abs(e) - .045, q.z - .05);
    vec3 n = q - vec3(0, -.1, -.86);
    d = smin(d, cone(n, vec3(0, .55, .04), vec3(0, -.18, -.16), .06, .17), .22);
    vec2 mo = (q.xy - vec2(0, -.82)) / vec2(.34, .24);
    if (q.z < 0.) d = max(d, -(length(mo) - 1.) * .24);
    m = 10.;
  }
  return vec2(d, m);
}
float ln(float d, float px) { return smoothstep(px * 1.2, px * .3, abs(d)); }
float detail(vec3 p, vec3 n, float m, float px) {
  float v = 0.;
  if (uItem == 0) {
    if (m < 2.5 && n.z < -.7) {
      float r = length(p.xy - vec2(-.68, -.25));
      if (r < .7) v = ln((fract(r / .115) - .5) * .115, px);
      vec2 w = abs(p.xy - vec2(.83, .24)) - vec2(.6, .24);
      v = max(v, ln(max(w.x, w.y), px));
      if (max(w.x, w.y) < 0.) { v = max(v, ln((fract(p.x / .1) - .5) * .1, px) * step(p.y, .12 + .1 * step(.4, fract(p.x / .5)))); v = max(v, ln(p.x - .95, px * 1.6)); }
    }
  } else if (uItem == 1) {
    if (m < 8.) {
      float k = p.y * 5. + sin(atan(p.z - .2, p.x - (m < 6.5 ? .82 : -.82)) * 1. + m) * .9;
      v = ln((fract(k) - .5) / 5., px) * smoothstep(-1.3, -.9, p.y);
      v = max(v, ln(p.z + p.y * .3 + .25, px) * step(p.y, -.2) * step(.4, fract(p.x * 7.)));
    }
  } else if (uItem == 2) {
    if (m > 3.5 && m < 4.5) v = ln((fract(p.z / .3) - .5) * .3, px) * .8;
    if (m < 1.5 && abs(n.y) < .4) {
      float a = atan(p.x, p.z - .3) * .56;
      v = max(ln(p.y + .35, px), ln(p.y + 1.55, px));
      if (p.y > -1.55 && p.y < -.35) v = max(v, step(.5, fract((a + p.y) * 1.6)) * .55);
    }
  } else {
    float f = chladni(p.xy / vec2(1.2, 1.6), vec2(1. + 2. * uMorph, 5. - 2. * uMorph));
    v = smoothstep(.13, .02, abs(f)) * .9;
    vec2 e = vec2(abs(p.x) - .42, p.y - .32);
    float lid = e.y - .1 + e.x * e.x * 2.;
    if (length(e / vec2(.3, .16)) < 1.35) v = 0.;
    v = max(v, ln(lid, px * 1.5) * step(abs(e.x), .27));
  }
  return v;
}`;

  // Marches the scene once and keeps distance, normal, material and drawn detail.
  // Only runs when something moved: in the dark, nothing does.
  function marchShader(map, defines, far) {
    return HEAD + defines + `
layout(location = 0) out uvec4 outG;
uniform vec2 uRes;
uniform vec2 uShift;
uniform vec3 uCam;
uniform mat3 uRot;
uniform float uFocal;
uniform int uSteps;
uniform float uInk;              // weight of drawn detail
#define FAR ${far.toFixed(1)}
` + COMMON + SDF + map + `
void main() {
  vec2 uv = (gl_FragCoord.xy * 2. - uRes) / uRes.y + uShift;
  vec3 rd = normalize(uRot * vec3(uv, uFocal));
  float t = .1, m = 0., pix = 2. / (uFocal * uRes.y), e = 0.;
  vec3 p = uCam + rd * t, n = vec3(0.), k = vec3(0.);
  // Marching and the four samples for the normal share one loop, so the scene is compiled once instead of three times.
  int found = 0;
  for (int i = 0; i < uSteps + 4; i++) {
    vec2 h = map(p + k * e);
    if (found == 0) {
      m = h.y;
      if (h.x < t * pix * .35 + .0006 || (i >= uSteps - 1 && h.x < t * pix * 6. + .01)) { found = 1; e = max(.0012, t * pix * .4); }
      else { t += h.x * .94; p = uCam + rd * t; if (t > FAR || i >= uSteps - 1) break; continue; }
    } else {
      n += k * h.x;
      if (++found > 4) break;
    }
    int j = found - 1;
    k = .5773 * (2. * vec3((((j + 3) >> 1) & 1), ((j >> 1) & 1), (j & 1)) - 1.);
  }
  if (found == 0) { outG = uvec4(65535u, 0u, 0u, 0u); return; }
  n = normalize(n);
  float px = t * pix / max(abs(dot(n, rd)), .1);
#ifdef LITE
  float v = 0.;
#else
  float v = clamp(detail(p, n, m, px * uInk), 0., 1.);
#endif
  vec2 o = n.xy / (abs(n.x) + abs(n.y) + abs(n.z));
  if (n.z < 0.) o = (1. - abs(o.yx)) * vec2(o.x >= 0. ? 1. : -1., o.y >= 0. ? 1. : -1.);
  outG = uvec4(uint(t / FAR * 65000.), uvec2((o * .5 + .5) * 65535.), (uint(m + .5) << 8) | uint(v * 255.));
}`;
  }

  // Lights the stored surfaces with sound: outlines, chalk detail and loose sand that catches the front as it passes.
  function lightShader(far, rings, bodies) {
    return HEAD + `
#define RINGS ${rings}
#define BODIES ${bodies}
#define FAR ${far.toFixed(1)}
layout(location = 0) out vec4 outC;
uniform highp usampler2D uG;
uniform vec2 uRes;
uniform vec2 uShift;
uniform vec3 uCam;
uniform mat3 uRot;
uniform float uFocal;
uniform float uCalm;
uniform float uLine;
uniform float uGrain;
uniform float uSpeed;
uniform vec4 uRing[RINGS];       // position, age (below 0 is unused)
uniform vec4 uRingC[RINGS];      // colour, radius
uniform vec4 uGlowL;             // Listener: colour, strength
uniform vec4 uGlowB[BODIES];     // bodies: colour, strength
uniform vec4 uPrint[8];          // Listener footprints: x, z, yaw, strength
uniform float uSelf;             // strength of light that needs no ring (specimens, key art)
uniform vec3 uSelfC;
` + COMMON + `
vec3 ray(vec2 f) { return normalize(uRot * vec3((f * 2. - uRes) / uRes.y + uShift, uFocal)); }
vec3 dec(uvec4 g) {
  vec2 o = vec2(g.yz) / 65535. * 2. - 1.;
  vec3 n = vec3(o, 1. - abs(o.x) - abs(o.y));
  if (n.z < 0.) n.xy = (1. - abs(n.yx)) * vec2(n.x >= 0. ? 1. : -1., n.y >= 0. ? 1. : -1.);
  return normalize(n);
}
void main() {
  ivec2 ip = ivec2(gl_FragCoord.xy), hi = ivec2(uRes) - 1;
  uvec4 g = texelFetch(uG, ip, 0);
  float t = float(g.x) / 65000. * FAR;
  if (g.x == 65535u) {
    // Silhouettes against nothing still need their outline
    t = 1e4;
  }
  vec3 rd = ray(gl_FragCoord.xy), p = uCam + rd * t, n = t > 9e3 ? -rd : dec(g);
  int id = int(g.w >> 8);
  float det = float(g.w & 255u) / 255.;
  float pix = 2. / (uFocal * uRes.y);
  // Outlines: a jump in material, in direction, or off the plane this pixel lies on
  float edge = 0.; bool alive = id >= 20; int aid = id;
  float wide = t < 14. ? uLine * 1.6 : uLine;
  for (int i = 0; i < 4; i++) {
    ivec2 o = ivec2(i == 0 ? 1 : i == 1 ? -1 : 0, i == 2 ? 1 : i == 3 ? -1 : 0);
    ivec2 q = clamp(ip + ivec2(vec2(o) * wide), ivec2(0), hi);
    uvec4 h = texelFetch(uG, q, 0);
    if (h.x == 65535u) { if (g.x != 65535u) edge = 1.; continue; }
    int hd = int(h.w >> 8);
    float ht = float(h.x) / 65000. * FAR;
    if (hd >= 20 && ht < t) { alive = true; aid = hd; }
    if (g.x == 65535u) { if (hd >= 20) edge = 1.; continue; }
    vec3 hn = dec(h), hp = uCam + ray(vec2(q) + .5) * ht;
    float e = smoothstep(.12, .4, 1. - dot(n, hn));
    e = max(e, smoothstep(1., 2.6, abs(dot(hp - p, n)) / (t * pix * wide * 1.6 + .05)));
    if (id != hd) e = max(e, .85);
    edge = max(edge, e);
  }
  if (t > 9e3 && !alive) { outC = vec4(0); return; }

  float facing = max(abs(dot(n, rd)), .1);
  // Sand. One grain per cell, cells sized so grains stay about as dense on screen at any distance.
  vec3 an = abs(n);
  vec2 q = an.y > .6 ? p.xz : an.x > .6 ? p.zy : p.xy;
  float s = exp2(floor(log2(t * pix * uGrain / facing)));
  vec2 c = floor(q / s);
  vec3 h = hash23(c + float(id) * 17.);
  float unit = t * pix / facing * max(1., uGrain / 5.);
  float r = length(q - (c + .2 + .6 * h.xy) * s) / unit;
  float sand = smoothstep(1.25, .45, r);
  vec2 c2 = floor(q / s * 1.7 + 31.);
  vec3 h2 = hash23(c2 + float(id) * 5.);
  float dust = smoothstep(.95, .35, length(q + 31. * s / 1.7 - (c2 + .2 + .6 * h2.xy) * s / 1.7) / unit);
  // Edges are chalk, not neon: worn through in places
  float wear = .45 + .55 * smoothstep(.12, .5, noise((p.xz + p.yy * vec2(1.7, .6)) * 2.3 + p.zy * .7)) * (.7 + .3 * hash21(floor(gl_FragCoord.xy * .5)));
  edge *= t > 9e3 ? 1. : wear; det *= wear;

  float drift = .35 + 1.1 * noise(q * .35 + float(id) * 3.);
  vec3 col = vec3(0);
  float far = exp(-max(t - 60., 0.) * .012);
  for (int i = 0; i < RINGS; i++) {
    float age = uRing[i].w;
    if (age < 0.) continue;
    vec3 v = uRing[i].xyz - p;
    float d = length(v), R = uRingC[i].w, front = age * uSpeed, lag = (front - d) / uSpeed;
    float att = 1. - smoothstep(.62, 1., d / R);
    if (att <= 0.) continue;
    float body, crest;
    if (uCalm > .5) { body = sin(clamp(age / 2.6, 0., 1.) * 3.1416) * .7; crest = 0.; }
    else {
      if (lag < 0.) continue;
      body = exp(-lag * 2.7);
      crest = exp(-lag * 30.) + .3 * exp(-lag * 7.) * pow(.5 + .5 * cos((front - d) * 2.4), 6.);
    }
    att /= 1. + d * .016;
    float lam = .25 + .75 * max(dot(n, v / max(d, .01)), 0.);
    float want = (body * .8 + crest) * lam * (.4 + 1.1 * att) * drift;
    float grains = sand * step(h.z, want * 1.25) * (.35 + .65 * h.x) + dust * step(h2.z, want) * .6;
    float e = edge * (body * .95 + crest * 1.1) + det * (body * .36 + crest * .9) + grains * (body * .75 + crest * 1.1) + crest * .1 * lam;
    vec3 tint = uRingC[i].rgb;
    float white = dot(tint, vec3(.33));
    col += mix(tint, vec3(1., .97, .9) * max(white * 1.5, max(tint.r, max(tint.g, tint.b)) * .5), clamp(crest * 1.1 + body * .12, 0., .9)) * e * att * far;
  }
  if (alive) {
    // Bodies are never lit by other people's noise. They are the hole in the picture.
    vec4 g2 = aid >= 30 ? uGlowL : uGlowB[clamp(aid - 20, 0, BODIES - 1)];
    float rim = pow(1. - abs(dot(n, rd)), 2.);
    float top = .5 + .5 * n.y;
    float l = edge * 1.1 + (sand + dust * .7) * step(h.z, .35 + .6 * rim) * .7 + rim * .45 + det * .5 + top * .06;
    if (id == 31) l = edge * 1.2 + det * 1.1 + sand * step(h.z, .25) * .4 + dust * step(h2.z, .3) * .3;
    if (aid != id) l = edge;
    col = g2.rgb * l * g2.w + vec3(1) * edge * max(g2.w - .9, 0.) * .5;
  }
  if (id == 1 && n.y > .7) {
    for (int i = 0; i < 8; i++) {
      if (uPrint[i].w < .01) continue;
      vec2 f = rot(uPrint[i].z) * (p.xz - uPrint[i].xy);
      float d = length(f / vec2(.42, 1.25)) - 1.;
      for (int j = 0; j < 4; j++) d = min(d, length((f - vec2((float(j) - 1.5) * .34, -1.75 + abs(float(j) - 1.5) * .18)) / vec2(.1, .55)) - 1.);
      col += uGlowL.rgb * uPrint[i].w * (smoothstep(.0, -.1, d) * (.25 + sand * .9) + smoothstep(.18, .0, abs(d)) * .6) * far;
    }
  }
  if (uSelf > 0. && t < 9e3) {
    float lam = .3 + .7 * max(dot(n, normalize(vec3(-.5, .7, -.6))), 0.);
    col += uSelfC * uSelf * (edge * .95 + det * .5 + sand * step(h.z, lam * .75) * .5);
  }
  outC = vec4(col, 1.);
}`;
  }

  const BLUR = HEAD + `
out vec4 outC;
uniform sampler2D uT;
uniform vec2 uStep;
uniform vec2 uScale;
void main() {
  vec2 uv = gl_FragCoord.xy * uScale;
  vec3 c = vec3(0); float w = 0.;
  for (int i = -4; i <= 4; i++) { float f = float(i), k = exp(-f * f * .16); c += texture(uT, uv + uStep * f).rgb * k; w += k; }
  outC = vec4(c / w, 1.);
}`;

  const COMPOSE = HEAD + `
out vec4 outC;
uniform sampler2D uL;
uniform sampler2D uB;
uniform vec2 uRes, uOrigin;
uniform vec2 uFill;
uniform float uTime, uKick, uAlpha, uGlow;
` + COMMON + `
void main() {
  vec2 uv = (gl_FragCoord.xy - uOrigin) / uRes;
  // The picture is cut into slits and shaken, exactly like the headlines
  float row = floor(uv.y * 64.);
  uv.x += uKick * (hash21(vec2(row, floor(uTime * 24.))) - .5) * .09 * step(.55, hash21(vec2(row, floor(uTime * 12.) + 7.)));
  uv = clamp(uv, 0., 1.);
  vec3 c = texture(uL, uv * uFill).rgb;
  float sp = .0015 + uKick * .006;
  c.r = max(c.r, texture(uL, clamp(uv + vec2(sp, 0), 0., 1.) * uFill).r * uKick);
  vec3 b = texture(uB, uv).rgb;
  c += b * uGlow;
  c = 1. - exp(-c * 1.35);
  c *= uAlpha;
  outC = vec4(c, 1.);
}`;

  // Seven floors side by side. Only steps light them.
  const FLOOR = HEAD + `
out vec4 outC;
uniform vec2 uRes, uOrigin;
uniform float uScale;        // pixels per stud
uniform float uTime, uTurn;  // uTurn 1: bands run across (phones)
uniform float uBand[8];      // band edges, 0..1
uniform vec4 uStep[14];      // x, y in studs, age, radius
uniform vec4 uStepB[14];     // angle, side, surface, unused
uniform float uCalm;
uniform vec3 uTint;
` + COMMON + `
float ln(float d, float px) { return smoothstep(px * 1.2, px * .2, abs(d)); }
vec3 voro(vec2 x) {
  vec2 n = floor(x), f = fract(x), mg, mr; float md = 8.; vec2 id = vec2(0);
  for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) { vec2 g = vec2(i, j), o = hash23(n + g).xy, r = g + o - f; float d = dot(r, r); if (d < md) { md = d; mr = r; mg = g; id = n + g; } }
  md = 8.;
  for (int j = -2; j <= 2; j++) for (int i = -2; i <= 2; i++) { vec2 g = mg + vec2(i, j), o = hash23(n + g).xy, r = g + o - f; if (dot(mr - r, mr - r) > 1e-5) md = min(md, dot(.5 * (mr + r), normalize(r - mr))); }
  return vec3(md, id);
}
float pattern(int b, vec2 p, float px, float water) {
  if (b == 0) {
    float v = 0.;
    for (int l = 0; l < 3; l++) {
      vec2 q = rot(float(l) * 1.1) * p * (1.9 + float(l) * .35), c = floor(q), f = fract(q) - .5; vec3 h = hash23(c + float(l) * 31.);
      f = rot(h.x * 1.2 - .6 + sin(p.y * .16) ) * (f - (h.yz - .5) * .3); f.x += f.y * f.y * .7;
      v = max(v, ln(f.x * .5, px) * step(abs(f.y), .36) * (.35 + .65 * h.z));
    }
    return v * .85;
  }
  if (b == 1) {
    float w = 3.4, i = floor(p.x / w), x = p.x - i * w, y = p.y + hash11(i) * 40.;
    float L = 17., j = floor(y / L), yy = y - j * L, h = hash21(vec2(i, j));
    float v = max(ln(min(x, w - x), px), ln(min(yy, L - yy), px));
    float g = x + noise(vec2(x * .9 + h * 40., y * .13)) * 1.7 + noise(vec2(h * 9., y * .5)) * .12;
    vec2 kn = vec2(x - w * (.3 + .4 * h), yy - L * h); g += .55 * exp(-dot(kn, kn) * vec2(.8, .1).x);
    v = max(v, ln((fract(g * 2.7) - .5) / 2.7, px) * .5);
    v = max(v, step(length(vec2(min(x, w - x) - .3, min(yy, L - yy) - .35)), .11));
    return v;
  }
  if (b == 2) {
    float s = 4.; vec2 c = floor(p / s), f = p - c * s; vec2 e = min(f, s - f);
    float d = min(e.x, e.y), h = hash21(c), v = max(ln(d - .1, px), ln(d - .28, px) * .5);
    if (h > .8) v = max(v, ln(dot(f - s * .5, normalize(vec2(h - .9, .06))) + sin(f.y * 2.) * .15, px) * step(.28, d) * .9);
    if (mod(c.x + c.y, 2.) < .5) v = max(v, step(.86, hash21(floor(p * 4.))) * .28 * step(.28, d));
    return v;
  }
  if (b == 3) {
    vec2 c = floor(p * 3.2); vec3 h = hash23(c);
    float v = smoothstep(.16 * h.z + .06, .02, length(fract(p * 3.2) - .2 - .6 * h.xy)) * .6;
    vec2 w = p + vec2(noise(p * .7), noise(p * .7 + 9.)) * 2.2; vec3 k = voro(w / 13.);
    v = max(v, ln(k.x * 13., px * 1.4));
    return v;
  }
  if (b == 4) {
    vec2 w = p + vec2(noise(p * .22 + uTime * .12), noise(p * .22 - uTime * .1 + 5.)) * 5.;
    float k = noise(w * .36) + .5 * noise(w * .8 + 3.);
    return ln((fract(k * 5.) - .5) / 5. / .4, px * 1.3) * .6 + water;
  }
  if (b == 5) {
    vec2 q = p / 1.5, c = floor(q), f = fract(q) - .5; float sg = mod(c.x + c.y, 2.) < .5 ? 1. : -1.;
    f = rot(sg * .7854) * f; float d = length(vec2(f.x, max(abs(f.y) - .3, 0.))) - .12;
    float v = ln(d * 1.5, px) + step(d, 0.) * .16;
    vec2 pl = abs(fract(p / vec2(12., 18.)) - .5) * vec2(12., 18.); float e = min(6. - pl.x, 9. - pl.y);
    v = e < .35 ? ln(e - .3, px) : v;
    v = max(v, step(length(vec2(6. - pl.x, 9. - pl.y) - .9), .24));
    return v;
  }
  vec3 k = voro(p / 3.6), k2 = voro(p / 1.35 + 40.);
  float big = ln(k.x * 3.6, px * 1.3), h = hash21(k.yz);
  float v = big + (h > .45 ? ln(k2.x * 1.35, px) * .75 : 0.);
  vec2 dir = vec2(cos(h * 40.), sin(h * 40.));
  v += step(.75, h) * .22 * (.5 + .5 * sin(dot(p, dir) * 9.));
  return v;
}
void main() {
  vec2 fc = gl_FragCoord.xy - uOrigin, uv = fc / uRes;
  if (uv.x < 0. || uv.y < 0. || uv.x > 1. || uv.y > 1.) { outC = vec4(0, 0, 0, 1); return; }
  vec2 p = vec2(fc.x, uRes.y - fc.y) / uScale;
  float px = 1. / uScale, along = uTurn > .5 ? 1. - uv.y : uv.x;
  int b = 6; float seam = 9.;
  for (int i = 0; i < 7; i++) { if (along >= uBand[i] && along < uBand[i + 1]) b = i; }
  for (int i = 1; i < 7; i++) seam = min(seam, abs(along - uBand[i]) * (uTurn > .5 ? uRes.y : uRes.x));
  float E = 0., crest = 0., shoe = 0., water = 0.;
  for (int i = 0; i < 14; i++) {
    vec4 s = uStep[i]; if (s.z < 0.) continue;
    vec2 v = p - s.xy; float d = length(v), f = s.z * 95., lag = (f - d) / 95.;
    float att = 1. - smoothstep(.72, 1., d / s.w);
    if (uCalm > .5) E += att * sin(clamp(s.z / 2., 0., 1.) * 3.14) * .7;
    else if (lag > 0. && att > 0.) {
      E += att * exp(-lag * 3.4) * .95; crest += att * exp(-lag * 26.);
      water += att * exp(-lag * 2.2) * smoothstep(.75, 1., sin((f - d) * 1.5)) * .9;
    }
    // A shoe: sole and heel
    vec2 q = rot(-uStepB[i].x) * v; q.x -= uStepB[i].y * .85;
    float so = length(q * vec2(1.25, .62) - vec2(0, .1)) - .56, he = length(q * vec2(1.35, 1.1) - vec2(0, 1.45)) - .5;
    float k = min(so, he), tread = step(.35, fract(q.y * 2.6));
    shoe = max(shoe, (smoothstep(.05, -.02, k) * (.3 + .7 * tread) + smoothstep(.09, .0, abs(k)) * .8) * exp(-s.z * .9));
  }
  E = min(E, 1.1); crest = min(crest, .9); water = min(water, .8);
  float v = pattern(b, uTurn > .5 ? p.yx : p, px, b == 4 ? water : 0.);
  vec3 c = mix(uTint, vec3(1), clamp(crest, 0., .7)) * (v * (E + crest * 1.2) + crest * .12);
  c += mix(uTint, vec3(1), .5) * shoe;
  c += vec3(.93, .9, .84) * smoothstep(1.2, .3, seam) * .16;
  outC = vec4(1. - exp(-c * 1.3), 1.);
}`;

  // Sand on a plate. Positions live on the GPU and move by transform feedback.
  const SAND_STEP = HEAD + `
in vec4 aState;
out vec4 vState;
uniform vec2 uMode;
uniform float uDt, uDrive, uSeed;
` + COMMON + `
void main() {
  vec2 p = aState.xy;
  float f = chladni(p, uMode), e = .004;
  vec2 g = vec2(chladni(p + vec2(e, 0), uMode) - f, chladni(p + vec2(0, e), uMode) - f) / e;
  float l2 = dot(g, g) + .35;
  // Real sand heaps up beside the still line rather than on it
  float side = fract(aState.w * 4099.) * 2. - 1., heap = side * side * side * .13 + side * .035;
  vec2 pull = -g * (f - heap) / l2;
  vec3 h = hash23(vec2(aState.w * 811.7, uSeed * 97.3 + aState.w));
  float a = 6.2832 * h.x;
  // Grains hop at random where the plate moves and lie still where it does not
  vec2 hop = vec2(cos(a), sin(a)) * sqrt(h.y) * abs(f - heap) * uDrive;
  p += pull * min(uDt * 5.5, .5) + hop * sqrt(uDt) * .22;
  if (abs(p.x) > 1. || abs(p.y) > 1. || h.z > .9993) p = hash23(vec2(uSeed * 31.7, aState.w * 517.)).xy * 2. - 1.;
  float lift = abs(f) * uDrive * h.y;
  vState = vec4(p, mix(aState.z, lift, .35), aState.w);
}`;
  const SAND_DRAW = HEAD + `
in vec4 aState;
uniform mat4 uProj;
uniform float uSize, uLift;
out float vHot; out float vFade;
void main() {
  gl_Position = uProj * vec4(aState.x, aState.z * uLift, aState.y, 1.);
  vHot = clamp(aState.z * 2.2, 0., 1.);
  vFade = .3 + .5 * fract(aState.w * 7919.);
  gl_PointSize = max(1., uSize / gl_Position.w * (.7 + .6 * fract(aState.w * 104.7)));
}`;
  const SAND_FRAG = HEAD + `
in float vHot; in float vFade;
uniform vec3 uTint; uniform float uAlpha;
out vec4 outC;
void main() {
  float r = length(gl_PointCoord - .5);
  float a = smoothstep(.5, .3, r) * vFade * uAlpha;
  outC = vec4(mix(uTint, vec3(1), vHot * .7) * a, a);
}`;
  const NONE_FRAG = HEAD + `out vec4 o; void main() { o = vec4(0); }`;
  const LINE_VERT = HEAD + `
in vec3 aPos; uniform mat4 uProj; void main() { gl_Position = uProj * vec4(aPos, 1.); }`;
  const LINE_FRAG = HEAD + `uniform vec4 uCol; out vec4 o; void main() { o = uCol; }`;

  root.SH = root.SH || {};
  root.SH.glsl = { QUAD, BLUR, COMPOSE, FLOOR, SAND_STEP, SAND_DRAW, SAND_FRAG, NONE_FRAG, LINE_VERT, LINE_FRAG,
    corridor: (bodies) => marchShader(CORRIDOR_MAP, `#define BODIES ${bodies}\n`, 200),
    // The bare building: compiles in a third of the time and stands in until the rest is ready
    quick: (bodies) => marchShader(CORRIDOR_MAP, `#define LITE\n#define BODIES ${bodies}\n`, 200),
    item: () => marchShader(ITEM_MAP, "", 24),
    light: (far, rings, bodies) => lightShader(far, rings, bodies) };
})(typeof window !== "undefined" ? window : globalThis);
