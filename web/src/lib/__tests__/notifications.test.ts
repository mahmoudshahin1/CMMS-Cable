import { describe, expect, it } from 'vitest'
import { kindLabel, type NotificationRow, unreadCount } from '../notifications'

const row = (read: string | null): NotificationRow => ({ id: 'n', kind: 'new_order', work_order_id: 'w', title: 't', body: 'b', created_at: '2027-01-01T08:00:00Z', read_at: read })

describe('notifications', () => {
  it('counts what is not read yet', () => {
    expect(unreadCount([row(null), row('2027-01-01T09:00:00Z'), row(null)])).toBe(2)
  })
  it('names each kind in both languages', () => {
    expect(kindLabel('came_back', true)).toBe('العطل رجع')
    expect(kindLabel('done', false)).toBe('Repair finished')
  })
})
