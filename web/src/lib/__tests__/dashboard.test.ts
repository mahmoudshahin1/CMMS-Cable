import { describe, expect, it } from 'vitest'
import {
  countPmThisWeek,
  isOrderOverdue,
  sortOpenWorkOrders,
  countMachineGroups,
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
  it('puts every status in one of the groups', () => {
    const machines = ['running', 'partial', 'idle', 'preventiveMaintenance', 'offline', 'underRepair', 'downtimeProcess', 'downtimeMaintenance', 'down'].map((status) => ({ status }))
    expect(countMachineGroups(machines)).toEqual({ running: 1, partial: 1, idle: 3, repair: 1, down: 3 })
  })

})

describe('workStage', () => {
  it('follows the report from new to closed', () => {
    expect(['open', 'assigned', 'inProgress', 'pendingParts', 'completed', 'verified', 'verifiedClosed'].map(workStage))
      .toEqual(['new', 'active', 'active', 'active', 'waiting', 'waiting', 'closed'])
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
