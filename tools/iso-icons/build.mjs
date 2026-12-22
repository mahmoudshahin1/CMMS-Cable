// Draws the app's own icon set: small solid machines and tools seen from the corner,
// lit from the upper left like the plant map. One source for the web and the phone.
//   node tools/iso-icons/build.mjs
// writes web/src/lib/isoIcons.ts, mobile/lib/core/design/iso_icons.g.dart and tools/iso-icons/sheet.html
import { writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const COS = Math.cos(Math.PI / 6)
const project = ([x, y, z]) => [(x - y) * COS, (x + y) / 2 - z]
const LIGHT = [0.28, 0.5, 0.82]
const VIEW = [0.612, 0.612, 0.5]
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
const unit = (a) => { const l = Math.hypot(...a) || 1; return a.map((v) => v / l) }
/** 0 lightest .. 4 darkest */
const tone = (n) => { const d = dot(unit(n), unit(LIGHT)); return d > 0.8 ? 0 : d > 0.58 ? 1 : d > 0.36 ? 2 : d > 0.05 ? 3 : 4 }

class Icon {
  faces = []
  face(points, normal, mat, t = tone(normal)) { if (dot(normal, VIEW) > 0.01) this.faces.push({ m: mat, t, p: points.map(project) }); return this }
  box(x, y, z, w, d, h, mat = 'm') {
    const X = x + w, Y = y + d, Z = z + h
    return this.face([[x, Y, Z], [X, Y, Z], [X, Y, z], [x, Y, z]], [0, 1, 0], mat).face([[X, y, Z], [X, Y, Z], [X, Y, z], [X, y, z]], [1, 0, 0], mat).face([[x, y, Z], [X, y, Z], [X, Y, Z], [x, Y, Z]], [0, 0, 1], mat)
  }
  /** A turned part: `profile` = [[along, radius], …] on an axis through c. */
  turn(axis, c, profile, mat = 'm', capMat = mat, n = 28) {
    const at = (s, r, a) => { const u = r * Math.cos(a), v = r * Math.sin(a); return axis === 'x' ? [c[0] + s, c[1] + u, c[2] + v] : axis === 'y' ? [c[0] + u, c[1] + s, c[2] + v] : [c[0] + u, c[1] + v, c[2] + s] }
    const dir = (s, a, slope) => { const u = Math.cos(a), v = Math.sin(a); return axis === 'x' ? [-slope, u, v] : axis === 'y' ? [u, -slope, v] : [u, v, -slope] }
    for (let i = 0; i + 1 < profile.length; i++) {
      const [s0, r0] = profile[i], [s1, r1] = profile[i + 1]
      if (s1 === s0) { if (r1 < r0) this.cap(axis, at, s0, r0, capMat, n); continue }
      const slope = (r1 - r0) / (s1 - s0)
      let run = null
      const flush = () => { if (run) this.faces.push({ m: mat, t: run.t, p: [...run.a, ...run.b.reverse()].map(project) }); run = null }
      for (let k = 0; k <= n * 2; k++) {
        const a0 = (k / n) * Math.PI * 2, a1 = ((k + 1) / n) * Math.PI * 2, nm = dir(0, (a0 + a1) / 2, slope)
        if (dot(nm, VIEW) <= 0) { flush(); continue }
        const t = tone(nm)
        if (!run || run.t !== t) { const last = run; flush(); run = { t, a: [at(s0, r0, a0)], b: [at(s1, r1, a0)] }; void last }
        run.a.push(at(s0, r0, a1)); run.b.push(at(s1, r1, a1))
      }
      flush()
    }
    const [s, r] = profile.at(-1)
    return this.cap(axis, at, s, r, capMat, n)
  }
  cap(axis, at, s, r, mat, n) { return this.face(Array.from({ length: n }, (_, k) => at(s, r, (k / n) * Math.PI * 2)), axis === 'x' ? [1, 0, 0] : axis === 'y' ? [0, 1, 0] : [0, 0, 1], mat) }
  rod(axis, c, r, len, mat = 's') { return this.turn(axis, c, [[0, r], [len, r]], mat) }
  /** A flat outline standing in the wall that faces the viewer's right ('x') or left ('y'), or lying ('z'). */
  plate(axis, at, thick, outline, mat = 'm', frontMat = mat) {
    const P = (u, v, s) => (axis === 'x' ? [s, -u, v] : axis === 'y' ? [u, s, v] : [u, v, s])
    const N = (u, v) => (axis === 'x' ? [0, -u, v] : axis === 'y' ? [u, 0, v] : [u, v, 0])
    const area = outline.reduce((n, [x0, y0], i) => { const [x1, y1] = outline[(i + 1) % outline.length]; return n + x0 * y1 - x1 * y0 }, 0)
    const sides = outline.map(([u0, v0], i) => { const [u1, v1] = outline[(i + 1) % outline.length]; const s = Math.sign(area); return { q: [P(u0, v0, at), P(u1, v1, at), P(u1, v1, at + thick), P(u0, v0, at + thick)], n: N((v1 - v0) * s, (u0 - u1) * s) } })
    sides.sort((a, b) => dot(a.q[0], VIEW) - dot(b.q[0], VIEW))
    for (const s of sides) this.face(s.q, s.n, mat)
    return this.face(outline.map(([u, v]) => P(u, v, at + thick)), axis === 'x' ? [1, 0, 0] : axis === 'y' ? [0, 1, 0] : [0, 0, 1], frontMat)
  }
  floor(w = 40, d = 40, mat = 'f') { return this.box(-w / 2, -d / 2, -3, w, d, 3, mat) }
}
const ring = (n, r, from = 0) => Array.from({ length: n }, (_, k) => [r * Math.cos(from + (k / n) * 2 * Math.PI), r * Math.sin(from + (k / n) * 2 * Math.PI)])
const gear = (teeth, r, r2) => Array.from({ length: teeth }, (_, k) => { const a = (k / teeth) * Math.PI * 2, w = Math.PI / teeth; return [[a - w * 0.62, r], [a - w * 0.38, r2], [a + w * 0.38, r2], [a + w * 0.62, r]].map(([x, q]) => [q * Math.cos(x), q * Math.sin(x)]) }).flat()
const move = (pts, u, v) => pts.map(([a, b]) => [a + u, b + v])
const make = (f) => { const i = new Icon(); f(i); return i }
const spool = (i, x, y, z, k = 1, full = 'm') => i.turn('x', [x, y, z], [[0, 15 * k], [3 * k, 15 * k]], 's').turn('x', [x + 3 * k, y, z], [[0, 11 * k], [15 * k, 11 * k]], full).turn('x', [x + 18 * k, y, z], [[0, 15 * k], [3 * k, 15 * k]], 's').turn('x', [x + 21 * k, y, z], [[0, 4 * k], [2.5 * k, 4 * k]], 'k')

// m = the colour the app gives it, s = steel, k = dark, f = floor plate, w = white, c = copper
const ICONS = {
  // ---- machines, by what they do ----
  rewind: make((i) => { i.floor(42, 40).box(-15, -17, 0, 26, 5, 14, 'k'); spool(i, -12, 0, 17); i.box(-17, 13, 0, 30, 4, 9, 'k') }),
  drawing: make((i) => { i.floor(46, 34).box(-20, -12, 0, 40, 10, 12, 'k'); for (const x of [-14, 0, 14]) i.turn('z', [x, -1, 0], [[0, 6.6], [3, 6.6], [3, 5], [13, 4.4], [13, 6], [15, 6]], x === 0 ? 'm' : 's'); i.rod('x', [-21, 11, 9], 0.9, 42, 'c'); for (const x of [-10, 4]) i.box(x, 8, 0, 5, 6, 14, 'm') }),
  extruder: make((i) => { i.floor(48, 28).box(-21, -8, 0, 15, 15, 13, 'k').box(-4, -5, 0, 5, 9, 9, 'k').box(12, -5, 0, 5, 9, 9, 'k'); i.turn('x', [-8, 0, 14], [[0, 5.4], [26, 5.4]], 'm'); for (const x of [-2, 5, 12]) i.turn('x', [x, 0, 14], [[0, 6.6], [3.4, 6.6]], 's'); i.turn('x', [18, 0, 14], [[0, 7.6], [4, 7.6], [8, 3]], 'k'); i.turn('z', [-13, 0, 13], [[0, 3], [4, 3], [14, 9], [15.5, 9]], 'm', 'k') }),
  strander: make((i) => { i.floor(48, 34).box(-22, -9, 0, 5, 18, 20, 'k'); i.turn('x', [-17, 0, 15], [[0, 13], [3, 13]], 's'); for (const [y, z] of [[-6, 21], [-7, 9]]) i.turn('x', [-14, y, z], [[0, 4.6], [22, 4.6]], 'm'); i.turn('x', [-14, 5, 21], [[0, 4.6], [22, 4.6]], 'm').turn('x', [-14, 6, 9], [[0, 4.6], [22, 4.6]], 'm'); i.turn('x', [8, 0, 15], [[0, 13], [3, 13], [3, 7], [12, 2]], 's').rod('x', [20, 0, 15], 1, 6, 'c') }),
  armour: make((i) => { i.floor(48, 32).box(-20, -7, 0, 40, 12, 7, 'k'); i.turn('x', [-22, 0, 15], [[0, 3.6], [44, 3.6]], 'c'); i.turn('x', [-8, 0, 15], [[0, 13], [4, 13]], 'm').turn('x', [-4, 0, 15], [[0, 8], [5, 8]], 's').turn('x', [4, 0, 15], [[0, 13], [4, 13]], 'm'); for (const a of [0.4, 1.2, 2]) i.rod('x', [8, 9.5 * Math.cos(a), 15 + 9.5 * Math.sin(a)], 1.5, 1.4, 'k') }),
  tape: make((i) => { i.floor(42, 36).box(-16, -13, 0, 30, 6, 10, 'k'); i.turn('x', [-9, -2, 17], [[0, 14], [7, 14]], 'm').turn('x', [-2, -2, 17], [[0, 5], [3, 5]], 'k'); i.turn('x', [4, 6, 11], [[0, 8], [6, 8]], 's').turn('x', [10, 6, 11], [[0, 3], [2, 3]], 'k') }),
  prepare: make((i) => { i.floor(44, 36).box(-18, -10, 0, 36, 18, 10, 'k').box(-18, -10, 10, 36, 18, 2.5, 's').box(-12, -6, 12.5, 10, 10, 9, 'm').box(2, -5, 12.5, 12, 3, 4, 'c').box(2, 1, 12.5, 12, 3, 4, 'c') }),
  // ---- what happened and what to do ----
  alarm: make((i) => { i.floor(38, 32); i.plate('x', -4, 9, [[-15, 0], [15, 0], [16, 2.5], [1.8, 28], [-1.8, 28], [-16, 2.5]], 'm'); i.plate('x', 5, 1.2, [[-1.9, 9.5], [1.9, 9.5], [2.6, 19.5], [-2.6, 19.5]], 'w').plate('x', 5, 1.2, move(ring(12, 2.3), 0, 5.4), 'w') }),
  wrench: make((i) => { i.floor(38, 32); const turn = (pts) => pts.map(([a, b]) => [(a - b) * 0.7071, (a + b) * 0.7071 + 15]); i.plate('x', -3, 6, turn([[-9, -3], [9, -3], [12, -8.4], [18.5, -8.4], [14.5, -3], [14.5, 3], [18.5, 8.4], [12, 8.4], [9, 3], [-9, 3], [-12, 8.4], [-18.5, 8.4], [-14.5, 3], [-14.5, -3], [-18.5, -8.4], [-12, -8.4]]), 'm').plate('x', 3, 0.7, turn([[-7.5, -1.1], [7.5, -1.1], [7.5, 1.1], [-7.5, 1.1]]), 's') }),
  gear: make((i) => { i.floor(40, 34); i.plate('x', -4, 8, move(gear(9, 10.5, 14.5), 0, 14.5), 'm').turn('x', [4, 0, 14.5], [[0, 6], [2, 6]], 's').turn('x', [6, 0, 14.5], [[0, 2.4], [1.5, 2.4]], 'k') }),
  bolt: make((i) => { i.floor(36, 32); i.plate('x', -3.5, 7, [[2, 31], [-9, 14], [-1.5, 14], [-4, 0], [9.5, 18], [2, 18], [7, 31]], 'm') }),
  clock: make((i) => { i.floor(40, 32).box(-6, -8, 0, 11, 16, 3, 'k'); i.turn('x', [-5, 0, 17], [[0, 14], [8, 14]], 'm').turn('x', [3, 0, 17], [[0, 11], [0.6, 11]], 'w'); i.plate('x', 3.6, 0.8, [[-1, 16], [1, 16], [1, 25], [-1, 25]], 'k').plate('x', 3.6, 0.8, [[-1, 16], [7, 16], [7, 18], [-1, 18]], 'm') }),
  bell: make((i) => { i.floor(36, 36); i.turn('z', [0, 0, 2], [[0, 13], [2.5, 13], [5, 10], [15, 8], [20, 4.5], [22, 2]], 'm').turn('z', [0, 0, 24], [[0, 2], [2.5, 2]], 'k') }),
  lock: make((i) => { i.floor(36, 32); i.plate('x', -3, 5, [[-8, 14], [-8, 23], [-5, 28.5], [0, 30.5], [5, 28.5], [8, 23], [8, 14], [4.6, 14], [4.6, 22], [2.8, 25.6], [0, 26.8], [-2.8, 25.6], [-4.6, 22], [-4.6, 14]], 's'); i.box(-7, -11.5, 0, 13, 23, 17, 'm').plate('x', 6, 0.8, move(ring(14, 2.6), 0, 10), 'k').plate('x', 6, 0.8, [[-1.2, 4], [1.2, 4], [1.2, 10], [-1.2, 10]], 'k') }),
  check: make((i) => { i.floor(38, 32); i.plate('x', -3.5, 7, [[-14, 13], [-4, 2], [14, 24], [9.5, 28], [-4, 11.5], [-9.6, 17]], 'm') }),
  // ---- pages ----
  parts: make((i) => { i.floor(42, 42).box(-16, -16, 0, 32, 2, 15, 'm').box(-16, -16, 0, 2, 32, 15, 'm'); i.turn('z', [-6, -5, 1], [[0, 7], [15, 7]], 's').turn('z', [-6, -5, 16], [[0, 3], [0.4, 3]], 'k'); i.plate('z', 1, 14, move(ring(6, 6.4), 7, 0), 'c').turn('z', [7, 0, 15], [[0, 3], [0.4, 3]], 'k').box(-9, 5, 1, 12, 7, 13, 'k'); i.box(14, -16, 0, 2, 32, 11, 'm').box(-16, 14, 0, 32, 2, 11, 'm') }),
  calendar: make((i) => { i.floor(40, 34).box(-3, -15, 0, 7, 30, 29, 'm').plate('x', 4, 1, [[-13, 2], [13, 2], [13, 20.5], [-13, 20.5]], 'w'); for (const [r, z] of [[0, 14.6], [1, 9], [2, 3.4]]) for (let c = 0; c < 4; c++) i.plate('x', 5, 0.8, [[-11.4 + c * 6, z], [-7.4 + c * 6, z], [-7.4 + c * 6, z + 4], [-11.4 + c * 6, z + 4]], r === 1 && c === 2 ? 'm' : 's'); for (const y of [-8, 8]) i.turn('z', [0.5, y, 27], [[0, 1.8], [6, 1.8]], 'k') }),
  chart: make((i) => { i.floor(42, 34); i.box(-6, -16, 0, 11, 8, 29, 'm').box(-6, -5, 0, 11, 8, 19, 's').box(-6, 6, 0, 11, 8, 11, 'k') }),
  report: make((i) => { i.floor(38, 32).box(-3, -13, 0, 6, 26, 31, 'm').plate('x', 3, 1, [[-11, 2], [11, 2], [11, 27], [-11, 27]], 'w'); for (const [z, w] of [[21, 17], [16.4, 12], [11.8, 17], [7.2, 9]]) i.plate('x', 4, 0.8, [[-8.5, z], [-8.5 + w, z], [-8.5 + w, z + 2.2], [-8.5, z + 2.2]], z === 21 ? 'm' : 's'); i.box(-4, -5, 28.5, 9, 10, 4.5, 'k') }),
  hammer: make((i) => { i.floor(42, 40).box(-13, -9, 0, 26, 18, 4, 'k').box(-7, -6, 4, 14, 12, 6, 'k').box(-15, -8, 10, 30, 16, 6, 'k'); i.rod('y', [2, 0, 21], 1.9, 21, 'c').box(-6, -8, 16, 16, 9, 10, 'm') }),
  people: make((i) => { i.floor(44, 36); for (const [x, y, k, m] of [[-9, -9, 0.92, 's'], [-9, 9, 0.92, 's'], [5, 0, 1.12, 'm']]) i.turn('z', [x, y, 0], [[0, 7 * k], [3 * k, 7 * k], [13 * k, 3.4 * k]], m).turn('z', [x, y, 12 * k], [[0, 2.6 * k], [1.5 * k, 4.4 * k], [4.5 * k, 5.2 * k], [7.5 * k, 4.4 * k], [9.4 * k, 2 * k]], m) }),
  scan: make((i) => { i.floor(38, 32).box(-4, -14, 0, 8, 28, 28, 'm').plate('x', 4, 1, [[-12, 2], [12, 2], [12, 26], [-12, 26]], 'w'); const q = (u, v, s) => i.plate('x', 5, 0.8, [[u, v], [u + s, v], [u + s, v + s], [u, v + s]], 'k'); q(-10, 16, 8); q(2, 16, 8); q(-10, 4, 8); q(2, 4, 3); q(7, 4, 3); q(4.5, 8.4, 3.4) }),
  message: make((i) => { i.floor(40, 32); i.plate('x', -3.5, 7, [[-14, 9], [-9, 9], [-9.5, 1], [-1, 9], [14, 9], [14, 29], [-14, 29]], 'm'); for (const [v, w] of [[22, 18], [17.4, 18], [12.8, 11]]) i.plate('x', 3.5, 0.8, [[-9, v], [-9 + w, v], [-9 + w, v + 2.2], [-9, v + 2.2]], 'w') }),
  factory: make((i) => { i.floor(46, 40); i.turn('z', [-14, -10, 0], [[0, 4], [32, 3]], 's').turn('z', [-14, 0, 0], [[0, 4], [26, 3]], 's'); i.plate('y', -4, 18, [[-8, 0], [18, 0], [18, 12], [9.3, 18], [9.3, 12], [0.6, 18], [0.6, 12], [-8, 18]], 'm').plate('y', 14, 0.8, [[-5, 3], [1, 3], [1, 8], [-5, 8]], 'w').plate('y', 14, 0.8, [[4, 3], [10, 3], [10, 8], [4, 8]], 'w') }),
  phone: make((i) => { i.floor(34, 28).box(-3, -9, 0, 6, 18, 33, 'k').plate('x', 3, 0.8, [[-7.4, 4], [7.4, 4], [7.4, 30], [-7.4, 30]], 'm').plate('x', 3.8, 0.8, [[-5, 22], [5, 22], [5, 26], [-5, 26]], 'w').plate('x', 3.8, 0.8, [[-5, 8], [5, 8], [5, 11], [-5, 11]], 'w') }),
  truck: make((i) => { i.floor(48, 30).box(-20, -7, 5, 14, 14, 11, 'm').box(-20, -7, 16, 11, 14, 1.8, 'k'); for (const x of [-16, -2]) i.turn('y', [x, 5, 4], [[0, 4], [3.4, 4]], 'k', 's'); i.box(-6, -7, 5, 6, 14, 6, 'k').box(1, -6, 0, 2.6, 12, 30, 's').box(3.6, -5, 3, 16, 3, 1.6, 'k').box(3.6, 3, 3, 16, 3, 1.6, 'k').box(6, -6, 4.6, 12, 12, 11, 'c') }),
  cooler: make((i) => { i.floor(44, 34).box(-9, -18, 5, 15, 36, 22, 'm').turn('x', [6, -7, 16], [[0, 8.4], [1, 8.4]], 'w').turn('x', [7, -7, 16], [[0, 2.4], [1, 2.4]], 'k'); for (const a of [0.5, 2.6, 4.7]) i.plate('x', 7, 0.6, [[7 + 1.6 * Math.cos(a), 16 + 1.6 * Math.sin(a)], [7 + 7.4 * Math.cos(a - 0.35), 16 + 7.4 * Math.sin(a - 0.35)], [7 + 7.4 * Math.cos(a + 0.35), 16 + 7.4 * Math.sin(a + 0.35)]], 's'); for (const z of [10, 14, 18, 22]) i.plate('x', 6, 0.8, [[-15, z], [-6, z], [-6, z + 1.8], [-15, z + 1.8]], 'k'); i.box(-7, -15, 0, 10, 4, 5, 'k').box(-7, 11, 0, 10, 4, 5, 'k') }),
}

const out = {}
const boxes = {}
for (const [name, icon] of Object.entries(ICONS)) {
  const all = icon.faces.flatMap((f) => f.p)
  const [x0, x1] = [Math.min(...all.map((p) => p[0])), Math.max(...all.map((p) => p[0]))], [y0, y1] = [Math.min(...all.map((p) => p[1])), Math.max(...all.map((p) => p[1]))]
  // Where the thing itself is, for small sizes that leave the floor out.
  const k = 96 / Math.max(x1 - x0, y1 - y0), ox = 50 - ((x0 + x1) / 2) * k, oy = 98 - y1 * k
  const own = icon.faces.filter((f) => f.m !== 'f').flatMap((f) => f.p).map(([x, y]) => [x * k + ox, y * k + oy])
  const [a0, a1, b0, b1] = [Math.min(...own.map((p) => p[0])), Math.max(...own.map((p) => p[0])), Math.min(...own.map((p) => p[1])), Math.max(...own.map((p) => p[1]))]
  const side = Math.max(a1 - a0, b1 - b0) + 2
  boxes[name] = [(a0 + a1 - side) / 2, (b0 + b1 - side) / 2, side].map((v) => Math.round(v * 10) / 10)
  out[name] = icon.faces.map((f) => [f.m, f.t, f.p.flatMap(([x, y]) => [Math.round((x * k + ox) * 10) / 10, Math.round((y * k + oy) * 10) / 10])])
}
const root = fileURLToPath(new URL('../../', import.meta.url))
const names = Object.keys(out)
const head = '// Made by tools/iso-icons/build.mjs. Change the drawing there, not here.\n'
writeFileSync(`${root}web/src/lib/isoIcons.ts`, `${head}export type IsoName = ${names.map((n) => `'${n}'`).join(' | ')}\n/** Faces from back to front: material, tone (0 light - 4 dark), x y x y ... on a 100 by 100 sheet. */\nexport type IsoFace = [string, number, number[]]\nexport const ISO_ICONS: Record<IsoName, IsoFace[]> = {\n${names.map((n) => `  ${n}: ${JSON.stringify(out[n]).replaceAll('"', "'")},`).join('\n')}\n}\n/** The square around the thing without its floor: x, y, side. */\nexport const ISO_BOX: Record<IsoName, [number, number, number]> = ${JSON.stringify(boxes).replaceAll('"', '')}\n`)
writeFileSync(`${root}mobile/lib/core/design/iso_icons.g.dart`, `${head}// ignore_for_file: lines_longer_than_80_chars, prefer_int_literals\n\n/// The app's own icons. Faces from back to front: material, tone (0 light - 4\n/// dark), then x y x y ... on a 100 by 100 sheet.\nenum IsoIcons { ${names.map((n) => (n === 'alarm' ? 'alarm' : n)).join(', ')} }\n\nconst Map<IsoIcons, List<(String, int, List<double>)>> isoFaces = {\n${names.map((n) => `  IsoIcons.${n}: [${out[n].map(([m, t, p]) => `('${m}', ${t}, <double>[${p.join(',')}])`).join(',')}],`).join('\n')}\n};\n\n/// The square around the thing without its floor: x, y, side.\nconst Map<IsoIcons, (double, double, double)> isoBox = {\n${names.map((n) => `  IsoIcons.${n}: (${boxes[n].join(', ')}),`).join('\n')}\n};\n`)

const BASE = { s: '#9fb0c6', k: '#23395d', f: '#dfe7f1', w: '#ffffff', c: '#d98a4e' }
const mix = (hex, to, a) => '#' + [1, 3, 5].map((i) => Math.round(parseInt(hex.slice(i, i + 2), 16) * (1 - a) + parseInt(to.slice(i, i + 2), 16) * a).toString(16).padStart(2, '0')).join('')
const shade = (hex, t) => hex === '#ffffff' ? ['#ffffff', '#f7f9fc', '#eef2f8', '#e2e9f2', '#d3ddea'][t] : [mix(hex, '#ffffff', 0.34), mix(hex, '#ffffff', 0.16), hex, mix(hex, '#04122b', 0.18), mix(hex, '#04122b', 0.34)][t]
const svg = (n, m, px, bare) => `<svg width="${px}" height="${px}" viewBox="${bare ? `${boxes[n][0]} ${boxes[n][1]} ${boxes[n][2]} ${boxes[n][2]}` : '0 0 100 100'}">${out[n].filter((f) => !bare || f[0] !== 'f').map(([k, t, p]) => { const c = shade(BASE[k] ?? m, t); return `<polygon points="${p.join(' ')}" fill="${c}" stroke="${c}" stroke-width=".5" stroke-linejoin="round"/>` }).join('')}</svg>`
writeFileSync(`${root}tools/iso-icons/sheet.html`, `<!doctype html><meta charset=utf-8><body style="margin:0;padding:20px;background:#eef2f8;font:12px sans-serif;width:1200px"><div style="display:grid;grid-template-columns:repeat(8,1fr);gap:12px">${names.map((n, i) => `<div style="background:#fff;border-radius:14px;padding:10px;text-align:center">${svg(n, ['#1D63C4', '#F04E37', '#0C4595', '#E0900E', '#1F9D72'][i % 5], 92)}${svg(n, '#1D63C4', 36, true)}<div>${n}</div></div>`).join('')}</div>`)
console.log(names.length, 'icons', Object.values(out).reduce((n, f) => n + f.length, 0), 'faces')
