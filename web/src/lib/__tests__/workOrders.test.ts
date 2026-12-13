import { describe, expect, it } from 'vitest'
import { canReview } from '../workOrders'

describe('canReview', () => {
  const completedWo = {
    status: 'completed',
    assigned_to_technician_id: 'user-tech-1',
  }

  it('returns false when userId equals assigned_to_technician_id', () => {
    expect(canReview(completedWo, 'user-tech-1', 'MAINTENANCE_SUPERVISOR')).toBe(false)
    expect(canReview(completedWo, 'user-tech-1')).toBe(false)
  })

  it('returns true for a different supervisor on completed or verified WOs', () => {
    expect(canReview(completedWo, 'user-sup-2', 'MAINTENANCE_SUPERVISOR')).toBe(true)
    expect(canReview(completedWo, 'user-sup-2', 'PRODUCTION_SUPERVISOR')).toBe(false)
    expect(
      canReview({ ...completedWo, status: 'verified' }, 'user-sup-2', 'PRODUCTION_SUPERVISOR'),
    ).toBe(true)
  })

  it('returns false for non-reviewable statuses or non-supervisor roles', () => {
    expect(
      canReview({ ...completedWo, status: 'inProgress' }, 'user-sup-2', 'MAINTENANCE_SUPERVISOR'),
    ).toBe(false)
    expect(canReview(completedWo, 'user-op-3', 'OPERATOR')).toBe(false)
  })
})
