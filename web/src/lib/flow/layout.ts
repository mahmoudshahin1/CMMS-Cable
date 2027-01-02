/** "Tidy": steps in rows from top to bottom, the first outcome on the side where reading starts, as few crossing lines as possible. */
import type { FlowGraph } from './model'
import { linksOf, nodeOf, outcomesOf, portKey, START, type Link } from './model';
import { bounds, boxesOf, GAP_X, GAP_Y, GRID, overlap, sizeOf, START_SIZE, type Size } from './size';

type Cell = Size & { id: string; rank: number; order: number; x: number; fixed: boolean };   // x = centre; fixed = a real card, otherwise a place kept free for a long line
type Wire = { a: string; b: string; shift: number; weight: number };

/** Lines that go back to an earlier step; without them the drawing has no circles. */
export function backLinks(graph: FlowGraph): Set<string> {
  const out = new Map<string, Link[]>(), state = new Map<string, 1 | 2>(), back = new Set<string>();
  for (const link of linksOf(graph)) out.set(link.from, [...(out.get(link.from) ?? []), link]);
  const visit = (id: string) => { state.set(id, 1); for (const link of out.get(id) ?? []) { const s = state.get(link.to); if (s === 1) back.add(portKey(link)); else if (!s) visit(link.to); } state.set(id, 2); };
  visit(START); for (const node of graph.nodes) if (!state.has(node.id)) visit(node.id);
  return back;
}

function ranksOf(graph: FlowGraph, links: Link[]) {
  const into = new Map<string, Link[]>(), rank = new Map<string, number>([[START, 0]]);
  for (const link of links) into.set(link.to, [...(into.get(link.to) ?? []), link]);
  const depth = (id: string): number => { const known = rank.get(id); if (known !== undefined) return known; const value = 1 + Math.max(0, ...(into.get(id) ?? []).map(link => depth(link.from))); rank.set(id, value); return value; };
  graph.nodes.forEach(n => depth(n.id));
  return rank;
}

const mean = (values: number[]) => values.reduce((a, b) => a + b, 0) / values.length;
/** The places closest to the wished ones that keep the order and the distances (pooling neighbours that push each other). */
function settle(row: Cell[], wish: number[], weight: number[]) {
  let offset = 0; const shift = row.map((cell, i) => (offset += i ? (row[i - 1]!.w + cell.w) / 2 + GAP_X : 0)), pools: { sum: number; weight: number; count: number }[] = [];
  row.forEach((_, i) => {
    pools.push({ sum: (wish[i]! - shift[i]!) * weight[i]!, weight: weight[i]!, count: 1 });
    while (pools.length > 1) {
      const last = pools.at(-1)!, before = pools.at(-2)!;
      if (before.sum / before.weight <= last.sum / last.weight) break;
      pools.splice(-2, 2, { sum: before.sum + last.sum, weight: before.weight + last.weight, count: before.count + last.count });
    }
  });
  let i = 0; for (const pool of pools) for (let n = 0; n < pool.count; n++, i++) row[i]!.x = pool.sum / pool.weight + shift[i]!;
}

export function tidy(graph: FlowGraph): FlowGraph {
  const back = backLinks(graph), links = linksOf(graph).filter(link => !back.has(portKey(link))), rank = ranksOf(graph, links);
  const cells = new Map<string, Cell>(), rows: Cell[][] = [], wires: Wire[] = [];
  const add = (id: string, size: Size, at: number, fixed: boolean) => { const row = (rows[at] ??= []), cell = { id, ...size, rank: at, order: row.length, x: 0, fixed }; cells.set(id, cell); row.push(cell); return cell; };
  // First outcomes first, so «yes» starts out before «no».
  const out = new Map<string, Link[]>(); for (const link of links) out.set(link.from, [...(out.get(link.from) ?? []), link]);
  const seen = new Set<string>();
  const walk = (id: string) => {
    if (seen.has(id)) return; seen.add(id);
    const node = nodeOf(graph, id), size = node ? sizeOf(node) : START_SIZE; add(id, size, rank.get(id)!, true);
    const sides = node ? outcomesOf(node) : (['done'] as const);
    for (const link of out.get(id) ?? []) {
      const shift = size.w * ((sides.indexOf(link.out as never) + 0.5) / sides.length - 0.5); let from = id;
      for (let r = rank.get(id)! + 1; r < rank.get(link.to)!; r++) { const dummy = `${id}:${link.out}:${r}`; add(dummy, { w: 40, h: 0 }, r, false); wires.push({ a: from, b: dummy, shift: from === id ? shift : 0, weight: 4 }); from = dummy; }
      walk(link.to); wires.push({ a: from, b: link.to, shift: from === id ? shift : 0, weight: from === id ? 1 : 2 });
    }
  };
  walk(START); graph.nodes.forEach(n => walk(n.id));
  for (let r = 0; r < rows.length; r++) rows[r] ??= [];

  const up = new Map<string, Wire[]>(), down = new Map<string, Wire[]>();
  for (const wire of wires) { up.set(wire.b, [...(up.get(wire.b) ?? []), wire]); down.set(wire.a, [...(down.get(wire.a) ?? []), wire]); }
  const place = (wire: Wire, end: 'a' | 'b') => { const cell = cells.get(wire[end])!; return cell.order + (end === 'a' ? wire.shift / 1000 : 0); };
  const crossings = () => { let n = 0; for (let r = 1; r < rows.length; r++) { const list = rows[r]!.flatMap(c => up.get(c.id) ?? []); for (let i = 0; i < list.length; i++) for (let j = i + 1; j < list.length; j++) if ((place(list[i]!, 'a') - place(list[j]!, 'a')) * (place(list[i]!, 'b') - place(list[j]!, 'b')) < 0) n++; } return n; };
  const remember = () => rows.map(row => [...row]); let best = remember(), fewest = crossings();
  for (let sweep = 0; sweep < 10 && fewest > 0; sweep++) {
    const downward = sweep % 2 === 0, order = downward ? rows : [...rows].reverse();
    for (const row of order) {
      const key = new Map(row.map(cell => { const near = (downward ? up : down).get(cell.id) ?? []; return [cell.id, near.length ? mean(near.map(w => place(w, downward ? 'a' : 'b') - (downward ? 0 : w.shift / 1000))) : cell.order] as const; }));
      row.sort((a, b) => key.get(a.id)! - key.get(b.id)!); row.forEach((cell, i) => { cell.order = i; });
    }
    const n = crossings(); if (n < fewest) { fewest = n; best = remember(); }
  }
  best.forEach((row, r) => { rows[r] = row; row.forEach((cell, i) => { cell.order = i; }); });

  for (const row of rows) settle(row, row.map(() => 0), row.map(() => 1));
  for (let pass = 0; pass < 40; pass++) {
    const downward = pass % 2 === 0;
    for (const row of downward ? rows : [...rows].reverse()) {
      const wish = row.map(cell => {
        const above = (up.get(cell.id) ?? []).map(w => [cells.get(w.a)!.x + w.shift, w.weight] as const), below = (down.get(cell.id) ?? []).map(w => [cells.get(w.b)!.x - w.shift, w.weight] as const);
        const near = pass > 30 ? [...above, ...below] : downward ? (above.length ? above : below) : (below.length ? below : above), total = near.reduce((sum, [, w]) => sum + w, 0);
        return total ? near.reduce((sum, [x, w]) => sum + x * w, 0) / total : cell.x;
      });
      settle(row, wish, row.map(cell => (cell.fixed ? 1 : 3)));
    }
  }

  const tops: number[] = []; let y = 0; for (const row of rows) { tops.push(y); y += Math.max(0, ...row.map(cell => cell.h)) + GAP_Y; }
  const real = [...cells.values()].filter(cell => cell.fixed), left = Math.min(...real.map(cell => cell.x - cell.w / 2)), grid = (n: number) => Math.round(n / GRID) * GRID;
  const at = (id: string) => { const cell = cells.get(id)!; return { x: grid(cell.x - cell.w / 2 - left), y: tops[cell.rank]! }; };
  return { ...graph, start: { ...graph.start, ...at(START) }, nodes: graph.nodes.map(n => ({ ...n, ...at(n.id) })) };
}

const samePlaces = (a: FlowGraph, b: FlowGraph) => a.start.x === b.start.x && a.start.y === b.start.y && a.nodes.every((n, i) => n.x === b.nodes[i]!.x && n.y === b.nodes[i]!.y);
/** Nobody has moved a card by hand: then the drawing may be laid out again after each change. */
export const isTidy = (graph: FlowGraph) => samePlaces(graph, tidy(graph));
/** Cards on top of each other, or steps above the one before them: drawn for other card sizes, so it is laid out once on opening. */
export function needsTidy(graph: FlowGraph) {
  const boxes = [...boxesOf(graph).values()], links = linksOf(graph), back = backLinks(graph), all = boxesOf(graph);
  if (boxes.some((a, i) => boxes.some((b, j) => j > i && overlap(a, b)))) return true;
  const upward = links.filter(link => !back.has(portKey(link)) && all.get(link.to)!.y < all.get(link.from)!.y + all.get(link.from)!.h + 40).length;
  return upward > links.length / 3 || bounds(boxes).w > 12_000;
}
/** The drawing as it can be looked at: the built-in first versions were kept with no places. */
export const placed = (graph: FlowGraph) => (needsTidy(graph) ? tidy(graph) : graph);
