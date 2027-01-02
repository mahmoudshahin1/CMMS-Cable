import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

const all = Array.from({ length: 2300 }, (_, i) => ({
  // Three begin at every moment, so a page can end in the middle of them.
  event_id: `e${i}`, machine_id: 'm', kind: 'mechanical', started_at: new Date(Date.UTC(2026, 11, 20) - Math.floor(i / 3) * 600_000).toISOString(),
  ended_at: new Date(Date.UTC(2026, 11, 20) - Math.floor(i / 3) * 600_000 + 5_400_000).toISOString(),
}))
const calls: string[] = []
vi.mock('../../api/supabase', () => ({
  supabase: {
    rpc: async (_: string, p: { p_from: string; p_to: string }) => {
      calls.push(p.p_to)
      const rows = all.filter((e) => e.started_at < p.p_to).slice(0, 1000)
      return { data: rows.map((e) => ({ ...e, hours: (Math.min(Date.parse(e.ended_at), Date.parse(p.p_to)) - Date.parse(e.started_at)) / 3_600_000 })), error: null }
    },
  },
}))
import { fetchStopEvents } from '../stopReport'

describe('a period with more stops than the server sends at once', () => {
  beforeEach(() => vi.useFakeTimers({ now: new Date('2027-01-02T00:00:00Z'), toFake: ['Date'] }))
  afterEach(() => vi.useRealTimers())
  it('comes whole, each stop once and with its full hours', async () => {
    const got = await fetchStopEvents(new Date('2026-12-01T00:00:00Z'), new Date('2027-01-01T00:00:00Z'))
    expect(calls).toHaveLength(3)
    expect(got.map((e) => e.event_id)).toEqual(all.map((e) => e.event_id))
    expect(new Set(got.map((e) => e.hours))).toEqual(new Set([1.5]))
  })
})
