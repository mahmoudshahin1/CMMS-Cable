/** Changes to the drawing. Each one takes a graph and gives back a new one; nothing is changed in place. */
import type { FlowGraph, FlowNode } from './model'
import { blankNode, LIMIT, newId, nextOf, nodeOf, openPorts, outcomesOf, portsOf, START, type Choice, type Port, type Subject } from './model'
import { GAP_Y, GRID, sizeOf, START_SIZE } from './size';

export const link = (graph: FlowGraph, port: Port, to: string | null): FlowGraph => (port.from === START ? { ...graph, first: to }
  : { ...graph, nodes: graph.nodes.map(n => (n.id === port.from && n.kind !== 'end' ? { ...n, next: { ...n.next, [port.out]: to } } as FlowNode : n)) });
export const change = (graph: FlowGraph, node: FlowNode): FlowGraph => ({ ...graph, nodes: graph.nodes.map(n => (n.id === node.id ? node : n)) });
export const snap = (n: number) => Math.round(n / GRID) * GRID;
export const place = (graph: FlowGraph, id: string, x: number, y: number): FlowGraph => (id === START ? { ...graph, start: { ...graph.start, x, y } } : { ...graph, nodes: graph.nodes.map(n => (n.id === id ? { ...n, x, y } : n)) });

/** Adds a step after an outcome. What was there before now follows the new step's first outcome. */
export function insert(graph: FlowGraph, port: Port, choice: Choice, subject: Subject): { graph: FlowGraph; id: string } {
  const id = newId(graph), before = nextOf(graph, port), node = blankNode(choice, id, subject), size = sizeOf(node);
  const parent = nodeOf(graph, port.from), box = parent ? sizeOf(parent) : START_SIZE, at = parent ?? graph.start;
  const sides = parent ? outcomesOf(parent) : ['done'], share = (sides.indexOf(port.out) + 0.5) / sides.length;
  const y = at.y + box.h + GAP_Y, spread = sides.length > 1 ? (share < 0.5 ? -1 : 1) * box.w * 0.32 : 0;
  // Between two steps, everything lower down makes room.
  const step = size.h + GAP_Y, below = before ? nodeOf(graph, before) : undefined, room = below && below.y - y < step ? step - (below.y - y) : 0;
  const nodes = room > 0 ? graph.nodes.map(n => (n.y >= below!.y && n.id !== port.from ? { ...n, y: n.y + snap(room) } : n)) : graph.nodes;
  let x = snap(below ? below.x + (sizeOf(below).w - size.w) / 2 : at.x + box.w / 2 + spread - size.w / 2);
  const free = (left: number) => !nodes.some(n => { const s = sizeOf(n); return left < n.x + s.w + 24 && left + size.w + 24 > n.x && y < n.y + s.h + 40 && y + size.h + 40 > n.y; });
  for (let i = 1; !free(x) && i < 40; i++) x += (i % 2 ? 1 : -1) * i * GRID * 5 * (spread < 0 ? -1 : 1);
  let next: FlowGraph = link({ ...graph, nodes: [...nodes, { ...node, x, y: snap(y) }] }, port, id);
  const first = outcomesOf(node)[0];
  if (before && first) next = link(next, { from: id, out: first }, before);
  return { graph: next, id };
}
/** Takes a step out. Whatever led to it now leads to the step after it (its first outcome). */
export function remove(graph: FlowGraph, id: string): FlowGraph {
  const node = nodeOf(graph, id);
  if (!node) return graph;
  const first = outcomesOf(node)[0], after = first ? nextOf(graph, { from: id, out: first }) : null, heir = after === id ? null : after;
  let next: FlowGraph = graph;
  for (const port of portsOf(graph)) if (port.from !== id && nextOf(graph, port) === id) next = link(next, port, heir === port.from ? null : heir);
  return { ...next, nodes: next.nodes.filter(n => n.id !== id) };
}
/** Gives every open outcome an end of its own, so that no way is left hanging. */
export function closeOpen(graph: FlowGraph, subject: Subject): FlowGraph {
  return openPorts(graph).reduce((g, port) => g.nodes.length >= LIMIT ? g : insert(g, port, { kind: 'end', result: 'none' }, subject).graph, graph)
}
