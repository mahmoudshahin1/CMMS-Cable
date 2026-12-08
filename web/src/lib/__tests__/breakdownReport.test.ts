import { describe, expect, it } from 'vitest'
import {
  computePresetRange,
  dateInputsToRange,
  reportToExcelSheets,
  type BreakdownReport,
} from '../breakdownReport'

describe('breakdownReport', () => {
  it('computes daily, weekly (Sat-Fri), and monthly Cairo presets', () => {
    const sample = new Date('2026-12-08T10:00:00Z') // Tue Dec 8, 2026
    const daily = computePresetRange('daily', sample)
    expect(daily.fromDate).toBe('2026-12-08')
    expect(daily.toDate).toBe('2026-12-08')
    expect(daily.to.getTime() - daily.from.getTime()).toBe(86_400_000)

    const weekly = computePresetRange('weekly', sample)
    expect(weekly.fromDate).toBe('2026-12-05') // Saturday
    expect(weekly.toDate).toBe('2026-12-11') // Friday
    expect(weekly.to.getTime() - weekly.from.getTime()).toBe(7 * 86_400_000)

    const monthly = computePresetRange('monthly', sample)
    expect(monthly.fromDate).toBe('2026-12-01')
    expect(monthly.toDate).toBe('2026-12-31')
  })

  it('validates custom date inputs', () => {
    expect(dateInputsToRange('2026-12-10', '2026-12-08')).toBeNull()
    const valid = dateInputsToRange('2026-12-01', '2026-12-08')
    expect(valid).not.toBeNull()
    expect(valid!.to.getTime() - valid!.from.getTime()).toBe(8 * 86_400_000)
  })

  it('maps rpc_breakdown_report payload into 6 Excel sheets', () => {
    const sampleReport: BreakdownReport = {
      total_breakdowns: 4,
      mttr_minutes: 32.5,
      by_category: [{ category: 'electrical', count: 3 }],
      by_department: [{ department: 'drawing', count: 4, downtime_minutes: 130 }],
      by_department_category: [{ department: 'drawing', category: 'electrical', count: 3 }],
      top_failure_codes: [{ code: 'ELEC-MOTOR', name_ar: 'عطل موتور', name_en: 'Motor fault', category: 'electrical', count: 2 }],
      top_spare_parts: [{ part_code: 'BRG-6205', part_name: 'Bearing', quantity: 3, cost: 555 }],
    }

    const sheets = reportToExcelSheets(sampleReport, {
      categoryName: (c) => `cat:${c}`,
      departmentName: (d) => `dept:${d}`,
      locale: 'en',
    })

    expect(sheets.map((s) => s.name)).toEqual([
      'Summary',
      'By Category',
      'By Department',
      'Dept x Category',
      'Top Failure Codes',
      'Top Spare Parts',
    ])
    expect(sheets[0].rows[0]).toEqual({ metric: 'total_breakdowns', value: 4 })
    expect(sheets[5].rows[0]).toEqual({ part_code: 'BRG-6205', part_name: 'Bearing', quantity: 3, cost: 555 })
  })
})
