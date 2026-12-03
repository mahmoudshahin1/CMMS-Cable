import { describe, expect, it } from 'vitest'
import { statusLabel } from '../workOrders'

describe('workOrders helpers smoke test', () => {
  it('returns a non-empty Arabic label for pendingParts', () => {
    const label = statusLabel('pendingParts', 'ar')
    expect(label).toBeTruthy()
    expect(label).not.toBe('pendingParts')
  })
})
