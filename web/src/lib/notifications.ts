// What the bell shows.
export type NotificationRow = {
  id: string
  kind: 'new_order' | 'transferred' | 'done' | 'came_back' | 'flow' | 'flow_task'
  work_order_id: string | null
  /** What a flow's notice is about when it is no order. */
  subject: 'internal_stop' | 'request' | null
  subject_id: string | null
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
  flow: ['إشعار', 'Notice'],
  flow_task: ['مطلوب ردك', 'Your answer is needed'],
}

export const kindLabel = (kind: NotificationRow['kind'], arabic: boolean) => LABELS[kind]?.[arabic ? 0 : 1] ?? kind

/** The page a notice opens. */
export const pageOf = (row: NotificationRow) => (row.kind === 'flow_task' ? '/my-answers' : row.work_order_id ? `/work-orders/${row.work_order_id}` : row.subject === 'request' ? `/requests/${row.subject_id}` : '/internal-stops')

export const unreadCount = (rows: NotificationRow[]) => rows.filter((r) => !r.read_at).length
