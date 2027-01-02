import { describe, expect, it } from 'vitest'
import { kindLabel, type NotificationRow, pageOf, unreadCount } from '../notifications'

const row = (read: string | null): NotificationRow => ({ id: 'n', kind: 'new_order', work_order_id: 'w', subject: null, subject_id: null, title: 't', body: 'b', created_at: '2027-01-01T08:00:00Z', read_at: read })

describe('notifications', () => {
  it('counts what is not read yet', () => {
    expect(unreadCount([row(null), row('2027-01-01T09:00:00Z'), row(null)])).toBe(2)
  })
  it('names each kind in both languages', () => {
    expect(kindLabel('came_back', true)).toBe('العطل رجع')
    expect(kindLabel('done', false)).toBe('Repair finished')
  })
  it('opens the page of what each notice is about', () => {
    expect(pageOf(row(null))).toBe('/work-orders/w')
    expect(pageOf({ ...row(null), kind: 'flow_task' })).toBe('/my-answers')
    expect(pageOf({ ...row(null), kind: 'flow', work_order_id: null, subject: 'request', subject_id: 'r' })).toBe('/requests/r')
  })
})
