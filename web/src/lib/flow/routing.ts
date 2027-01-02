/** Lines between cards: down, across, down, with round corners, and around whatever stands in the way. */
import type { FlowGraph } from './model'
import { linksOf, nodeOf, outcomesOf, portKey, START, type Link } from './model';
import { entryPoint, overlap, portPoint, type Box, type Point } from './size';

export type Route = Link & { key: string; points: Point[]; middle: Point };
const LEAVE = 14, CLEAR = 12, TURN = 30;

const between = (a: number, b: number, from: number, to: number) => Math.max(Math.min(a, b), from) < Math.min(Math.max(a, b), to);
/** Lines are only ever upright or level, which keeps this simple. */
const hits = (a: Point, b: Point, box: Box, gap: number) => (a.x === b.x
  ? a.x > box.x - gap && a.x < box.x + box.w + gap && between(a.y, b.y, box.y - gap, box.y + box.h + gap)
  : a.y > box.y - gap && a.y < box.y + box.h + gap && between(a.x, b.x, box.x - gap, box.x + box.w + gap));
const length = (points: Point[]) => points.reduce((sum, p, i) => (i ? sum + Math.abs(p.x - points[i - 1]!.x) + Math.abs(p.y - points[i - 1]!.y) : 0), 0);

function costOf(points: Point[], boxes: readonly (readonly [string, Box])[], from: string, to: string) {
  let hit = 0;
  for (let i = 1; i < points.length; i++) for (const [id, box] of boxes) {
    if ((id === from && i === 1) || (id === to && i === points.length - 1)) continue;
    if (hits(points[i - 1]!, points[i]!, box, id === from || id === to ? 2 : CLEAR)) hit++;
  }
  return hit * 100_000 + length(points) + points.length * 24;
}
const clean = (points: Point[]) => points.filter((p, i) => { const a = points[i - 1], b = points[i + 1]; return !a || !b || !((a.x === p.x && p.x === b.x) || (a.y === p.y && p.y === b.y)); });

export function route(start: Point, end: Point, boxes: readonly (readonly [string, Box])[], from: string, to: string): Point[] {
  const a = { x: start.x, y: start.y }, b = { x: end.x, y: end.y - 2 }, tries: Point[][] = [], down = b.y - a.y;
  if (down > LEAVE) {
    if (Math.abs(a.x - b.x) < 1) tries.push([a, { x: a.x, y: b.y }]);
    for (const y of [a.y + down / 2, b.y - TURN - 6, a.y + TURN + LEAVE]) if (y > a.y && y < b.y) tries.push([a, { x: a.x, y }, { x: b.x, y }, b]);
    const best = pick(tries, boxes, from, to);
    if (best && costOf(best, boxes, from, to) < 100_000) return clean(best);
  }
  const lanes = [...new Set(boxes.flatMap(([, box]) => [box.x - 28, box.x + box.w + 28]))].sort((p, q) => Math.abs(p - a.x) + Math.abs(p - b.x) - Math.abs(q - a.x) - Math.abs(q - b.x)).slice(0, 40);
  const low = a.y + TURN + LEAVE, high = b.y - TURN - 6;
  for (const x of lanes) tries.push([a, { x: a.x, y: low }, { x, y: low }, { x, y: high }, { x: b.x, y: high }, b]);
  const best = pick(tries, boxes, from, to);
  if (best && costOf(best, boxes, from, to) < 100_000) return clean(best);
  return clean(search(a, b, low, high, boxes) ?? best ?? [a, b]);
}

/** The last resort, for a crowded drawing: the shortest way with few turns through the free lanes between the cards. */
function search(a: Point, b: Point, low: number, high: number, boxes: readonly (readonly [string, Box])[]): Point[] | null {
  const lanes = (list: number[]) => [...new Set(list)].sort((p, q) => p - q);
  const xs = lanes([a.x, b.x, ...boxes.flatMap(([, o]) => [o.x - 24, o.x + o.w + 24])]), ys = lanes([low, high, ...boxes.flatMap(([, o]) => [o.y - 32, o.y + o.h + 40])]), wide = xs.length;
  const goal = ys.indexOf(high) * wide + xs.indexOf(b.x), first = ys.indexOf(low) * wide + xs.indexOf(a.x);
  // A state is a crossing of two lanes plus the direction it was reached in: 0 along, 1 up or down.
  const cost = new Map<number, number>([[first * 2, 0], [first * 2 + 1, 0]]), came = new Map<number, number>(), heap: [number, number][] = [[0, first * 2], [0, first * 2 + 1]];
  const push = (item: [number, number]) => { let i = heap.push(item) - 1; while (i > 0) { const up = (i - 1) >> 1; if (heap[up]![0] <= heap[i]![0]) break; [heap[up], heap[i]] = [heap[i]!, heap[up]!]; i = up; } };
  const pop = () => { const top = heap[0]!, last = heap.pop()!; if (heap.length) { heap[0] = last; for (let i = 0; ;) { const l = i * 2 + 1, r = l + 1; let least = i; if (l < heap.length && heap[l]![0] < heap[least]![0]) least = l; if (r < heap.length && heap[r]![0] < heap[least]![0]) least = r; if (least === i) break; [heap[least], heap[i]] = [heap[i]!, heap[least]!]; i = least; } } return top; };
  const at = (cross: number): Point => ({ x: xs[cross % wide]!, y: ys[Math.floor(cross / wide)]! });
  while (heap.length) {
    const [so, state] = pop(), cross = state >> 1, way = state & 1;
    if (so > (cost.get(state) ?? Infinity)) continue;
    if (cross === goal) { const points = [b]; for (let s: number | undefined = state; s !== undefined; s = came.get(s)) points.unshift(at(s >> 1)); return clean([a, ...points]); }
    const col = cross % wide, here = at(cross);
    for (const [next, dir] of [[col > 0 ? cross - 1 : -1, 0], [col < wide - 1 ? cross + 1 : -1, 0], [cross - wide, 1], [cross + wide < wide * ys.length ? cross + wide : -1, 1]] as const) {
      if (next < 0) continue;
      const there = at(next); if (boxes.some(([, box]) => hits(here, there, box, 6))) continue;
      const total = so + Math.abs(there.x - here.x) + Math.abs(there.y - here.y) + (dir === way ? 0 : 60), key = next * 2 + dir;
      if (total < (cost.get(key) ?? Infinity)) { cost.set(key, total); came.set(key, state); push([total, key]); }
    }
  }
  return null;
}
function pick(tries: Point[][], boxes: readonly (readonly [string, Box])[], from: string, to: string) {
  let best: Point[] | undefined, low = Infinity;
  for (const points of tries) { const cost = costOf(points, boxes, from, to); if (cost < low - 0.5) { low = cost; best = points; } }
  return best;
}

/** The place halfway along, for the «+» on a line. */
export function halfway(points: Point[]): Point {
  let left = length(points) / 2;
  for (let i = 1; i < points.length; i++) {
    const a = points[i - 1]!, b = points[i]!, part = Math.abs(b.x - a.x) + Math.abs(b.y - a.y);
    if (part >= left && part > 0) return { x: a.x + ((b.x - a.x) * left) / part, y: a.y + ((b.y - a.y) * left) / part };
    left -= part;
  }
  return points[0]!;
}

/** Every line. `before` keeps those that a moved card can't have touched, so dragging stays smooth in a large flow. */
export function routes(graph: FlowGraph, boxes: Map<string, Box>, before?: { routes: Route[]; boxes: Map<string, Box> }): Route[] {
  const list = [...boxes], old = new Map(before?.routes.map(r => [r.key, r]));
  const moved = before ? [...new Set([...boxes.keys(), ...before.boxes.keys()])].flatMap(id => { const a = before.boxes.get(id), b = boxes.get(id); return a && b && a.x === b.x && a.y === b.y && a.h === b.h ? [] : [a, b].filter((x): x is Box => !!x).map(box => ({ id, box })); }) : [];
  return linksOf(graph).map(link => {
    const key = portKey(link), known = old.get(key);
    if (known?.to === link.to && known.out === link.out && !moved.some(m => m.id === link.from || m.id === link.to || known.points.some((p, i) => i > 0 && overlap(m.box, spanOf(known.points[i - 1]!, p), CLEAR)))) return known;
    const node = nodeOf(graph, link.from), sides = node ? outcomesOf(node) : ['done'], from = boxes.get(link.from)!, to = boxes.get(link.to)!;
    const points = route(portPoint(from, node ? sides.indexOf(link.out) : 0, link.from === START ? 1 : sides.length), entryPoint(to), list, link.from, link.to);
    return { ...link, key, points, middle: halfway(points) };
  });
}
const spanOf = (a: Point, b: Point): Box => ({ x: Math.min(a.x, b.x), y: Math.min(a.y, b.y), w: Math.abs(a.x - b.x), h: Math.abs(a.y - b.y) });

export function pathOf(points: Point[], radius = 16): string {
  const f = (n: number) => Math.round(n * 10) / 10; let d = `M${f(points[0]!.x)} ${f(points[0]!.y)}`;
  for (let i = 1; i < points.length - 1; i++) {
    const p = points[i]!, a = points[i - 1]!, b = points[i + 1]!, la = Math.hypot(a.x - p.x, a.y - p.y), lb = Math.hypot(b.x - p.x, b.y - p.y), r = Math.min(radius, la / 2, lb / 2);
    if (r < 1) { d += `L${f(p.x)} ${f(p.y)}`; continue; }
    d += `L${f(p.x + ((a.x - p.x) * r) / la)} ${f(p.y + ((a.y - p.y) * r) / la)}Q${f(p.x)} ${f(p.y)} ${f(p.x + ((b.x - p.x) * r) / lb)} ${f(p.y + ((b.y - p.y) * r) / lb)}`;
  }
  const last = points.at(-1)!; return `${d}L${f(last.x)} ${f(last.y)}`;
}

/** What is under the pointer. A card is easier to hit than it looks, a line needs to be near. */
export const cardAt = (boxes: Map<string, Box>, p: Point, slack = 0) => [...boxes].reverse().find(([, b]) => p.x >= b.x - slack && p.x <= b.x + b.w + slack && p.y >= b.y - slack && p.y <= b.y + b.h + slack)?.[0];
export function lineAt(list: Route[], p: Point, slack = 10): Route | undefined {
  let best: Route | undefined, near = slack;
  for (const r of list) for (let i = 1; i < r.points.length; i++) {
    const a = r.points[i - 1]!, b = r.points[i]!, x = Math.max(Math.min(a.x, b.x), Math.min(p.x, Math.max(a.x, b.x))), y = Math.max(Math.min(a.y, b.y), Math.min(p.y, Math.max(a.y, b.y))), d = Math.hypot(p.x - x, p.y - y);
    if (d < near) { near = d; best = r; }
  }
  return best;
}
/** While a card is dragged: line up with others it nearly lines up with. */
export function align(id: string, box: Box, boxes: Map<string, Box>, reach = 7): { x: number; y: number; upright: number | null; level: number | null } {
  let x = box.x, y = box.y, upright: number | null = null, level: number | null = null, dx = reach, dy = reach;
  for (const [other, b] of boxes) {
    if (other === id || Math.abs(b.y - box.y) > 1200 || Math.abs(b.x - box.x) > 1600) continue;
    const cx = b.x + b.w / 2 - box.w / 2; if (Math.abs(cx - box.x) < dx) { dx = Math.abs(cx - box.x); x = cx; upright = b.x + b.w / 2; }
    if (Math.abs(b.y - box.y) < dy) { dy = Math.abs(b.y - box.y); y = b.y; level = b.y + b.h / 2; }
  }
  return { x, y, upright, level };
}
