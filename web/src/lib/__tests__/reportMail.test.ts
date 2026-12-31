import { existsSync, readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { reportHtml, type ReportData } from '../reportMail'

const data: ReportData = {
  name: '<b>Ali</b>', day: '2026-12-21', internal: true,
  machines: [{ code: 'DR01', name: 'Line', department: 'السحب', status: 'running', running: 92, breakdown_hours: 2, breakdowns: 1, internal_hours: 0 }, { code: 'DR02', name: 'Line', department: 'السحب', status: 'running', running: 100, breakdown_hours: 0, breakdowns: 0, internal_hours: 0 }],
  stops: [{ order: 'DR01-004', code: 'DR01', title: '<script>x</script>', kind: 'mechanical', hours: 2, technician: '', open: false }], open: [],
}
describe('morning e-mail', () => {
  it('lists what stopped and never runs what people typed', () => {
    const html = reportHtml(data, 'javascript:alert(1)')
    expect(html).toContain('DR01-004')
    expect(html).toContain('باقي الماكينات (1)')
    expect(html).not.toContain('<script>')
    expect(html).not.toContain('<b>Ali')
    expect(html).not.toContain('javascript:')
  })
  it('says the cause under the stop, escaped, and nothing when there is none', () => {
    const html = reportHtml({ ...data, stops: [{ ...data.stops[0]!, cause: 'سير <مقطوع>' }] })
    expect(html).toContain('السبب: سير &lt;مقطوع&gt;')
    expect(reportHtml(data)).not.toContain('السبب:')
  })
  it('is the same file the server sends from', () => {
    const server = resolve(process.cwd(), '../supabase/functions/daily-report/html.ts')
    if (existsSync(server)) expect(readFileSync(resolve(process.cwd(), 'src/lib/reportMail.ts'), 'utf8').replace(/\r/g, '')).toBe(readFileSync(server, 'utf8').replace(/\r/g, ''))
  })
})
