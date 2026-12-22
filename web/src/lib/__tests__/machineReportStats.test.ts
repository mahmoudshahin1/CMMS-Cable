import { describe, expect, it } from 'vitest'
import type { MachineReportRow } from '../machineReports'
import { fillDays, fmtDuration, runningPercent, splitOf, stoppedMachines, summarize, unexplainedStops } from '../machineReportStats'

const row = (over: Partial<MachineReportRow>): MachineReportRow => ({
  machine_id: over.code ?? 'M1', code: 'M1', name: '', department: 'drawing', status: 'running',
  calendar_hours: 100, running_hours: 100, downtime_hours: 0, breakdown_count: 0, mechanical_count: 0, electrical_count: 0,
  both_count: 0, internal_stop_hours: 0, internal_stop_count: 0, finished_count: 0, finished_hours: 0, ...over,
})

describe('machine report stats', () => {
  it('splits the clock into running, breakdown and other without counting an hour twice', () => {
    // 20 h breakdown and 10 h internal stop that overlap by 5 h: only 25 h were lost.
    const split = splitOf(row({ running_hours: 75, downtime_hours: 20, internal_stop_hours: 10 }))
    expect(split).toEqual({ running: 75, breakdown: 20, other: 5 })
    expect(runningPercent(split)).toBe(75)
  })

  it('does not turn rounding leftovers into a stop', () => {
    expect(splitOf(row({ calendar_hours: 511.27, running_hours: 501.25, downtime_hours: 10.01 })).other).toBe(0)
  })

  it('never shows 100% when some time was lost', () => {
    expect(runningPercent({ running: 9999, breakdown: 2, other: 0 })).toBe(99)
    expect(runningPercent({ running: 9999, breakdown: 0, other: 0 })).toBe(100)
    expect(runningPercent({ running: 0, breakdown: 0, other: 0 })).toBe(0)
  })

  it('reports averages only when there is something to average', () => {
    expect(summarize([row({})])).toMatchObject({ repairHours: null, hoursBetween: null })
    const s = summarize([
      row({ code: 'A', running_hours: 90, downtime_hours: 10, breakdown_count: 2, mechanical_count: 1, finished_count: 2, finished_hours: 10 }),
      row({ code: 'B', status: 'underRepair' }),
    ])
    expect(s).toMatchObject({ breakdowns: 2, mechanical: 1, unspecified: 1, stoppedNow: 1, repairHours: 5, hoursBetween: 95 })
  })

  it('lists the most stopped first and flags stopped machines nobody reported', () => {
    const rows = [
      row({ code: 'A', running_hours: 90, downtime_hours: 10 }),
      row({ code: 'B', running_hours: 50, downtime_hours: 50 }),
      row({ code: 'C', status: 'downtimeMaintenance' }),
      row({ code: 'D' }),
    ]
    expect(stoppedMachines(rows).map((r) => r.code)).toEqual(['B', 'A'])
    expect(unexplainedStops(rows).map((r) => r.code)).toEqual(['C'])
  })

  it('fills days without stops and adds departments of the same day', () => {
    const days = fillDays([
      { day: '2026-12-31', department: 'a', breakdown_hours: 3, other_hours: 1 },
      { day: '2026-12-31', department: 'b', breakdown_hours: 2, other_hours: 0 },
    ], '2026-12-30', '2027-01-01')
    expect(days).toEqual([
      { day: '2026-12-30', breakdown: 0, other: 0 },
      { day: '2026-12-31', breakdown: 5, other: 1 },
      { day: '2027-01-01', breakdown: 0, other: 0 },
    ])
  })

  it('writes a length of time in a readable unit', () => {
    expect(fmtDuration(0.5, 'en')).toBe('30 min')
    expect(fmtDuration(4.25, 'en')).toBe('4.3 h')
    expect(fmtDuration(240, 'en')).toBe('10 days')
  })
})
