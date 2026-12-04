import { beforeEach, describe, expect, it, vi } from 'vitest'
import { KNOWN_TOUR_TARGETS, markTourDone, shouldAutoStart, tourStepsFor } from '../tour'

const ROLES = ['ADMIN', 'PLANT_MANAGER', 'MAINTENANCE_SUPERVISOR', 'SUPERVISOR', 'PRODUCTION_SUPERVISOR', 'UNKNOWN_ROLE']

describe('tourStepsFor', () => {
  it('gives every role 5–6 steps in both languages, with real text', () => {
    for (const role of ROLES) {
      for (const locale of ['ar', 'en'] as const) {
        const steps = tourStepsFor(role, locale)
        expect(steps.length, `${role}/${locale}`).toBeGreaterThanOrEqual(5)
        expect(steps.length, `${role}/${locale}`).toBeLessThanOrEqual(6)
        for (const step of steps) {
          expect(step.title.trim().length).toBeGreaterThan(2)
          expect(step.description.trim().length).toBeGreaterThan(10)
        }
      }
    }
  })

  it('Arabic is the Arabic copy, English is English', () => {
    expect(tourStepsFor('MAINTENANCE_SUPERVISOR', 'ar')[0].title).toMatch(/[؀-ۿ]/)
    expect(tourStepsFor('MAINTENANCE_SUPERVISOR', 'en')[0].title).not.toMatch(/[؀-ۿ]/)
  })

  it('every step points at a known data-tour target (AppShell or dashboard)', () => {
    for (const role of ROLES) {
      for (const step of tourStepsFor(role, 'en')) {
        expect(KNOWN_TOUR_TARGETS).toContain(step.target)
      }
    }
  })

  it('admin-only targets are only used for ADMIN', () => {
    for (const role of ROLES.filter((r) => r !== 'ADMIN')) {
      expect(tourStepsFor(role, 'en').map((s) => s.target)).not.toContain('nav-admin-inbox')
    }
    expect(tourStepsFor('ADMIN', 'en').map((s) => s.target)).toContain('nav-admin-inbox')
  })

  it('roles get role-specific tours', () => {
    const maint = tourStepsFor('MAINTENANCE_SUPERVISOR', 'en').map((s) => s.target)
    const prod = tourStepsFor('PRODUCTION_SUPERVISOR', 'en').map((s) => s.target)
    expect(maint).toContain('nav-pm')
    expect(prod).toContain('nav-downtime')
    expect(maint).not.toEqual(prod)
  })
})

describe('first-login auto start', () => {
  beforeEach(() => {
    const mem = new Map<string, string>()
    vi.stubGlobal('localStorage', { getItem: (k: string) => mem.get(k) ?? null, setItem: (k: string, v: string) => void mem.set(k, v) })
  })

  it('starts once per user, then never again for that user', () => {
    expect(shouldAutoStart('u1')).toBe(true)
    markTourDone('u1')
    expect(shouldAutoStart('u1')).toBe(false)
    expect(shouldAutoStart('u2')).toBe(true)
  })

  it('never auto-starts without a user, and survives broken storage', () => {
    expect(shouldAutoStart(null)).toBe(false)
    vi.stubGlobal('localStorage', { getItem: () => { throw new Error('blocked') }, setItem: () => { throw new Error('blocked') } })
    expect(shouldAutoStart('u3')).toBe(false)
    expect(() => markTourDone('u3')).not.toThrow()
  })
})
