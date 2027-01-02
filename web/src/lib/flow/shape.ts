import type { FlowNode } from './model'
import type { Size } from './size';

/** Each kind has its own outline, so it can be told apart without colour: a pill for the ends, points at the sides for a question, a folded corner for a task, notches for waiting. */
export function outline(kind: FlowNode['kind'] | 'start', { w, h }: Size): string {
  const r = 16, m = h / 2, box = (q: number) => `M${q} 0H${w - q}Q${w} 0 ${w} ${q}V${h - q}Q${w} ${h} ${w - q} ${h}H${q}Q0 ${h} 0 ${h - q}V${q}Q0 0 ${q} 0Z`;
  switch (kind) {
    case 'start': return box(Math.min(32, m));
    case 'end': return box(m);
    case 'condition': return `M24 0H${w - 24}Q${w - 18} 0 ${w - 15} 6L${w - 2} ${m - 5}Q${w} ${m} ${w - 2} ${m + 5}L${w - 15} ${h - 6}Q${w - 18} ${h} ${w - 24} ${h}H24Q18 ${h} 15 ${h - 6}L2 ${m + 5}Q0 ${m} 2 ${m - 5}L15 6Q18 0 24 0Z`;
    case 'task': return `M${r} 0H${w - 26}L${w} 26V${h - r}Q${w} ${h} ${w - r} ${h}H${r}Q0 ${h} 0 ${h - r}V${r}Q0 0 ${r} 0Z M${w - 26} 0V${26 - 8}Q${w - 26} 26 ${w - 18} 26H${w}`;
    case 'wait': return `M${r} 0H${w - r}Q${w} 0 ${w} ${r}V${m - 11}A11 11 0 0 0 ${w} ${m + 11}V${h - r}Q${w} ${h} ${w - r} ${h}H${r}Q0 ${h} 0 ${h - r}V${m + 11}A11 11 0 0 0 0 ${m - 11}V${r}Q0 0 ${r} 0Z`;
    case 'action': return box(6);
    default: return box(r);
  }
}
