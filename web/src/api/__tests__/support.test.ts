import { describe, expect, it, vi } from 'vitest'
import { createTicket, listInbox } from '../support'

describe('web support API', () => {
  it('createTicket rejects complaint without category before calling Supabase', async () => {
    const fromSpy = vi.fn()
    const mockClient = { from: fromSpy }

    await expect(
      createTicket(
        {
          kind: 'complaint',
          subject: 'Broken safety guard',
          body: 'Line 2 needs attention',
        },
        mockClient,
      ),
    ).rejects.toThrow('category_required')

    expect(fromSpy).not.toHaveBeenCalled()
  })

  it('listInbox builds the expected filtered query on v_support_inbox', async () => {
    const calls: Array<[string, ...unknown[]]> = []
    const chain = {
      select: (...args: unknown[]) => {
        calls.push(['select', ...args])
        return chain
      },
      eq: (...args: unknown[]) => {
        calls.push(['eq', ...args])
        return chain
      },
      or: (...args: unknown[]) => {
        calls.push(['or', ...args])
        return chain
      },
      order: (...args: unknown[]) => {
        calls.push(['order', ...args])
        return Promise.resolve({ data: [], error: null })
      },
    }
    const mockClient = {
      from: (table: string) => {
        calls.push(['from', table])
        return chain
      },
    }

    const rows = await listInbox(
      { kind: 'complaint', status: 'open', q: 'safety' },
      mockClient,
    )

    expect(rows).toEqual([])
    expect(calls).toEqual([
      ['from', 'v_support_inbox'],
      ['select', '*'],
      ['eq', 'kind', 'complaint'],
      ['eq', 'status', 'open'],
      ['or', 'subject.ilike.%safety%,body.ilike.%safety%,full_name.ilike.%safety%'],
      ['order', 'created_at', { ascending: false }],
    ])
  })
})
