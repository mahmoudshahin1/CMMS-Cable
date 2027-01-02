/** Cards have fixed sizes, so lines and layout can be worked out without measuring the page. */
import type { FlowGraph, FlowNode } from './model'
import { START } from './model';

export type Size = { w: number; h: number };
export type Box = Size & { x: number; y: number };
export type Point = { x: number; y: number };
export const GRID = 8, GAP_X = 48, GAP_Y = 88;
export const CARD: Size = { w: 256, h: 112 }, END: Size = { w: 192, h: 56 }, START_SIZE: Size = { w: 288, h: 96 };
export const sizeOf = (node: Pick<FlowNode, 'kind'>): Size => (node.kind === 'end' ? END : CARD);
export const boxOf = (node: FlowNode): Box => ({ x: node.x, y: node.y, ...sizeOf(node) });
export const startBox = (graph: FlowGraph): Box => ({ x: graph.start.x, y: graph.start.y, ...START_SIZE });
export const boxesOf = (graph: FlowGraph) => new Map<string, Box>([[START, startBox(graph)], ...graph.nodes.map(n => [n.id, boxOf(n)] as const)]);
export function bounds(boxes: Iterable<Box>): Box {
  let left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
  for (const b of boxes) { left = Math.min(left, b.x); top = Math.min(top, b.y); right = Math.max(right, b.x + b.w); bottom = Math.max(bottom, b.y + b.h); }
  return right < left ? { x: 0, y: 0, w: 0, h: 0 } : { x: left, y: top, w: right - left, h: bottom - top };
}
export const overlap = (a: Box, b: Box, gap = 0) => a.x < b.x + b.w + gap && a.x + a.w + gap > b.x && a.y < b.y + b.h + gap && a.y + a.h + gap > b.y;
/** Outcomes share the lower edge: the first one sits at the side where reading starts. */
export const portPoint = (box: Box, index: number, of: number): Point => ({ x: box.x + (box.w * (index + 0.5)) / of, y: box.y + box.h });
export const entryPoint = (box: Box): Point => ({ x: box.x + box.w / 2, y: box.y });
