import { describe, expect, it } from 'vitest'
import { BREAKDOWN_TYPES, breakdownTypeToCategories, canReview } from '../workOrders'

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

describe('BREAKDOWN_TYPES (Milestone D)', () => {
  it('has exactly 3 options and maps to failure_categories', () => {
    expect(BREAKDOWN_TYPES).toEqual(['mechanical', 'electrical', 'mechanical_electrical'])
    expect(breakdownTypeToCategories('mechanical')).toEqual(['mechanical'])
    expect(breakdownTypeToCategories('electrical')).toEqual(['electrical'])
    expect(breakdownTypeToCategories('mechanical_electrical')).toEqual(['mechanical', 'electrical'])
  })
})
