import { describe, expect, it } from 'vitest'
import { box, HEIGHT, layout } from '../plantMap'

describe('plant map', () => {
  it('gives every machine its own place inside the slab', () => {
    for (const n of [1, 4, 14, 18, 40]) {
      const l = layout(n)
      const places = Array.from({ length: n }, (_, i) => l.cell(i))
      expect(new Set(places.map((p) => `${p.x},${p.y}`)).size).toBe(n)
      expect(places.every((p) => p.x + p.size <= l.cols && p.y + p.size <= l.rows)).toBe(true)
    }
  })
  it('stands a stopped machine taller than a running one, inside the picture', () => {
    expect(HEIGHT.down).toBeGreaterThan(HEIGHT.repair)
    expect(HEIGHT.repair).toBeGreaterThan(HEIGHT.running)
    const [, y] = box(0, 0, 1, 1, HEIGHT.down).top.split(' ')[0]!.split(',').map(Number)
    expect(y).toBeGreaterThanOrEqual(Number(layout(4).viewBox.split(' ')[1]))
  })
})
