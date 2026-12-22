import { supabase } from './supabase'

export const ADMIN_EMAIL_FALLBACK = 'mahmoud.mohamed@energyacables.com'

export type TicketKind = 'message' | 'complaint'
export type TicketStatus = 'open' | 'in_review' | 'resolved' | 'closed'
export type ComplaintCategory =
  | 'app'
  | 'equipment'
  | 'safety'
  | 'work_environment'
  | 'colleague'
  | 'other'

export type SupportTicket = {
  id: string
  kind: TicketKind
  category: ComplaintCategory | null
  subject: string
  body: string
  status: TicketStatus
  /** Null for a message written on the sign-in page. */
  created_by: string | null
  created_at: string
  updated_at: string
  admin_reply: string | null
  replied_by: string | null
  replied_at: string | null
}

export type InboxTicket = SupportTicket & {
  full_name: string | null
  role: string | null
  department: string | null
  guest_login: string | null
  guest_phone: string | null
  /** The account the code or e-mail belongs to, when there is one. */
  account_id: string | null
  account_name: string | null
  account_active: boolean | null
}

export type CreateTicketInput = {
  kind: TicketKind
  category?: string
  subject: string
  body: string
}

export type InboxFilter = {
  kind?: string
  status?: string
  q?: string
}

// Minimal client interface so unit tests can inject a mock without pulling full Supabase types.
// eslint-disable-next-line @typescript-eslint/no-explicit-any
type ClientLike = any

function requireClient(client?: ClientLike): ClientLike {
  const c = client ?? supabase
  if (!c) throw new Error('Supabase client is not configured')
  return c
}

export type ContactTopic = 'locked' | 'password' | 'other'

/** How to reach the admin. Readable before signing in; falls back to the built-in address. */
export async function fetchContact(): Promise<{ email: string; whatsapp: string }> {
  try {
    const { data } = await requireClient().from('app_settings').select('key, value').in('key', ['admin_contact_email', 'admin_whatsapp'])
    const found = Object.fromEntries((data ?? []).map((r: { key: string; value: string }) => [r.key, r.value.trim()]))
    return { email: found.admin_contact_email || ADMIN_EMAIL_FALLBACK, whatsapp: found.admin_whatsapp ?? '' }
  } catch {
    return { email: ADMIN_EMAIL_FALLBACK, whatsapp: '' }
  }
}

/** A message from somebody who is not signed in. */
export async function sendToAdmin(m: { id: string; name: string; login: string; phone: string; message: string; topic: ContactTopic }): Promise<void> {
  const { error } = await requireClient().rpc('rpc_contact_admin', { p_id: m.id, p_name: m.name, p_login: m.login, p_message: m.message, p_phone: m.phone, p_topic: m.topic })
  if (error) throw error
}

export async function listMyTickets(userId: string, client?: ClientLike): Promise<SupportTicket[]> {
  const c = requireClient(client)
  const { data, error } = await c
    .from('support_tickets')
    .select('*')
    .eq('created_by', userId)
    .order('created_at', { ascending: false })
  if (error) throw error
  return (data ?? []) as SupportTicket[]
}

export async function createTicket(
  input: CreateTicketInput,
  client?: ClientLike,
): Promise<SupportTicket> {
  const subject = input.subject.trim()
  const body = input.body.trim()
  const category = input.category?.trim() || undefined

  if (input.kind === 'complaint' && !category) {
    throw new Error('category_required')
  }
  if (subject.length < 3 || subject.length > 120) {
    throw new Error('subject_invalid')
  }
  if (!body || body.length > 4000) {
    throw new Error('body_invalid')
  }

  const c = requireClient(client)
  const payload: Record<string, unknown> = {
    kind: input.kind,
    subject,
    body,
  }
  if (input.kind === 'complaint' && category) {
    payload.category = category
  }

  const { data, error } = await c
    .from('support_tickets')
    .insert(payload)
    .select('*')
    .single()
  if (error) throw error
  return data as SupportTicket
}

export async function listInbox(
  filter: InboxFilter = {},
  client?: ClientLike,
): Promise<InboxTicket[]> {
  const c = requireClient(client)
  let query = c.from('v_support_inbox').select('*')

  if (filter.kind && filter.kind !== 'all') {
    query = query.eq('kind', filter.kind)
  }
  if (filter.status && filter.status !== 'all') {
    query = query.eq('status', filter.status)
  }
  const q = filter.q?.trim()
  if (q) {
    const safe = q.replaceAll(',', ' ')
    query = query.or(`subject.ilike.%${safe}%,body.ilike.%${safe}%,full_name.ilike.%${safe}%`)
  }

  const { data, error } = await query.order('created_at', { ascending: false })
  if (error) throw error
  return (data ?? []) as InboxTicket[]
}

export async function countOpenTickets(client?: ClientLike): Promise<number> {
  const c = client ?? supabase
  if (!c) return 0
  const { count, error } = await c
    .from('support_tickets')
    .select('id', { count: 'exact', head: true })
    .eq('status', 'open')
  if (error) return 0
  return count ?? 0
}

export async function updateTicket(
  id: string,
  status: TicketStatus,
  reply?: string,
  client?: ClientLike,
): Promise<SupportTicket> {
  const c = requireClient(client)
  const { data, error } = await c.rpc('rpc_admin_update_ticket', {
    p_id: id,
    p_status: status,
    p_reply: reply?.trim() || null,
  })
  if (error) throw error
  return data as SupportTicket
}
