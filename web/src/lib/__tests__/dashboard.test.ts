import { describe, expect, it } from 'vitest'
import {
  countPmThisWeek,
  formatMtbfHours,
  formatMttrMinutes,
  isOrderOverdue,
  sortOpenWorkOrders,
  countMachineGroups,
  stopsByDepartment,
  workStage,
  type OpenWorkOrderRow,
} from '../dashboard'

describe('sortOpenWorkOrders', () => {
  const nowMs = Date.parse('2026-12-05T12:00:00Z')

  const mk = (overrides: Partial<OpenWorkOrderRow>): OpenWorkOrderRow => ({
    id: overrides.id ?? 'wo-1',
    code: overrides.code ?? 'DR01-001',
    title: overrides.title ?? 'WO',
    status: overrides.status ?? 'open',
    priority: overrides.priority ?? 'medium',
    due_at: overrides.due_at ?? '2026-12-06T12:00:00Z',
    created_at: overrides.created_at ?? '2026-12-04T12:00:00Z',
    machine: overrides.machine ?? null,
  })

  it('orders critical before high before medium before low', () => {
    const sorted = sortOpenWorkOrders(
      [
        mk({ id: 'low', priority: 'low' }),
        mk({ id: 'high', priority: 'high' }),
        mk({ id: 'crit', priority: 'critical' }),
        mk({ id: 'med', priority: 'medium' }),
      ],
      nowMs,
    )
    expect(sorted.map((w) => w.id)).toEqual(['crit', 'high', 'med', 'low'])
  })

  it('orders overdue first within the same priority, then by status and earliest due_at', () => {
    const sorted = sortOpenWorkOrders(
      [
        mk({ id: 'future-open', priority: 'high', status: 'open', due_at: '2026-12-07T12:00:00Z' }),
        mk({ id: 'overdue-inprog', priority: 'high', status: 'inProgress', due_at: '2026-12-05T10:00:00Z' }),
        mk({ id: 'overdue-open', priority: 'high', status: 'open', due_at: '2026-12-05T11:00:00Z' }),
        mk({ id: 'soon-open', priority: 'high', status: 'open', due_at: '2026-12-06T08:00:00Z' }),
      ],
      nowMs,
    )
    expect(sorted.map((w) => w.id)).toEqual([
      'overdue-open',
      'overdue-inprog',
      'soon-open',
      'future-open',
    ])
  })

  it('detects overdue accurately', () => {
    expect(isOrderOverdue(mk({ due_at: '2026-12-05T11:59:59Z' }), nowMs)).toBe(true)
    expect(isOrderOverdue(mk({ due_at: '2026-12-05T12:00:00Z' }), nowMs)).toBe(false)
    expect(isOrderOverdue(mk({ status: 'completed', due_at: '2026-12-01T00:00:00Z' }), nowMs)).toBe(false)
  })
})

describe('machine groups', () => {
  it('puts every status in one of the four groups', () => {
    const machines = ['running', 'idle', 'preventiveMaintenance', 'offline', 'underRepair', 'downtimeProcess', 'downtimeMaintenance', 'down'].map((status) => ({ status }))
    expect(countMachineGroups(machines)).toEqual({ running: 1, idle: 3, repair: 1, down: 3 })
  })

  it('lists departments with the most stopped machines first', () => {
    expect(stopsByDepartment([
      { status: 'running', department: 'ccv' },
      { status: 'underRepair', department: 'drawing' },
      { status: 'downtimeMaintenance', department: 'drawing' },
      { status: 'running', department: 'armouring' },
    ])).toEqual([
      { code: 'drawing', stopped: 2, total: 2 },
      { code: 'armouring', stopped: 0, total: 1 },
      { code: 'ccv', stopped: 0, total: 1 },
    ])
  })
})

describe('workStage', () => {
  it('follows the report from new to closed', () => {
    expect(['open', 'assigned', 'inProgress', 'pendingParts', 'completed', 'verified', 'verifiedClosed'].map(workStage))
      .toEqual(['new', 'active', 'active', 'active', 'waiting', 'waiting', 'closed'])
  })
})

describe('MTBF / MTTR formatters', () => {
  it('formats MTBF to 1 decimal and returns em-dash when null', () => {
    expect(formatMtbfHours(null, 'en')).toBe('—')
    expect(formatMtbfHours(1079.5, 'en')).toBe('1079.5 h')
    expect(formatMtbfHours(120, 'ar')).toBe('120.0 ساعة')
  })

  it('formats MTTR in minutes and returns em-dash when null', () => {
    expect(formatMttrMinutes(null, 'en')).toBe('—')
    expect(formatMttrMinutes(34.6, 'en')).toBe('35 min')
    expect(formatMttrMinutes(30, 'ar')).toBe('30 دقيقة')
  })
})

describe('countPmThisWeek', () => {
  // Tuesday 2026-12-08 in Africa/Cairo -> current Sat-Fri week is Sat 2026-12-05 00:00+02:00 .. Sat 2026-12-12 00:00+02:00
  const now = new Date('2026-12-08T10:00:00+02:00')

  it('excludes completed, verified, and verifiedClosed PMs due this week', () => {
    expect(
      countPmThisWeek(
        [
          { status: 'open', due_at: '2026-12-09T10:00:00+02:00', type: 'preventive' },
          { status: 'completed', due_at: '2026-12-09T10:00:00+02:00', type: 'preventive' },
          { status: 'verified', due_at: '2026-12-09T10:00:00+02:00', type: 'preventive' },
          { status: 'verifiedClosed', due_at: '2026-12-09T10:00:00+02:00', type: 'preventive' },
        ],
        now,
      ),
    ).toBe(1)
  })

  it('includes PM due this Friday and excludes PM due next Saturday (Cairo Sat-Fri week)', () => {
    expect(
      countPmThisWeek(
        [
          { status: 'open', due_at: '2026-12-05T00:00:00+02:00', type: 'preventive' }, // this Saturday start -> included
          { status: 'assigned', due_at: '2026-12-11T23:59:59+02:00', type: 'preventive' }, // this Friday end -> included
          { status: 'open', due_at: '2026-12-12T00:00:00+02:00', type: 'preventive' }, // next Saturday -> excluded
          { status: 'open', due_at: '2026-12-04T23:59:59+02:00', type: 'preventive' }, // last Friday -> excluded
        ],
        now,
      ),
    ).toBe(2)
  })
})
