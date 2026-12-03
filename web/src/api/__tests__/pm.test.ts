import { describe, expect, it } from 'vitest'
import { canEditPmTemplates, nextDueAt, validateItem } from '../pm'

describe('validateItem', () => {
  it('accepts a valid numeric item with min < max', () => {
    expect(
      validateItem({
        label_ar: 'حرارة الموتور',
        label_en: 'Motor temperature',
        item_type: 'numeric',
        unit: '°C',
        min_value: 20,
        max_value: 50,
        is_required: true,
      }),
    ).toBeNull()
  })

  it('accepts a valid numeric item with min === max', () => {
    expect(
      validateItem({
        label_ar: 'جهد التغذية',
        label_en: 'Supply voltage',
        item_type: 'numeric',
        unit: 'V',
        min_value: 380,
        max_value: 380,
        is_required: true,
      }),
    ).toBeNull()
  })

  it('rejects a numeric item with min > max', () => {
    expect(
      validateItem({
        label_ar: 'حرارة الموتور',
        label_en: 'Motor temperature',
        item_type: 'numeric',
        unit: '°C',
        min_value: 60,
        max_value: 50,
        is_required: true,
      }),
    ).toBe('min_gt_max')
  })

  it('rejects a numeric item missing min or max', () => {
    expect(
      validateItem({
        label_ar: 'ضغط الزيت',
        label_en: 'Oil pressure',
        item_type: 'numeric',
        unit: 'bar',
        min_value: null,
        max_value: 6,
        is_required: true,
      }),
    ).toBe('bounds_required')
  })

  it('accepts a pass_fail item without min/max', () => {
    expect(
      validateItem({
        label_ar: 'حالة السيور',
        label_en: 'Belt condition',
        item_type: 'pass_fail',
        unit: null,
        min_value: null,
        max_value: null,
        is_required: true,
      }),
    ).toBeNull()
  })

  it('rejects an item with blank Arabic or English label', () => {
    expect(
      validateItem({
        label_ar: '   ',
        label_en: 'Belt condition',
        item_type: 'pass_fail',
        unit: null,
        min_value: null,
        max_value: null,
        is_required: true,
      }),
    ).toBe('label_required')
  })
})

describe('canEditPmTemplates', () => {
  it('allows admin, maintenance supervisor, supervisor, and plant manager', () => {
    expect(canEditPmTemplates('ADMIN')).toBe(true)
    expect(canEditPmTemplates('MAINTENANCE_SUPERVISOR')).toBe(true)
    expect(canEditPmTemplates('PLANT_MANAGER')).toBe(true)
    expect(canEditPmTemplates('maintenance_supervisor')).toBe(true)
  })

  it('denies production supervisor, operator, and technician', () => {
    expect(canEditPmTemplates('PRODUCTION_SUPERVISOR')).toBe(false)
    expect(canEditPmTemplates('OPERATOR')).toBe(false)
    expect(canEditPmTemplates('MAINTENANCE_TECH')).toBe(false)
  })
})

describe('nextDueAt', () => {
  it('adds frequency_days to last_generated_at', () => {
    expect(nextDueAt('2026-12-10T20:25:00.000Z', 7)).toBe('2026-12-17T20:25:00.000Z')
    expect(nextDueAt('2026-12-10T00:00:00.000Z', 30)).toBe('2027-01-09T00:00:00.000Z')
  })

  it('returns null when last_generated_at is null or invalid or frequency <= 0', () => {
    expect(nextDueAt(null, 7)).toBeNull()
    expect(nextDueAt('not-a-date', 7)).toBeNull()
    expect(nextDueAt('2026-12-10T20:25:00.000Z', 0)).toBeNull()
  })
})
