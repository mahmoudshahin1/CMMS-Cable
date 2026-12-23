import type { MachineGroup } from './dashboard'

// The plant seen from above at an angle: a slab for each department and a block for each
// machine. Height says the same thing as colour (the taller, the worse), so a stopped
// machine stands out without relying on red alone.
export const UNIT = 21
const COS = 0.866
const SLAB = 5
const GAP = 0.13
export const HEIGHT: Record<MachineGroup, number> = { running: 7, partial: 12, idle: 7, repair: 17, down: 30 }
export const SHADES: Record<MachineGroup, { top: string; left: string; right: string }> = {
  running: { top: '#4CC79A', left: '#1F9D72', right: '#15785A' },
  idle: { top: '#FBC35A', left: '#DE9512', right: '#AE720B' },
  partial: { top: '#7FD3E0', left: '#1C93A8', right: '#0E6676' },
  repair: { top: '#B9A0EC', left: '#7C5CD6', right: '#573AAE' },
  down: { top: '#F6907F', left: '#F04E37', right: '#B93524' },
}
export type Solid = { top: string; left: string; right: string }
type P = [number, number]
const at = (x: number, y: number, z = 0): P => [(x - y) * UNIT * COS, (x + y) * UNIT * 0.5 - z]
const pts = (...p: P[]) => p.map(([x, y]) => `${x.toFixed(1)},${y.toFixed(1)}`).join(' ')

/** The three visible faces of a box standing on the slab. */
export function box(x: number, y: number, w: number, d: number, h: number, z = 0): Solid {
  const t = z + h
  return {
    top: pts(at(x, y, t), at(x + w, y, t), at(x + w, y + d, t), at(x, y + d, t)),
    left: pts(at(x, y + d, t), at(x + w, y + d, t), at(x + w, y + d, z), at(x, y + d, z)),
    right: pts(at(x + w, y, t), at(x + w, y + d, t), at(x + w, y + d, z), at(x + w, y, z)),
  }
}
export function layout(count: number): { cols: number; rows: number; viewBox: string; width: number; height: number; slab: Solid; cell: (i: number) => { x: number; y: number; size: number } } {
  const cols = Math.min(6, Math.max(1, Math.ceil(Math.sqrt(count * 1.7))))
  const rows = Math.max(1, Math.ceil(count / cols))
  const left = -rows * UNIT * COS
  const width = (cols + rows) * UNIT * COS
  const top = -HEIGHT.down
  const height = (cols + rows) * UNIT * 0.5 + SLAB - top
  return {
    cols, rows, width: width + 4, height: height + 4, viewBox: `${(left - 2).toFixed(1)} ${top - 2} ${(width + 4).toFixed(1)} ${(height + 4).toFixed(1)}`,
    slab: box(0, 0, cols, rows, SLAB, -SLAB),
    // Filled from the back so nearer blocks are drawn over the ones behind them.
    cell: (i) => ({ x: (i % cols) + GAP, y: Math.floor(i / cols) + GAP, size: 1 - GAP * 2 }),
  }
}
