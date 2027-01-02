import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

type Row = { event_id: string; machine_id: string; kind: string; started_at: string; ended_at: string | null }
const START = Date.UTC(2026, 11, 20)
/** `together` of them begin at every moment, so an answer can end in the middle of them. */
const stops = (n: number, together = 3): Row[] => Array.from({ length: n }, (_, i) => {
  const at = START - Math.floor(i / together) * 60_000
  return { event_id: `e${i}`, machine_id: 'm', kind: 'mechanical', started_at: new Date(at).toISOString(), ended_at: new Date(at + 5_400_000).toISOString() }
})
let all: Row[] = []
vi.mock('../../api/supabase', () => ({
  supabase: {
    // As rpc_stop_events answers: the newest first, a thousand at most, hours cut to what was asked for.
    rpc: async (_: string, p: { p_from: string; p_to: string; p_before?: string }) => {
      const rows = all.filter((e) => e.started_at < p.p_to && e.started_at <= (p.p_before ?? '9') && (e.ended_at ?? '9') >= p.p_from).slice(0, 1000)
      const end = (e: Row) => Math.min(e.ended_at ? Date.parse(e.ended_at) : Infinity, Date.parse(p.p_to), Date.now())
      return { data: rows.map((e) => ({ ...e, hours: Math.round((end(e) - Math.max(Date.parse(e.started_at), Date.parse(p.p_from))) / 36_000) / 100 })), error: null }
    },
  },
}))
import { fetchReportStops } from '../stopReport'

const from = new Date('2026-12-01T00:00:00Z')
const to = new Date('2027-01-01T00:00:00Z')

describe('a period with more stops than the server sends at once', () => {
  beforeEach(() => vi.useFakeTimers({ now: new Date('2027-01-02T00:00:00Z'), toFake: ['Date'] }))
  afterEach(() => vi.useRealTimers())

  it('comes whole, each stop once and with its full hours', async () => {
    all = stops(2300)
    all.push({ event_id: 'open', machine_id: 'x', kind: 'mechanical', started_at: '2026-11-30T12:00:00Z', ended_at: null })
    const { events, more } = await fetchReportStops(from, to)
    expect(more).toBe(false)
    expect(events.map((e) => e.event_id)).toEqual(all.map((e) => e.event_id))
    expect(new Set(events.slice(0, -1).map((e) => e.hours))).toEqual(new Set([1.5]))
    expect(events.at(-1)!.hours).toBe(31 * 24) // Still stopped, and since before the period.
  })
  it('says there are more only when something is missing', async () => {
    all = stops(1000)
    expect(await fetchReportStops(from, to)).toMatchObject({ more: false, events: { length: 1000 } })
    all = stops(5000)
    expect(await fetchReportStops(from, to)).toMatchObject({ more: false, events: { length: 5000 } })
    all = stops(9000)
    expect(await fetchReportStops(from, to)).toMatchObject({ more: true, events: { length: 5000 } })
    all = stops(2500, 1200) // More at one moment than can be asked for.
    expect((await fetchReportStops(from, to)).more).toBe(true)
  })
})
