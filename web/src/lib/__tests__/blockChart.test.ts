import { describe, expect, it } from 'vitest'
import { blockFaces } from '../blockChart'

describe('blockFaces', () => {
  it('keeps the front face exactly as tall as the value', () => {
    const front = blockFaces(10, 40, 12, 100, 5).find((f) => f.key === 'front')!
    expect(front.points).toEqual([[10, 40], [22, 40], [22, 100], [10, 100]])
  })
  it('has no lid when another block stands on it', () => {
    expect(blockFaces(0, 0, 10, 10, 4, false).map((f) => f.key)).toEqual(['side', 'front'])
  })
})
