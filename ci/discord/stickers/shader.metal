#include <metal_stdlib>
using namespace metal;
struct U { int scene, w, h, frame; };
constant float PI = 3.14159265;
static uint pcg(thread uint& s) { s = s * 747796405u + 2891336453u; uint w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u; return (w >> 22u) ^ w; }
static float rnd(thread uint& s) { return pcg(s) * (1.0 / 4294967296.0); }
static float hash(float3 p) { p = fract(p * 0.3183099 + .1); p *= 17; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
static float noise(float3 x) { float3 i = floor(x), f = fract(x); f = f*f*(3-2*f);
  return mix(mix(mix(hash(i), hash(i+float3(1,0,0)), f.x), mix(hash(i+float3(0,1,0)), hash(i+float3(1,1,0)), f.x), f.y),
             mix(mix(hash(i+float3(0,0,1)), hash(i+float3(1,0,1)), f.x), mix(hash(i+float3(0,1,1)), hash(i+float3(1,1,1)), f.x), f.y), f.z); }
static float fbm(float3 p) { float a = .5, r = 0; for (int i = 0; i < 4; i++) { r += a * noise(p); p = p * 2.03 + 7.1; a *= .5; } return r; }
static float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * .25; }
static float cap(float3 p, float3 a, float3 b, float r) { float3 q = p - a, d = b - a; return length(q - d * clamp(dot(q, d) / dot(d, d), 0.0, 1.0)) - r; }
static float rbox(float3 p, float3 b, float r) { float3 q = abs(p) - b + r; return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r; }
static float bez(float3 p, float3 A, float3 B, float3 C, float r) { float d = 1e9; float3 a = A; for (int i = 1; i <= 9; i++) { float t = i / 9.0; float3 b = mix(mix(A, B, t), mix(B, C, t), t); d = min(d, cap(p, a, b, r)); a = b; } return d; }
static float cyl(float3 p, float r, float h, float e) { float2 d = float2(length(p.xy) - r + e, abs(p.z) - h + e); return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - e; }
static float ell(float3 p, float3 r) { float k = length(p / r), q = length(p / (r * r)); return k * (k - 1) / q; }
static float3x3 rx(float a) { float c = cos(a), s = sin(a); return float3x3(float3(1,0,0), float3(0,c,s), float3(0,-s,c)); }
static float3x3 ry(float a) { float c = cos(a), s = sin(a); return float3x3(float3(c,0,-s), float3(0,1,0), float3(s,0,c)); }
static float3x3 rz(float a) { float c = cos(a), s = sin(a); return float3x3(float3(c,s,0), float3(-s,c,0), float3(0,0,1)); }
struct Hit { float d; int m; };
static void add(thread Hit& h, float d, int m) { if (d < h.d) { h.d = d; h.m = m; } }
constexpr sampler sam(filter::linear, address::clamp_to_edge);
static float3 words(texture2d<float> t, float2 p) { return t.sample(sam, float2(p.x / 4 + .5, .5 - p.y / 4)).xyz; }
static float slab(float d2, float z, float h, float r) { float2 w = float2(d2 + r, abs(z) - h + r); return min(max(w.x, w.y), 0.0) + length(max(w, 0.0)) - r; }
/// A cartoon glove. The hand points up (+y), the thumb to +x. kind 0 fist, 1 thumb up, 2 round a grip
static float glove(float3 p, int kind) {
  float d = ell(p, float3(.15, .15, .12));
  if (kind == 1) { d = smin(d, cap(p, float3(.02, .08, .02), float3(.0, .33, .03), .062), .05); for (int i = 0; i < 4; i++) d = smin(d, cap(p, float3(-.10, .09 - i * .065, .06), float3(.08, .09 - i * .065, .11), .042), .018); }
  else { for (int i = 0; i < 4; i++) d = smin(d, cap(p, float3(-.105 + i * .07, .10, .03), float3(-.105 + i * .07, .03, .13), .045), .018); d = smin(d, cap(p, float3(.13, -.03, .05), float3(.02, .0, .16), .047), .03); }
  float3 q = p - float3(0, -.15, 0); float cuff = length(float2(length(q.xz) - .085, q.y)) - .042; return min(d, cuff); }
static float3 moved(float3 p, int s) {   // the movement of an animated emoji, a loop of 24 steps
  int how = s / 10000; if (how == 0) return p; float t = float((s / 100) % 100) / 24 * 2 * PI; float3 c = float3(0, .48, 0), q = p - c;
  if (how == 1) q = ry(t) * q;                                                                       // turns round
  if (how == 2) { q.y -= .13 * abs(sin(t)) - .05; float k = 1 + .10 * smoothstep(.35, .0, abs(sin(t))); q = float3(q.x / k, q.y * k, q.z); }  // jumps
  if (how == 3) q = q - float3(.045 * sin(t * 6), .035 * sin(t * 8 + 1), 0);                          // trembles
  if (how == 4) q = rz(.22 * sin(t)) * (q - float3(.07 * sin(t), .05 * abs(cos(t)) - .03, 0));         // dances
  if (how == 5) q = q * (1 + .10 * sin(t) + .05 * sin(2 * t));                                        // beats and breathes
  if (how == 6) q = ry(.42 * sin(t)) * q;                                                             // shakes its head
  if (how == 7) q = rx(.36 * sin(t)) * q;                                                             // nods
  return q + c; }
static float3 place(float3 p, int s) { p = moved(p, s); s %= 100; if (s > 7) return ry(.12) * rx(.05) * (p - float3(0, .48, 0)); s &= 3; float3 q = p - float3(s == 2 ? -.42 : (s == 3 ? -.18 : 0.0), s == 1 ? .52 : (s == 3 ? .50 : .48), 0);
  return (s == 0 ? ry(.16) * rx(.06) : s == 1 ? rz(.10) * ry(-.26) * rx(.05) : s == 2 ? rz(-.06) * ry(.24) : ry(.10) * rx(.10)) * q; }
constant float R = .98, T = .13;
/// Where an eye sits and how large it is: big, close together, half sunk into the disc.
static float4 eyeAt(int s, float k) { return s == 2 ? (k < 0 ? float4(-.36, .31, .02, .35) : float4(.36, .35, .02, .25)) : s == 3 ? float4(k * .37, .27, .06, .365) : k > 0 ? float4(.37, .10, .04, .30) : float4(-.335, .30, .02, .30); }
static Hit faces(float3 p, int s, texture2d<float> tx);
static Hit map(float3 p, int raw, texture2d<float> tx) {
  int s = raw % 100; if (s > 7) return faces(p, raw, tx);
  bool alone = s > 3; s &= 3;
  Hit h = { 1e9, 0 }; float3 q = place(p, raw); float3 m0 = q; if (s == 0) m0.x /= 1 + .10 * smoothstep(.3, -.9, q.y); float body = cyl(m0, R, T, .055);
  if (s == 0) { const float3 dr[7] = { float3(-.93, -.10, .42), float3(-.74, -.55, .30), float3(-.50, -.80, .15), float3(-.05, -.93, .13), float3(.36, -.86, .15), float3(.66, -.65, .42), float3(.93, -.12, .30) };
    for (int i = 0; i < 7; i++) { float3 a = float3(dr[i].x, dr[i].y + .10, .02), b = a - float3(0, dr[i].z, 0); float d = cap(q, a, b, .060); d = smin(d, length(q - b) - .088, .07); body = smin(body, d, .13); } }
  if (s == 2 && body < .3) { float2 c = q.xy; float w = 1e9; const float2 k[10] = { float2(-.30,.98), float2(-.12,.72), float2(-.22,.50), float2(.0,.30), float2(-.06,.16), float2(.98,-.30), float2(.70,-.18), float2(.60,-.34), float2(.40,-.06), float2(.24,-.08) };
    for (int i = 0; i < 9; i++) if (i != 4) { float2 d = k[i+1] - k[i], e = c - k[i]; w = min(w, length(e - d * clamp(dot(e, d) / dot(d, d), 0.0, 1.0)) - .010 * (1.6 - .25 * (i % 5))); }
    float2 z = c - float2(.42, 1.02); float bite = max(max(dot(z, normalize(float2(-.95, -.55))), dot(z, normalize(float2(.75, -.80)))) - .13, -z.y - .5); body = max(body, -min(w, bite)); }
  if (body < 1.6) {
    add(h, body, length(q.xy) < (s == 0 ? .905 : .945) && q.z > T - .02 ? (length(q.xy) < .235 ? 24 : 1) : 2);
    float ring = length(float2(length(q.xy) - .235, q.z - T)) - .014; add(h, ring, 2);
    { float3 n = q - float3(.02, 0, T + .03); n.xy *= 1.22; float2 v = float2(abs(n.y), n.x); float tri = max(dot(v, normalize(float2(.95, .55))) - .065, -v.y - .075); add(h, slab(tri - .025, n.z, .06, .035), 7); }
    if (s != 1) for (int k = -1; k <= 1; k += 2) {
      float4 E = eyeAt(s, k); float3 e = q - E.xyz; float big = E.w, ball = length(e) - big; add(h, ball, 5);
      float lid = abs(ball - .017) - .017;
      if (s == 0) add(h, max(lid, -(e.y - .02)), 6);                                  // shut halfway, dead straight
      if (s == 3) { add(h, max(lid, -(e.y - .20 + k * e.x * .20)), 6); add(h, max(lid, e.y + .235), 25); }   // hanging at the outside, dark below
      if (s == 0) add(h, cap(q - float3(E.x, E.y + .39, T + .03), float3(-.17, 0, 0), float3(.17, 0, 0), .042), 3);
      if (s == 2) add(h, bez(q - float3(k * .36, k < 0 ? .76 : .68, T + .03), float3(-k * .16, .07, 0), float3(k * .03, .10, .01), float3(k * .19, -.03, 0), .040), 3);
      if (s == 3) add(h, bez(q - float3(k * .38, .72, T + .03), float3(-k * .17, .10, 0), float3(0, .05, .01), float3(k * .18, -.05, 0), .040), 3); }
    if (s == 0) add(h, cap(q, float3(-.29, -.40, T + .02), float3(.27, -.50, T + .02), .046), 3);
    if (s == 1) {   // glasses and a smirk
      for (int k = -1; k <= 1; k += 2) { float3 g = q - float3(k * .37, .26, T + .10); float w = .325 - .10 * smoothstep(.05, -.20, g.y); float2 b = abs(float2(g.x, g.y)) - float2(w, .20) + .09; float d2 = length(max(b, 0.0)) + min(max(b.x, b.y), 0.0) - .09;
        add(h, slab(d2, g.z, .035, .02) * .9, 16); add(h, slab(abs(d2) - .026, g.z, .055, .02) * .9, 3); add(h, cap(q, float3(k * .68, .38, T + .10), float3(k * .88, .39, .0), .034), 3); }
      add(h, cap(q, float3(-.10, .37, T + .11), float3(.10, .37, T + .11), .042), 3);
      add(h, bez(q, float3(-.30, -.40, T + .02), float3(.08, -.66, T + .04), float3(.40, -.30, T + .02), .046), 3); add(h, bez(q, float3(.33, -.24, T + .02), float3(.44, -.25, T + .03), float3(.46, -.35, T + .02), .034), 3);
      add(h, bez(q, float3(.16, .60, T + .02), float3(.38, .78, T + .02), float3(.60, .60, T + .02), .042), 3); }
    if (s == 2) {   // far too wide a smile
      float2 m = q.xy - float2(0, -.22); float sh = max(length(m * float2(.86, 1.0)) - .45, m.y); add(h, slab(sh - .02, q.z - T, .03, .02), 8);
      add(h, slab(abs(sh - .02) - .022, q.z - T, .055, .022), 3);
      float tooth = max(max(sh + .02, -m.y - .19), m.y + .015); float gap = abs(fract(m.x / .125 + .5) - .5) * .125; add(h, slab(max(tooth, .007 - (.0625 - gap)), q.z - T - .02, .035, .018), 9);
      add(h, max(ell(q - float3(.0, -.61, T), float3(.2, .13, .07)), sh + .015), 10);
      float3 w = q - float3(.80, .50, T + .06); add(h, smin(length(w) - .075, cap(w, float3(0), float3(-.01, .17, -.01), .012), .10), 22); }
    if (s == 3) { float3 a = float3(-.33, -.40, T + .02); for (int i = 1; i <= 24; i++) { float x = -.33 + i * .0275; float3 b = float3(x, -.40 - .065 * sin((x + .33) * 28.56), T + .02); add(h, cap(q, a, b, .040), 3); a = b; } }
  }
  if (body >= 1.6) add(h, body - .5, 0);
  if (alone) return h;
  if (s == 0) {
    add(h, bez(p, float3(.86, .20, .05), float3(1.25, -.22, .30), float3(1.18, .02, .52), .058), 3); add(h, bez(p, float3(-.90, .20, .05), float3(-1.32, -.02, .1), float3(-1.22, -.36, .3), .058), 3);
    add(h, glove(rz(.1) * (p - float3(-1.22, -.50, .3)) * float3(1, -1, 1), 0), 4);
    float3 m = rz(.10) * (p - float3(1.20, .20, .62)); float cup = cyl(m.xzy, .235, .235, .03); cup = max(cup, -cyl((m - float3(0, .06, 0)).xzy, .195, .235, .02)); add(h, cup, 14); add(h, cyl((m - float3(0, .13, 0)).xzy, .20, .012, .005), 15);
    float3 o = m - float3(.27, .0, 0); add(h, max(length(float2(length(o.xy) - .115, o.z)) - .032, -(length(m.xz) - .215)), 14);
    float g = 1e9; for (int i = 0; i < 4; i++) { float y = .10 - i * .075; g = min(g, bez(m, float3(-.27, y, .04), float3(-.20, y, .30), float3(.06, y - .01, .275), .047)); } g = smin(g, ell(m - float3(-.29, -.02, .0), float3(.10, .17, .12)), .05); add(h, g, 4); }
  if (s == 1) for (int k = -1; k <= 1; k += 2) {   // flexing
    float3 a = float3(k * .90, .34, -.02), e = float3(k * 1.60, .10, .08), w = float3(k * 1.48, .98, .22); float d = cap(p, a, e, .12); d = smin(d, ell(rz(k * .32) * (p - mix(a, e, .52) - float3(0, .17, .03)), float3(.27, .25, .21)), .07); d = smin(d, ell(rz(k * .32) * (p - mix(a, e, .55) + float3(0, .13, .0)), float3(.26, .13, .16)), .06); d = smin(d, length(p - a - float3(-k * .02, .02, 0)) - .21, .08);
    d = smin(d, cap(p, e, w, .085), .08); d = smin(d, ell(p - mix(e, w, .36) - float3(k * .03, 0, .02), float3(.165, .27, .15)), .06);
    float v = bez(p, mix(a, e, .15) + float3(0, .16, .17), mix(a, e, .5) + float3(0, .42, .26), mix(a, e, .85) + float3(0, .14, .18), .013); v = min(v, bez(p, e + float3(-k * .02, .06, .12), mix(e, w, .4) + float3(-k * .05, 0, .25), mix(e, w, .75) + float3(0, 0, .09), .013)); d = smin(d, v, .035); add(h, d, 29);
    add(h, glove(rz(k * -.18) * (p - w - float3(k * -.02, .16, .02)) * float3(-k, 1, 1) / 1.18, 0) * 1.18, 29); }
  if (s == 1 && body < .6) { float an = atan2(q.x, -q.y), st = .098, c = clamp(round(an / st), -13.0, 13.0) * st; float3 o = q - float3(sin(c) * .885, -cos(c) * .885, T + .045); add(h, ell(rz(-c) * o, float3(.058, .042, .042)), 30); float3 g = q - float3(0, -.93, T + .11); add(h, cyl(g, .20, .035, .02), 30); add(h, length(float2(length(g.xy) - .165, g.z - .035)) - .014, 30); float2 v = float2(abs(g.y), g.x); add(h, slab(max(dot(v, normalize(float2(.95, .55))) - .05, -v.y - .055), g.z - .03, .03, .01), 3); }
  if (s == 2) {
    add(h, bez(p, float3(-1.28, .28, .05), float3(-1.62, -.30, .2), float3(-1.56, .22, .42), .058), 3); add(h, glove((p - float3(-1.56, .44, .44)) * float3(-1, 1, 1), 1), 4);
    add(h, bez(p, float3(.42, .16, .10), float3(.72, -.42, .5), float3(1.0, -.26, .45), .058), 3);
    float3 l = ry(-.34) * rx(.10) * (p - float3(1.17, -.10, .30)); add(h, rbox(l, float3(.58, .035, .36), .03), 17); add(h, rbox(l - float3(0, .038, -.03), float3(.50, .008, .20), .006), 20);
    float3 v = rx(-.22) * (l - float3(0, .03, -.36)); float3 c = v - float3(0, .39, 0); add(h, rbox(c, float3(.58, .39, .026), .026), 17); add(h, rbox(c - float3(0, 0, .024), float3(.535, .345, .008), .006), 18);
    add(h, glove(rz(1.57) * rx(-.5) * (p - float3(1.02, -.24, .60)), 0), 4); }
  if (s == 3) { for (int i = 0; i < 3; i++) { float3 c = rz(i == 0 ? .0 : i == 1 ? -.05 : .16) * ry(.5 + i * .9) * (p - float3(-1.66 + (i == 1 ? .05 : i == 2 ? -.02 : 0), -.42 + i * .60, .10)); float d = cyl(c.xzy, .19 - .035 * smoothstep(.20, .29, abs(c.y)), .29, .03); d = max(d, -cyl((c - float3(0, .30, 0)).xzy, .135, .025, .005)); add(h, d * .85, abs(c.y) > .225 ? 17 : 31 + i); } }
  if (s == 3) {
    float3 c = rx(-.42) * (p - float3(-.18, -.50, .66)); float3 m = float3(abs(c.x), c.y, c.z); float d = rbox(c - float3(0, .06, 0), float3(.46, .16, .10), .09); d = smin(d, ell(rz(-.35) * (m - float3(.46, -.08, 0)), float3(.17, .33, .125)), .16); add(h, d, 19);
    add(h, rbox(c - float3(-.36, .08, .10), float3(.105, .034, .035), .016), 3); add(h, rbox(c - float3(-.36, .08, .10), float3(.034, .105, .035), .016), 3);
    float3 b = c - float3(.36, .08, .10); add(h, length(b - float3(0, .085, 0)) - .042, 26); add(h, length(b - float3(.085, 0, 0)) - .042, 27); add(h, length(b - float3(0, -.085, 0)) - .042, 28); add(h, length(b - float3(-.085, 0, 0)) - .042, 23);
    add(h, cap(m, float3(.15, -.04, .08), float3(.15, -.04, .17), .035), 3); add(h, ell(m - float3(.15, -.04, .19), float3(.075, .075, .028)), 3);
    for (int k = -1; k <= 1; k += 2) { float3 g = c - float3(k * .60, -.08, .03); add(h, bez(p, float3(-.18 + k * .92, .26, .05), float3(-.18 + k * 1.28, -.18, .30), float3(-.18 + k * .74, -.50, .62), .058), 3);
      float f = ell(g, float3(.12, .19, .15)); for (int i = 0; i < 4; i++) f = smin(f, bez(g, float3(k * .07, .13 - i * .085, .02), float3(k * .06, .13 - i * .085, .20), float3(-k * .10, .12 - i * .08, .165), .044), .02); add(h, f, 4); }
    float3 k = rz(-.09) * ry(-.22) * (p - float3(1.28, 1.30, .05)); add(h, rbox(k, float3(.60, .32, .16), .09), 20); add(h, rbox(k - float3(0, 0, .15), float3(.52, .24, .02), .015), 21); add(h, cap(float3(abs(k.x), k.y, k.z), float3(.38, -.30, 0), float3(.42, -.40, 0), .045), 3); }
  if (p.y < -.55) { float3 t = words(tx, p.xy); float z = p.z - .55; add(h, slab(t.x, z, .15, .035) * .85, 11); add(h, slab(t.y, z, .13, .03) * .85, 13); add(h, slab(min(t.x, t.y) - .058, z + .12, .13, .04) * .85, 12); }
  else add(h, max(p.y + .55, .02), 0);   // a step towards where the words begin
  return h; }
static float heart(float2 p) { p.x = abs(p.x); p.y += .55; if (p.y + p.x > 1) return length(p - float2(.25, .75)) - .35355; float a = max(p.x + p.y, 0.0) * .5; return sqrt(min(dot(p - float2(0, 1), p - float2(0, 1)), dot(p - a, p - a))) * sign(p.x - p.y); }
struct Face { int l, r; float2 gaze; float big, pupil, lid, tilt; int mouth; float browL, browR, browT; };
static Face faceOf(int x) {
  Face n = { 0, 0, float2(0, 0), .30, .28, 9, 0, 1, .72, .72, .0 };
  switch (x) {
    case 0: break;                                                                                     // happy
    case 1: n.l = n.r = 1; n.mouth = 2; break;                                                         // laughs
    case 2: n.gaze = float2(0, .05); n.big = .32; n.pupil = .34; n.lid = .30; n.tilt = .45; n.mouth = 3; n.browT = -.6; break;   // cries
    case 3: n.pupil = .13; n.lid = .10; n.tilt = -.75; n.mouth = 8; n.browL = n.browR = .60; n.browT = 1.0; break;               // rages
    case 4: n.l = n.r = 4; n.mouth = 1; break;                                                         // loves
    case 5: n.big = .35; n.pupil = .12; n.mouth = 4; n.browL = n.browR = .84; break;                   // is amazed
    case 6: n.gaze = float2(.30, 0); n.lid = .10; n.mouth = 6; n.browL = .56; n.browR = .80; break;    // suspects
    case 7: n.l = n.r = 3; n.mouth = 9; n.browL = 0; break;                                            // is done
    case 8: n.r = 1; n.mouth = 6; n.browL = .78; n.browR = .62; break;                                 // winks
    case 9: n.l = n.r = 2; n.mouth = 10; n.browL = 0; break;                                           // sleeps
    case 10: n.l = n.r = 1; n.mouth = 1; n.browL = 0; break;                                           // parties
    case 11: n.big = .28; n.pupil = .15; n.lid = .08; n.mouth = 7; n.browT = -.7; break;               // feels sick
    case 12: n.gaze = float2(.18, .24); n.mouth = 6; n.browL = .60; n.browR = .82; break;              // thinks
    case 13: n.l = n.r = 2; n.mouth = 6; n.browL = 0; break;                                           // is the king
    case 14: n.big = .25; n.pupil = .30; n.mouth = 11; n.browL = n.browR = .78; break;                 // knows better
    case 22: n.l = n.r = 3; n.mouth = 9; n.browL = 0; break; }
  return n; }
static float2 eyeSpot(float k) { return float2(k * .335, .28); }
static Hit faces(float3 p, int raw, texture2d<float> tx) {
  Hit h = { 1e9, 0 }; int s = raw % 100, x = s - 8; float3 q = place(p, raw);
  if (x > 14 && x < 19) {   // things
    float3 m = ry(-.45) * rx(.22) * (q);
    if (x == 15) { m = m / 2.9; float cup = max(cyl(m.xzy, .25, .235, .03), -cyl((m - float3(0, .06, 0)).xzy, .21, .235, .02)); add(h, cup * 2.9, 14); add(h, cyl((m - float3(0, .13, 0)).xzy, .215, .012, .005) * 2.9, 15); float3 o = m - float3(.27, 0, 0); add(h, max(length(float2(length(o.xy) - .115, o.z)) - .032, -(length(m.xz) - .23)) * 2.9, 14); float3 v = rx(0) * (m - float3(-.02, -.02, .245)); add(h, slab(max(dot(float2(abs(v.y), v.x), normalize(float2(.95, .55))) - .045, -v.x - .055), v.z, .012, .004) * 2.6, 3); }
    if (x == 16) { m = ry(.45) * rz(.12) * m / 2.7; float d = max(cyl(m.xzy, .22 - .04 * smoothstep(.24, .35, abs(m.y)), .35, .03), -cyl((m - float3(0, .36, 0)).xzy, .155, .025, .005)); add(h, d * 2.2, abs(m.y) > .285 ? 17 : 45); }
    if (x == 17) { float3 c = rx(-.18) * ry(.35) * q / 1.42; float3 m2 = float3(abs(c.x), c.y, c.z); float d = rbox(c - float3(0, .06, 0), float3(.46, .18, .10), .09); d = smin(d, ell(rz(-.35) * (m2 - float3(.46, -.10, 0)), float3(.18, .35, .125)), .16); add(h, d * 1.42, 19);
      add(h, rbox(c - float3(-.36, .08, .155), float3(.115, .036, .05), .016) * 1.42, 3); add(h, rbox(c - float3(-.36, .08, .155), float3(.036, .115, .05), .016) * 1.42, 3); float3 b = c - float3(.36, .08, .10); add(h, (length(b - float3(0, .09, 0)) - .046) * 1.42, 26); add(h, (length(b - float3(.09, 0, 0)) - .046) * 1.42, 27); add(h, (length(b - float3(0, -.09, 0)) - .046) * 1.42, 28); add(h, (length(b - float3(-.09, 0, 0)) - .046) * 1.42, 23); add(h, ell(m2 - float3(.15, -.06, .13), float3(.08, .08, .06)) * 1.42, 3); }
    if (x == 18) { float3 c = ry(-.05) * q; add(h, rbox(c, float3(.66, .92, .11), .04), 46); add(h, rbox(c - float3(.05, 0, .10), float3(.56, .84, .02), .01), 47); add(h, cyl(c - float3(.05, .08, .125), .40, .012, .01), 1); float2 v = float2(abs(c.y - .08), c.x - .07); add(h, slab(max(dot(v, normalize(float2(.95, .55))) - .09, -v.y - .10), c.z - .14, .03, .012), 3); }
    return h; }
  Face f = faceOf(x); float body = cyl(q, R, T, .055);
  if (body < 2.2) {
    add(h, body, length(q.xy) < .945 && q.z > T - .02 ? (length(q.xy) < .235 ? 24 : 1) : 2); add(h, length(float2(length(q.xy) - .235, q.z - T)) - .014, 2);
    { float3 n = q - float3(.02, 0, T + .03); n.xy *= 1.22; float2 v = float2(abs(n.y), n.x); add(h, slab(max(dot(v, normalize(float2(.95, .55))) - .065, -v.y - .075) - .025, n.z, .06, .035) * .8, 7); }
    for (int k = -1; k <= 1; k += 2) {
      int kind = k < 0 ? f.l : f.r; float3 e = q - float3(eyeSpot(k), .02), g = e - float3(0, 0, T); 
      if (kind == 0) { float ball = max(length(e) - f.big, -q.z); add(h, ball, 40); if (f.lid < 5) add(h, max(max(abs(length(e) - f.big - .017) - .017, -q.z), -(e.y - f.lid * f.big * 2 + k * e.x * f.tilt)), 6); }
      if (kind == 1) add(h, bez(g, float3(-.21, -.08, 0), float3(0, .26, .03), float3(.21, -.08, 0), .056), 3);
      if (kind == 2) { add(h, bez(g, float3(-.21, .05, 0), float3(0, -.20, .03), float3(.21, .05, 0), .052), 3); add(h, cap(g, float3(k * .20, .04, 0), float3(k * .29, .0, 0), .034), 3); }
      if (kind == 3) { add(h, cap(g, float3(-.15, -.15, .02), float3(.15, .15, .02), .055), 3); add(h, cap(g, float3(-.15, .15, .02), float3(.15, -.15, .02), .055), 3); }
      if (kind == 4) add(h, slab(heart(g.xy / .52) * .52 + .03, g.z - .06, .10, .07) * .8, 41);
      if (f.browL > .1 && kind != 1) { float y = k < 0 ? f.browL : f.browR; add(h, bez(q - float3(k * .36, y, T + .03), float3(-k * .17, -f.browT * .13, 0), float3(0, .06, .01), float3(k * .17, f.browT * .13, 0), .042), 3); } }
    float3 o = q - float3(0, 0, T); float2 m = q.xy; int M = f.mouth;
    if (M == 1 || M == 2) { m -= float2(0, -.24); float w = M == 2 ? 1.0 : 1.22; float sh = max(length(m * float2(.86, 1.0) * w) / w - .45 / w, m.y); add(h, slab(sh - .02, o.z, .03, .02), 8); add(h, slab(abs(sh - .02) - .022, o.z, .055, .022), 3); add(h, max(ell(q - float3(0, M == 2 ? -.63 : -.56, T), float3(.2, .13, .07)), sh + .015), 10); if (M == 2) add(h, slab(max(max(sh + .02, -m.y - .14), m.y + .015), o.z - .02, .035, .018), 9); }
    if (M == 3) add(h, bez(o, float3(-.27, -.56, .02), float3(0, -.26, .03), float3(.27, -.56, .02), .046), 3);
    if (M == 4) { float d = length((m - float2(0, -.52)) * float2(1.2, 1)) - .20; add(h, slab(d * .8, o.z, .03, .02), 8); add(h, slab((abs(d) - .025) * .8, o.z, .06, .022), 3); }
    if (M == 6) { add(h, bez(o, float3(-.26, -.46, .02), float3(.08, -.60, .03), float3(.34, -.36, .02), .046), 3); add(h, bez(o, float3(.28, -.31, .02), float3(.38, -.32, .03), float3(.39, -.40, .02), .034), 3); }
    if (M == 7) { float3 a = float3(-.30, -.46, .02); for (int i = 1; i <= 18; i++) { float u = -.30 + i * .0333; float3 b = float3(u, -.46 - .055 * sin((u + .30) * 26.0), .02); add(h, cap(o, a, b, .042), 3); a = b; } }
    if (M == 8) { float2 b = abs(m - float2(0, -.47)) - float2(.32, .125) + .06; float d = length(max(b, 0.0)) + min(max(b.x, b.y), 0.0) - .06; add(h, slab(abs(d) - .024, o.z, .06, .02), 3); float gx = abs(fract((m.x) / .13 + .5) - .5) * .13, gy = abs(m.y + .47); add(h, slab(max(d, max(.008 - (.065 - gx), .008 - gy)), o.z, .045, .015), 9); add(h, slab(d, o.z, .02, .01), 3); }
    if (M == 9) { add(h, bez(o, float3(-.28, -.46, .02), float3(0, -.36, .03), float3(.28, -.46, .02), .046), 3); add(h, slab(max(length(float2(m.x - .12, max(-m.y - .60, 0.0))) - .10, m.y + .43), o.z - .03, .05, .035), 10); add(h, cap(o, float3(.12, -.46, .085), float3(.12, -.60, .085), .010), 8); }
    if (M == 10) { float d = length(m - float2(.04, -.45)) - .085; add(h, slab(d, o.z, .03, .02), 8); add(h, slab(abs(d) - .022, o.z, .055, .022), 3); }
    if (M == 11) { add(h, bez(o, float3(-.30, -.38, .02), float3(0, -.56, .03), float3(.30, -.38, .02), .046), 3); for (int k = -1; k <= 1; k += 2) add(h, rbox(o - float3(k * .072, -.57, .03), float3(.066, .095, .035), .025), 9); }
    // what comes on top
    if (x == 1) for (int k = -1; k <= 1; k += 2) { float3 w = o - float3(k * .66, .02, .07); add(h, smin(length(w) - .095, cap(w, float3(0), float3(-k * .10, .19, 0), .012), .12), 22); }
    if (x == 2) for (int k = -1; k <= 1; k += 2) { float3 w = o - float3(k * .36, 0, .10); add(h, smin(cap(w, float3(0, .06, .02), float3(k * .05, -.62, -.04), .062 + .012 * sin(w.y * 26 + float(raw / 100 % 100) / 24 * 4 * PI)), length(w - float3(k * .05, -.70, -.03)) - .10, .06) * .8, 22); }
    if (x == 9) for (int i = 0; i < 3; i++) { float z = .17 - i * .045; float3 g = (q - float3(.56 + i * .13, .56 + i * .20, .22)); add(h, min(min(cap(g, float3(-z, z, 0) * .6, float3(z, z, 0) * .6, .030 - i * .004), cap(g, float3(-z, -z, 0) * .6, float3(z, -z, 0) * .6, .030 - i * .004)), cap(g, float3(z, z, 0) * .6, float3(-z, -z, 0) * .6, .030 - i * .004)), 23); }
    if (x == 10) { float3 g = rz(-.30) * (q - float3(.28, .98, .03)); float c = max(dot(float2(length(g.xz), g.y), normalize(float2(1, .42))) - .20, -g.y - .16); add(h, c * .9, 42); add(h, length(g - float3(0, .50, 0)) - .085, 26); for (int i = 0; i < 9; i++) { float a = i * 2.4 + .5; float3 z = q - float3(1.02 * cos(a) * (.82 + .1 * (i % 3)), .95 * sin(a) * (.80 + .1 * (i % 2)), .22); add(h, rbox(rz(a) * rx(a * 2) * z, float3(.045, .028, .010), .006), 26 + i % 3); } }
    if (x == 12) { add(h, glove(rz(.55) * (p - float3(.20, -.40, .36)) * float3(-1, 1, 1) / 1.35, 1) * 1.2, 4); }
    if (x == 13) { float3 g = rx(-.12) * (q - float3(0, .90, .02)); float a = atan2(g.x, g.z), top = .13 + .19 * abs(fract(a * 5 / (2 * PI)) - .5) * 2; float ring = max(abs(length(g.xz) - .40) - .028, max(-g.y - .10, (g.y - top) * .62)); add(h, ring * .8, 30); for (int i = 0; i < 5; i++) { float b = (i + .0) * 2 * PI / 5; add(h, length(g - float3(sin(b) * .40, .34, cos(b) * .40)) - .055, 30); add(h, length(g - float3(sin(b + .63) * .425, .0, cos(b + .63) * .425)) - .048, i % 2 ? 23 : 41); } }
    if (x == 14) { for (int k = -1; k <= 1; k += 2) { float3 g = q - float3(eyeSpot(k), T + .20); add(h, length(float2(length(g.xy) - .30, g.z)) - .042, 3); } add(h, cap(q, float3(-.05, .32, T + .20), float3(.05, .32, T + .20), .038), 3); } }
  if (s == 30) {   // the fifth sticker: shaders are still being compiled
    float3 c = p - float3(0, -.72, .40); add(h, rbox(c, float3(1.62, .145, .10), .10), 3); add(h, rbox(c - float3(0, 0, .06), float3(1.55, .085, .06), .05), 4); add(h, rbox(c - float3(-1.42, 0, .09), float3(.12, .075, .06), .05), 48);
    float3 w = p - float3(1.42, .62, .25); add(h, cap(w, float3(0, .1, 0), float3(0, 2, 0), .012), 4); add(h, smin(ell(w, float3(.19, .16, .15)), length(w - float3(0, -.15, .06)) - .105, .05), 3);
    for (int k = -1; k <= 1; k += 2) { add(h, length(w - float3(k * .045, -.14, .155)) - .030, 9); for (int i = 0; i < 4; i++) { float y = .10 - i * .085; add(h, cap(w, float3(k * .12, y * .6, 0), float3(k * .33, y + .10, .06), .024), 3); add(h, cap(w, float3(k * .33, y + .10, .06), float3(k * .43, y - .13, .10), .020), 3); }
      add(h, bez(p, float3(k * .90, .30, .02), float3(k * 1.24, .14, .2), float3(k * 1.12, -.36, .34), .058), 3); add(h, glove((p - float3(k * 1.12, -.54, .42)) * float3(k, -1, 1), 0), 4); }
    // cobwebs between his head and the frame
    float2 a = float2(-.62, 1.20); for (int i = 0; i < 5; i++) { float g = 2.0 + i * .42; float2 d = float2(cos(g), sin(g)); add(h, cap(p, float3(a, .1), float3(a + d * 1.0, .05), .009), 4); if (i < 4) for (int j = 1; j < 4; j++) { float2 d2 = float2(cos(g + .42), sin(g + .42)); add(h, bez(p, float3(a + d * .28 * j, .08), float3(a + (d + d2) * .125 * j, .08), float3(a + d2 * .28 * j, .08), .008), 4); } }
    if (p.y < -.85) { float3 t = words(tx, p.xy); float z = p.z - .55; add(h, slab(t.x, z, .15, .035) * .85, 11); add(h, slab(t.y, z, .13, .03) * .85, 13); add(h, slab(min(t.x, t.y) - .058, z + .12, .13, .04) * .85, 12); } else add(h, max(p.y + .85, .02), 0);
    return h; }
  if (body > .5) add(h, body - .45, 0);
  return h; }
static float3 normal(float3 p, int s, texture2d<float> tx) { float2 e = float2(.0012, -.0012); return normalize(e.xyy * map(p + e.xyy, s, tx).d + e.yyx * map(p + e.yyx, s, tx).d + e.yxy * map(p + e.yxy, s, tx).d + e.xxx * map(p + e.xxx, s, tx).d); }
static float box2(float2 a, float2 c, float2 b, float s) { float2 d = abs(a - c) - b; return smoothstep(s, -s, max(d.x, d.y)); }
static float3 env(float3 d) {   // a photo studio
  float2 a = float2(atan2(d.x, d.z), asin(clamp(d.y, -1.0, 1.0))); float3 c = mix(float3(.20, .20, .25), float3(.50, .54, .64), smoothstep(-.8, 1.0, d.y));
  c += float3(9.5, 9.0, 8.4) * box2(a, float2(-.95, .72), float2(.42, .30), .05); c += float3(4.2, 5.0, 7.0) * box2(a, float2(1.25, .35), float2(.16, .60), .05);
  c += float3(6.5, 6.5, 6.8) * box2(a, float2(.25, 1.22), float2(.7, .12), .04); c += float3(1.5, 1.35, 1.2) * box2(a, float2(.35, -.25), float2(.5, .22), .15);
  c += float3(7, 4.4, 5.2) * box2(a, float2(-2.5, .3), float2(.25, .7), .1); c += float3(4.0, 5.4, 7.5) * box2(a, float2(2.5, .3), float2(.25, .7), .1); return c; }
static float3 spectrum(float l) { return max(float3(1.9 * exp(-pow((l - .615) / .045, 2)) + .5 * exp(-pow((l - .44) / .022, 2)), 2.2 * exp(-pow((l - .54) / .042, 2)), 2.5 * exp(-pow((l - .455) / .034, 2))), 0.0) * 1.35; }
/// How dense the fire is here and how hot.
static float2 fire(float3 p, int s) {
  float best = 0, hot = 0;
  int n = s == 0 ? 7 : 5;
  for (int i = 0; i < n; i++) {
    float3 b; float H, W;
    if (s == 0) { float x = (i - 3) * .47; b = float3(x, -.92, -.42 - .08 * (i % 2)); H = 2.72 - .30 * abs(float(i - 3)) + (i % 2) * .30; W = .46; }
    else if (i > 2) { b = float3(-.62 + (i - 3) * .34, 1.22 + (i - 3) * .10, -.10); H = .85 - (i - 3) * .18; W = .20; }
    else { b = float3(.80 + i * .36, -.02 + (i == 1 ? .1 : 0.), .12 - .10 * i); H = i == 1 ? 1.65 : 1.15; W = .26; }
    float3 q = p - b; float y = q.y / H; if (y < -.05 || y > 1.15) continue;
    float3 np = float3(q.x * 2.4, q.y * 1.5 - 3.1 * i, q.z * 2.4 + i * 9.0); q.x += (fbm(np) - .47) * 1.15 * y; q.z += (fbm(np + 31.0) - .47) * .8 * y;
    float w = W * pow(max(1 - y, 0.0), .75) * (1.05 + .3 * smoothstep(0.0, .22, y)) * smoothstep(-.05, .08, y); float r = length(q.xz) / max(w, .001);
    float d = smoothstep(1.0, .25, r + (fbm(np * 2.6 + 5.0) - .45) * 1.0); if (d > best) { best = d; } hot = max(hot, d * (1.15 - y * .75)); }
  return float2(best, hot); }
static bool slabs(float3 o, float3 d, float3 a, float3 b, thread float& t0, thread float& t1) { float3 x = (a - o) / d, y = (b - o) / d, l = min(x, y), h = max(x, y); t0 = max(max(l.x, l.y), max(l.z, 0.0)); t1 = min(h.x, min(h.y, h.z)); return t1 > t0; }
struct Mat { float3 c; float rough; float metal; float3 glow; float coat; };
static Mat look(int m, float3 p, int raw, texture2d<float> tx) {
  int s = raw % 100; bool own = s > 7; int x = s - 8; if (!own) s &= 3; else s = 1;
  Mat a = { float3(.8), .3, 0, float3(0), 1 }; float3 q = place(p, raw);
  switch (m) {
    case 1: a.c = own && x == 3 ? float3(1.0, .42, .36) : own && x == 11 ? float3(.62, .95, .50) : float3(.93, .94, .97); a.rough = .05; a.metal = 1; break;
    case 2: a.c = float3(.80, .84, .93); a.rough = .08; a.metal = .55; break;
    case 24: a.c = float3(.88, .89, .93); a.rough = .2; a.metal = .75; break;
    case 3: a.c = float3(.016, .016, .02); a.rough = .22; break;
    case 7: a.c = float3(.012, .012, .016); a.rough = .06; break;
    case 4: a.c = float3(.90, .89, .87); a.rough = .5; a.coat = .5; break;
    case 5: { float k = q.x < 0 ? -1 : 1; float4 E = eyeAt(s, k); float3 e = (q - E.xyz) / E.w; float2 g = s == 0 ? float2(-k * .06, -.16) : s == 2 ? (k < 0 ? float2(-.10, .10) : float2(.14, -.16)) : float2(-k * .16, -.10);
      float r = length(e.xy - g), an = atan2(e.y - g.y, e.x - g.x), iris = s == 2 ? .30 : s == 3 ? .33 : .47, pup = s == 2 ? .13 : s == 3 ? .11 : .27; a.c = float3(.95, .945, .93); a.rough = .03;
      if (s == 3) { float v = abs(fract(an * 9 / (2 * PI) + (noise(float3(e.xy * 6, k * 3.0)) - .5) * .8) - .5); a.c = mix(a.c, float3(.82, .07, .06), smoothstep(.07, .02, v) * smoothstep(.50, .74, r)); a.c = mix(a.c, float3(.96, .62, .58), .45 * smoothstep(.55, 1.0, r)); }
      if (r < iris) { a.c = (s == 0 ? float3(.26, .15, .07) : s == 2 ? float3(.06, .32, .62) : float3(.12, .40, .34)) * (.75 + .5 * noise(float3(an * 9, r * 14, 1))); if (r > iris - .05) a.c *= .2; }
      if (r < pup) a.c = float3(.004); if (length(e.xy - g - float2(-.11, .13)) < (s == 2 ? .045 : .075)) a.glow = float3(1.3); break; }
    case 6: a.c = float3(.30, .27, .50); a.rough = .30; break;
    case 25: a.c = float3(.30, .15, .42); a.rough = .4; break;
    case 8: a.c = float3(.12, .008, .015); a.rough = .3; break;
    case 9: a.c = float3(.93, .91, .84); a.rough = .06; break;
    case 10: a.c = float3(.80, .16, .20); a.rough = .12; break;
    case 11: a.c = raw % 100 == 30 ? float3(.90, .90, .92) : s == 0 ? float3(.95, .12, .02) : s == 1 ? float3(.90, .90, .92) : s == 2 ? float3(.90, .90, .92) : float3(.98, .62, .03); a.rough = .13; break;
    case 13: a.c = raw % 100 == 30 ? float3(.04, .55, .98) : s == 0 ? float3(.98, .66, .05) : s == 1 ? float3(.92, .05, .16) : s == 2 ? float3(.04, .28, .95) : float3(.42, .16, .92); a.rough = .13; break;
    case 12: a.c = float3(.012, .012, .02); a.rough = .18; break;
    case 14: a.c = float3(.90, .88, .84); a.rough = .05; break;
    case 15: a.c = float3(.05, .018, .006); a.rough = .02; break;
    case 16: a.c = float3(.05, .05, .07); a.rough = .01; a.metal = 1; a.c = float3(.10, .10, .13); break;
    case 17: a.c = float3(.62, .63, .66); a.rough = .24; a.metal = 1; break;
    case 18: { a.c = float3(.01); a.rough = .05; float3 l = ry(-.34) * rx(.10) * (p - float3(1.17, -.10, .30)); float3 v = rx(-.22) * (l - float3(0, .03, -.36)) - float3(0, .39, 0); a.glow = float3(.02, .16, .85) * 1.25;
      float2 f = v.xy - float2(-.27, .10); if ((abs(f.x) < .025 && min(abs(f.y - .07), abs(f.y + .07)) < .025) || abs(length(f - float2(.24, 0)) - .13) < .02 && f.x < .18) a.glow = float3(2.2);
      for (int i = 0; i < 3; i++) if (abs(v.y + .10 + i * .075) < .014 && v.x > -.33 && v.x < .28 - i * .13) a.glow = float3(1.6); break; }
    case 19: a.c = float3(.30, .10, .78); a.rough = .16; break;
    case 20: a.c = float3(.03, .03, .04); a.rough = .25; break;
    case 21: { a.c = float3(.02, .004, .004); a.rough = .05; float3 k = rz(-.09) * ry(-.22) * (p - float3(1.28, 1.30, .05)); float t = words(tx, float2(k.x, k.y - 1.0)).z; if (t < 0) a.glow = float3(7, .35, .12); else a.glow = float3(.5, .015, .008) * exp(-t * 22); break; }
    case 22: a.c = float3(.35, .68, .95); a.rough = .01; break;
    case 29: a.c = float3(.74, .40, .26) * (.88 + .24 * fbm(p * 9)); a.rough = .38; a.coat = .8; break;
    case 30: a.c = float3(1.0, .68, .22); a.rough = .14; a.metal = 1; break;
    case 31: case 32: case 33: { int i = m - 31; float3 c = rz(i == 0 ? .0 : i == 1 ? -.05 : .16) * ry(.5 + i * .9) * (p - float3(-1.66 + (i == 1 ? .05 : i == 2 ? -.02 : 0), -.42 + i * .60, .10)); float an = atan2(c.x, c.z); an = fract(an / 1.5708) * 1.5708 - .7854; float2 u = float2(an * .19, c.y);
      a.c = float3(.02, .02, .025); a.metal = .4; a.rough = .2; float bolt = min(max(abs(u.x + .30 * u.y - .035) - .035, abs(u.y - .075) - .085), max(abs(u.x + .30 * u.y + .035) - .035, abs(u.y + .075) - .085)); if (bolt < 0 || abs(abs(c.y) - .205) < .012) { a.c = i == 0 ? float3(.25, .95, .08) : i == 1 ? float3(.98, .12, .30) : float3(.08, .60, 1.0); a.metal = 0; } break; }
    case 40: { Face f = faceOf(x); float k = q.x < 0 ? -1 : 1; float3 e = (q - float3(eyeSpot(k), .02)) / f.big; float2 g = f.gaze + float2(-k * .08, 0); float r = length(e.xy - g), an = atan2(e.y - g.y, e.x - g.x), iris = f.pupil < .2 ? .30 : .50; a.c = float3(.95, .945, .93); a.rough = .03;
      if (x == 3) a.c = mix(a.c, float3(1, .55, .5), .5 * smoothstep(.4, 1.0, r));
      if (r < iris) { a.c = (x == 11 ? float3(.35, .45, .10) : x == 3 ? float3(.45, .05, .03) : x == 2 ? float3(.10, .35, .75) : float3(.20, .42, .62)) * (.75 + .5 * noise(float3(an * 9, r * 14, 1))); if (r > iris - .05) a.c *= .2; }
      if (r < f.pupil) a.c = float3(.004); if (length(e.xy - g - float2(-.13, .15)) < .085 || (x == 2 && length(e.xy - g - float2(.13, -.12)) < .06)) a.glow = float3(1.3); break; }
    case 41: a.c = float3(.95, .03, .10); a.rough = .08; break;
    case 42: { float3 g = rz(-.30) * (q - float3(.28, .98, .03)); a.c = fract(g.y * 5 + atan2(g.x, g.z) * .5) < .5 ? float3(.98, .20, .45) : float3(.98, .92, .85); a.rough = .3; break; }
    case 45: { float3 c = ry(.45) * rz(.12) * ry(-.45) * rx(.22) * q / 2.7; float2 u = float2(atan2(c.x, c.z) * .22, c.y); a.c = float3(.02, .02, .025); a.metal = .3; a.rough = .2; float bolt = min(max(abs(u.x - .30 * u.y + .028) - .052, abs(u.y - .085) - .115), max(abs(u.x - .30 * u.y - .028) - .052 * clamp((u.y + .21) / .16, 0.0, 1.0), abs(u.y + .085) - .115)); if (bolt < 0 || abs(abs(c.y) - .265) < .014) { a.c = float3(.25, .95, .08); a.metal = 0; } break; }
    case 46: a.c = float3(.22, .10, .60); a.rough = .15; break;
    case 47: a.c = mix(float3(.98, .30, .42), float3(.30, .20, .95), smoothstep(-.8, .8, q.y + .3 * q.x)); a.rough = .2; break;
    case 48: a.c = float3(.04, .28, .95); a.rough = .1; break;
    case 23: a.c = float3(.05, .30, .95); a.rough = .1; break; case 26: a.c = float3(.98, .72, .04); a.rough = .1; break; case 27: a.c = float3(.95, .08, .10); a.rough = .1; break; case 28: a.c = float3(.08, .72, .22); a.rough = .1; break; }
  return a; }
static float3 cosine(float3 n, thread uint& r) { float z = rnd(r) * 2 - 1, a = rnd(r) * 2 * PI, k = sqrt(1 - z * z); return normalize(n + float3(k * cos(a), k * sin(a), z) * .999); }
static float3 lobe(float3 d, float rough, thread uint& r) { float a = rough * rough, u = rnd(r), f = rnd(r) * 2 * PI; float c = pow(u, a / max(2 - a, .001) * 1.0 + a * .5); float s = sqrt(max(0.0, 1 - c * c)); float3 t = normalize(abs(d.y) < .9 ? cross(d, float3(0,1,0)) : cross(d, float3(1,0,0))), b = cross(d, t); return normalize(d * c + (t * cos(f) + b * sin(f)) * s); }
kernel void trace(constant U& u [[buffer(0)]], texture2d<float> tx [[texture(0)]], texture2d<float, access::read_write> acc [[texture(1)]], uint2 id [[thread_position_in_grid]]) {
  if (int(id.x) >= u.w || int(id.y) >= u.h) return; uint r = id.x * 1973u + id.y * 9277u + u.frame * 26699u + 1u; pcg(r); pcg(r); int s = u.scene % 100, raw = u.scene;
  float2 j = float2(rnd(r), rnd(r)); float2 v = ((float2(id) + j) / float2(u.w, u.h) * 2 - 1) * float2(1, -1);
  float3 o = float3(0, .35, 12), tgt = s < 4 || s == 30 ? float3(v * 2.0, 0.0) : float3(v * (s == 18 ? 1.42 : s == 21 ? 1.34 : raw > 9999 ? 1.30 : s == 17 || s == 20 || s == 23 || s == 24 ? 1.22 : 1.09), 0) - place(float3(0), s) * 0 + float3(s == 6 ? -.42 : s == 7 ? -.18 : 0.0, s == 5 ? .52 : s == 7 ? .50 : s == 21 ? .66 : s == 18 ? .68 : .48, 0); float3 d = normalize(tgt - o); float3 thr = 1, L = 0; float alpha = 0; bool seen = false;
  bool burns = s == 0 || s == 2; float3 fa = s == 0 ? float3(-1.95, -1.05, -.95) : float3(-1.1, -.15, -.5), fb = s == 0 ? float3(1.95, 2.0, .10) : float3(1.95, 1.99, .6);
  for (int b = 0; b < 6; b++) {
    float t = b == 0 ? 8.5 : .004, far = b == 0 ? 15.0 : 7.0; Hit h = { 1, 0 }; bool hit = false;
    for (int i = 0; i < 130 && t < far; i++) { h = map(o + d * t, raw, tx); if (h.d < .0008) { hit = h.m != 0; if (hit) break; t += .02; continue; } t += h.d * .92; }
    if (burns) { float t0, t1; if (slabs(o, d, fa, fb, t0, t1)) { t1 = min(t1, hit ? t : far); if (t1 > t0) { int N = b == 0 ? 44 : 14; float dt = (t1 - t0) / N, x = t0 + dt * rnd(r);
        for (int i = 0; i < N; i++, x += dt) { float2 f = fire(o + d * x, s); if (f.x < .01) continue; float k = exp(-f.x * dt * 11.0); float3 c = mix(float3(1.0, .05, .004), float3(2.3, .42, .02), smoothstep(.10, .50, f.y)); c = mix(c, float3(3.6, 1.75, .22), smoothstep(.62, 1.08, f.y)); L += thr * (1 - k) * c * (b == 0 ? 1.0 : 1.5); if (!seen) alpha += (1 - alpha) * (1 - k); thr *= k; } } } }
    if (!hit) { if (b > 0) L += min(thr * env(d), 14.0); break; }
    if (!seen) { alpha = 1; seen = true; }
    float3 p = o + d * t, n = normal(p, raw, tx); if (dot(n, d) > 0) n = -n; Mat a = look(h.m, p, raw, tx); L += thr * a.glow; float3 V = -d; float c = saturate(dot(n, V));
    if (h.m == 1) {   // the grooves of a real disc: each colour leaves at its own angle
      float3 q = place(p, raw); float3x3 back = transpose(s > 7 ? ry(.12) * rx(.05) : (s & 3) == 0 ? ry(.16) * rx(.06) : (s & 3) == 1 ? rz(.10) * ry(-.26) * rx(.05) : (s & 3) == 2 ? rz(-.06) * ry(.24) : ry(.10) * rx(.10)); float3 rad = normalize(back * float3(normalize(q.xy), 0)); float pick = rnd(r);
      { float3 tan = cross(n, rad); const float3 lamp[3] = { normalize(float3(-.75, .85, .75)), normalize(float3(.95, .25, .55)), normalize(float3(.15, -.75, .8)) }; const float pw[3] = { 2.3, 1.7, 1.2 };
        for (int i = 0; i < 3; i++) { float3 hv = lamp[i] + V; float across = dot(hv, tan), along = abs(dot(hv, rad)) * 1.35; float f = exp(-across * across / .075); float3 c3 = 0; for (int m = 1; m <= 3; m++) c3 += spectrum(along / m) / m; L += thr * c3 * f * pw[i]; } }
      if (pick < .25) { float l = mix(.40, .70, rnd(r)); float m = rnd(r) < .5 ? 1 : -1; if (rnd(r) < .25) m *= 2; float3 par = -(V - n * dot(V, n)) + rad * (m * l / 1.6); float k = dot(par, par); if (k >= .98) { thr *= .5; d = lobe(reflect(d, n), .3, r); } else { d = normalize(par + n * sqrt(1 - k)); thr *= spectrum(l) * a.c * 1.05; d = lobe(d, .16, r); } }
      else { d = lobe(reflect(d, n), .16, r); thr *= a.c * .80; } }
    else if (rnd(r) < a.metal) { thr *= a.c + (1 - a.c) * pow(1 - c, 5.0); d = lobe(reflect(d, n), a.rough, r); }
    else { float F = (.04 + .96 * pow(1 - c, 5.0)) * a.coat; float P = .5 * F + .15; if (rnd(r) < P) { thr *= F / P; d = lobe(reflect(d, n), a.rough, r); } else { thr *= a.c * (1 - F) / (1 - P); d = cosine(n, r); } }
    if (dot(d, n) < 0) d = reflect(d, n); o = p + n * .004; if (b > 2) { float q = min(max(thr.x, max(thr.y, thr.z)), .95); if (rnd(r) > q) break; thr /= q; } }
  L = min(L, 16.0); if (any(isnan(L))) L = 0; float4 old = u.frame == 0 ? float4(0) : acc.read(id); acc.write(old + float4(L, alpha), id); }
