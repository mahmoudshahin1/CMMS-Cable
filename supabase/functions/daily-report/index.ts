// Sends the morning reports that the database has written to report_mails.
// Called by the database (private.wake_mail_sender) with a key only the two know.
// No npm/jsr imports: the factory server has no internet.
import { type Notice, noticeHtml, reportHtml, reportSubject, type ReportData } from './html.ts'
import { type MailServer, sendMails } from './smtp.ts'

const URL_ = (Deno.env.get('SUPABASE_URL') ?? '').replace(/\/$/, '')
const KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''

async function rpc(name: string, body: unknown) {
  const res = await fetch(`${URL_}/rest/v1/rpc/${name}`, { method: 'POST', headers: { apikey: KEY, Authorization: `Bearer ${KEY}`, 'Content-Type': 'application/json' }, body: JSON.stringify(body) })
  if (!res.ok) throw Object.assign(new Error(`${name} ${res.status}`), { status: res.status })
  const text = await res.text()
  return text ? JSON.parse(text) : null
}

type Taken = { mails: { id: string; to: string; data: ReportData | null; notice: Notice | null }[]; server: MailServer & { site_url: string } }

Deno.serve(async (req) => {
  const key = req.headers.get('x-worker-key') ?? ''
  if (req.method !== 'POST' || !key) return new Response('Forbidden', { status: 403 })
  let sent = 0
  try {
    for (let round = 0; round < 20; round++) {
      const { mails, server } = (await rpc('mail_take', { p_key: key })) as Taken
      if (!mails.length) break
      const done = (id: string, error: string) => rpc('mail_done', { p_key: key, p_id: id, p_error: error })
      const good = [] as { id: string; to: string; subject: string; html: string }[]
      for (const m of mails) {
        if (!m.to.includes('@') || /\.(local|localtest|test|invalid)$/i.test(m.to)) await done(m.id, 'العنوان ده مش إيميل حقيقي. اكتب إيميل الشركة للشخص ده')
        else if (m.notice) good.push({ id: m.id, to: m.to, subject: m.notice.subject, html: noticeHtml(m.notice, server.site_url) })
        else if (!m.data?.machines.length) await done(m.id, 'مفيش ماكينات متحددة للشخص ده')
        else good.push({ id: m.id, to: m.to, subject: reportSubject(m.data), html: reportHtml(m.data, server.site_url) })
      }
      if (!good.length) continue
      const results = await sendMails(server, good).catch((e) => good.map(() => (e instanceof Error ? e.message : String(e))))
      for (let i = 0; i < good.length; i++) {
        await done(good[i].id, results[i] ?? '')
        if (!results[i]) sent++
      }
    }
    return Response.json({ sent })
  } catch (e) {
    const status = (e as { status?: number }).status
    console.error('daily-report', e instanceof Error ? e.message : e)
    return new Response('Failed', { status: status === 401 || status === 403 ? 403 : 500 })
  }
})
