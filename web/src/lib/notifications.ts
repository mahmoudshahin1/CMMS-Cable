// What the bell shows.
export type NotificationRow = {
  id: string
  kind: 'new_order' | 'transferred' | 'done' | 'came_back'
  work_order_id: string
  title: string
  body: string
  created_at: string
  read_at: string | null
}

const LABELS: Record<NotificationRow['kind'], [string, string]> = {
  new_order: ['بلاغ جديد', 'New fault'],
  transferred: ['بلاغ اتحوّل ليكم', 'Handed over to you'],
  done: ['العطل خلص', 'Repair finished'],
  came_back: ['العطل رجع', 'The fault is back'],
}

export const kindLabel = (kind: NotificationRow['kind'], arabic: boolean) => LABELS[kind]?.[arabic ? 0 : 1] ?? kind

export const unreadCount = (rows: NotificationRow[]) => rows.filter((r) => !r.read_at).length
