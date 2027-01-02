import { describe, expect, it } from 'vitest'
import type { MachineReportRow } from '../machineReports'
import type { StopEvent } from '../stopReport'
import { internalNote, limitNote } from '../reportNotes'
import { noChoices } from '../stopChoices'
import { excelSheets, reportFile, type ReportInput } from '../stopReportFile'
import { internalCauses, internalShifts, internalView, stopCount, stopSections } from '../stopSections'

const event = (over: Partial<StopEvent>): StopEvent => ({
  event_id: 'e', work_order_id: 'w', work_order_code: 'DR01-007', machine_id: 'm1', code: 'DR01', name: 'Drawing 1', department: 'drawing', kind: 'mechanical',
  title: 'bearing', cause: 'worn', action_taken: 'replaced', technician: 'Ali', status: 'completed',
  started_at: '2026-12-01T08:00:00Z', ended_at: '2026-12-01T10:00:00Z', hours: 2, ...over,
})
const stop = (over: Partial<StopEvent>) => event({ work_order_id: null, work_order_code: null, kind: 'internal', title: 'Size change', cause: 'internal', action_taken: '', technician: '', ...over })
const period = { from: new Date('2026-12-01T00:00:00Z'), to: new Date('2026-12-02T00:00:00Z'), fromDate: '2026-12-01', toDate: '2026-12-01' }
const shifts = { shift1: '07:30', shift2: '15:30', shift3: '23:30' }
const machine = (over: Partial<MachineReportRow>): MachineReportRow => ({
  machine_id: 'm1', code: 'DR01', name: 'Drawing 1', department: 'drawing', status: 'running', calendar_hours: 24, running_hours: 20, downtime_hours: 2, breakdown_count: 1,
  mechanical_count: 1, electrical_count: 0, both_count: 0, internal_stop_hours: 2, internal_stop_count: 1, finished_count: 1, finished_hours: 2, ...over,
})

describe('who is shown internal stops', () => {
  it('engineers and managers all, production its own departments, the others none', () => {
    expect(internalView('MAINTENANCE_ENGINEER', ['a', 'b'], [])).toBe('all')
    expect(internalView('PRODUCTION_ENGINEER', ['a'], ['a', 'c'])).toBe('all')
    expect(internalView('PRODUCTION_ENGINEER', ['a', 'b'], ['a'])).toBe('some')
    expect(internalView('PRODUCTION_ENGINEER', ['b'], ['a'])).toBe('none')
    expect(internalView('MAINTENANCE_SUPERVISOR', ['a'], ['a'])).toBe('none')
  })
})

describe('stopSections', () => {
  it('gives each type its own count, hours and stops', () => {
    const list = [event({}), event({ event_id: '2', kind: 'electrical', machine_id: 'm2' }), stop({ event_id: '3' }), event({ event_id: '4' })]
    expect(stopSections(list, period, 'all').map((s) => [s.kind, s.events.map((e) => e.event_id), s.hours])).toEqual([
      ['mechanical', ['e', '4'], 2], ['electrical', ['2'], 2], ['internal', ['3'], 2],
    ])
  })
  it('says none where that is true, and leaves internal stops out where a zero would not be', () => {
    expect(stopSections([], period, 'all').map((s) => s.kind)).toEqual(['mechanical', 'electrical', 'internal'])
    expect(stopSections([], period, 'none').map((s) => s.kind)).toEqual(['mechanical', 'electrical'])
  })
  it('loses no stop, whatever its type', () => {
    expect(stopSections([event({ kind: 'mechanical_electrical' }), event({ kind: 'unspecified' })], period, 'all').map((s) => s.events.length)).toEqual([0, 0, 1, 0, 1])
  })
})

describe('internal stops', () => {
  const list = [stop({}), stop({ title: ' Size change ', machine_id: 'm2' }), stop({ title: 'Break', machine_id: 'm3', ended_at: '2026-12-01T08:30:00Z' }), stop({ title: '', machine_id: 'm4', shift: 'shift3', shift_day: '2026-11-30' })]
  it('are added up by cause, the longest first', () => {
    expect(internalCauses(list, period, 'en')).toEqual([{ label: 'Size change', count: 2, hours: 4 }, { label: 'No cause given', count: 1, hours: 2 }, { label: 'Break', count: 1, hours: 0.5 }])
  })
  it('are added up by the shift they were logged on, or the one their clock time falls in', () => {
    expect(internalShifts(list, period, shifts, 'en').map((g) => [g.label, g.count])).toEqual([['Morning shift', 3], ['Night shift', 1]])
  })
  it('are counted in words', () => {
    expect([0, 1, 2, 3, 10, 11].map((n) => stopCount(n, 'ar'))).toEqual(['0 توقف', 'توقف واحد', 'توقفين', '3 توقفات', '10 توقفات', '11 توقف'])
  })
})

describe('the Excel file', () => {
  const list = [
    event({}), event({ event_id: 'x', kind: 'electrical', machine_id: 'm2', code: 'DR02' }),
    stop({ shift: 'shift3', shift_day: '2026-11-30' }), stop({ event_id: 'c', title: 'Break', started_at: '2026-12-01T00:00:00Z', ended_at: '2026-12-01T01:00:00Z', hours: 1 }),
  ]
  const file = (over: Partial<ReportInput> = {}) => excelSheets(reportFile({
    all: list, choices: noChoices(), context: { locale: 'en', shifts, names: {} }, machineNames: {}, narrowed: false,
    sections: stopSections(list, period, 'all'), machines: [machine({}), machine({ machine_id: 'm2', code: 'DR02' }), machine({ machine_id: 'm9', code: 'DR09', running_hours: 24, downtime_hours: 0 })],
    period, scope: 'All', note: '', limit: '', seesInternal: () => true, departmentName: (code) => code, ...over,
  }))
  const named = (sheets: ReturnType<typeof file>, name: string) => sheets.find((s) => s.name === name)!.rows

  it('has a sheet for each type between the summary and the machines', () => {
    expect(file().map((s) => s.name)).toEqual(['Summary', 'Mechanical', 'Electrical', 'Internal stops', 'By machine', 'By shift', 'By operator', 'By maintenance person'])
    expect(named(file(), 'Electrical').slice(0, 3)).toEqual([['Electrical'], ['Count', 1], ['Hours', 2]])
    for (const name of ['Mechanical', 'Internal stops']) expect(new Set(named(file(), name).slice(4).map((r) => r.length)).size).toBe(1)
  })
  it('adds the types up, and the internal stops by cause and shift, on the summary', () => {
    const rows = named(file(), 'Summary')
    expect(rows).toContainEqual(['Mechanical', 1, 2])
    expect(rows).toContainEqual(['Total', 4, 5]) // The night stop and the breakdown overlap on one machine.
    expect(rows).toContainEqual(['Break', 1, 1])
    expect(rows).toContainEqual(['Night shift', 2, 3])
  })
  it('writes the shift, not a made-up clock time, for a stop logged without one', () => {
    const [, byShift, byClock] = named(file(), 'Internal stops').slice(4)
    expect(byShift!.slice(3, 8)).toEqual(['Size change', 'Night shift', '2026-11-30', '', ''])
    // Two in the morning still belongs to the night that began the day before.
    expect(byClock!.slice(3, 8)).toEqual(['Break', 'Night shift', '2026-11-30', '2026-12-01 02:00', '2026-12-01 03:00'])
  })
  it('gives each machine its count and hours of every type', () => {
    const rows = named(file(), 'By machine')
    expect(rows[1]).toEqual(['DR01', 'Drawing 1', 'drawing', 83, 1, 2, 0, 0, 2, 3, 4])
    expect(rows).toHaveLength(3) // Not the machine that never stopped.
  })
  it('leaves the internal stops of a machine empty, not zero, where they are not shown', () => {
    const sheets = file({ note: internalNote('some', true, 'en'), seesInternal: (d) => d === 'drawing', machines: [machine({}), machine({ machine_id: 'm2', code: 'ST02', department: 'stranding' })] })
    const rows = named(sheets, 'By machine')
    expect(rows.find((r) => r[0] === 'ST02')!.slice(8, 10)).toEqual(['', ''])
    for (const name of ['Summary', 'Internal stops', 'By machine']) expect(named(sheets, name).some((r) => String(r[1]).includes('your departments only')), name).toBe(true)
  })
  it('of one type holds that type only, without a total', () => {
    const sheets = file({ sections: stopSections(list, period, 'all').filter((s) => s.kind === 'electrical') })
    expect(sheets.map((s) => s.name)).toEqual(['Summary', 'Electrical', 'By machine', 'By shift', 'By operator', 'By maintenance person'])
    expect(sheets[2]!.rows.map((r) => r[0])).toEqual(['Machine', 'DR02'])
    expect(sheets[0]!.rows.some((r) => r[0] === 'Total')).toBe(false)
  })
  it('with types picked lists only the machines and hours of those types', () => {
    const sheets = file({ choices: { ...noChoices(), kind: ['mechanical', 'electrical'] }, sections: stopSections(list, period, 'all').filter((s) => s.kind !== 'internal'), machines: [machine({}), machine({ machine_id: 'm2', code: 'DR02' }), machine({ machine_id: 'm9', code: 'DR09' })] })
    const rows = named(sheets, 'By machine')
    expect(rows[0]).not.toContain('Running %')
    expect(rows.slice(1).map((r) => [r[0], r.at(-1)])).toEqual([['DR01', 2], ['DR02', 2]])
  })
  it('says what is missing from it', () => {
    const rows = named(file({ note: internalNote('none', false, 'en'), limit: limitNote(5000, 'en'), sections: stopSections([event({})], period, 'none') }), 'Summary')
    expect(rows.some((r) => r[0] === 'Internal stops' && String(r[1]).includes('not shown'))).toBe(true)
    expect(rows.some((r) => r[0] === 'Note')).toBe(true)
    for (const s of file({ limit: 'short' })) expect(s.rows.some((r) => r[0] === 'Note'), s.name).toBe(true)
    expect(file().some((s) => s.rows.some((r) => r[0] === 'Note'))).toBe(false)
  })
})
