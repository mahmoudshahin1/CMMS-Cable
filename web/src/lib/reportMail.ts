// The morning report as an e-mail. No imports: the server function and the admin's
// preview page use the same file (web/src/lib/reportMail.ts is a copy; a test keeps them equal).

export type ReportData = {
  name: string
  day: string
  internal: boolean
  machines: { code: string; name: string; department: string; status: string; running: number; breakdown_hours: number; breakdowns: number; internal_hours: number }[]
  stops: { order: string | null; code: string; title: string; kind: string; hours: number; technician: string; open: boolean; cause?: string }[]
  open: { order: string; code: string; title: string; status: string; priority: string; hours: number; late: boolean }[]
}

const KINDS: Record<string, string> = { mechanical: 'ميكانيكا', electrical: 'كهرباء', mechanical_electrical: 'ميكانيكا وكهرباء', internal: 'توقف داخلي', unspecified: 'مش محدد' }
const STATUS: Record<string, string> = { open: 'جديد', assigned: 'اتحدد فني', inProgress: 'شغالين عليه', pendingParts: 'مستني قطع غيار', completed: 'اتصلح', verified: 'اتجرب' }

export const esc = (v: unknown) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!)
const hours = (h: number) => (h >= 100 ? Math.round(h).toLocaleString('en') : String(Math.round(h * 10) / 10))
const age = (h: number) => (h < 24 ? `${h} ساعة` : `${Math.floor(h / 24)} يوم`)
export const reportDay = (day: string) => new Date(`${day}T12:00:00Z`).toLocaleDateString('ar-EG', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' })
export const reportSubject = (d: ReportData) => `تقرير الماكينات - ${reportDay(d.day)}`

const NAVY = '#0B2A5B'
const GREY = '#64748B'
const RED = '#C81E1E'
const cell = 'padding:9px 10px;border-bottom:1px solid #E2E8F0;font-size:14px;text-align:right;vertical-align:top'
const table = (head: string[], rows: string[]) =>
  `<table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="border-collapse:collapse;border:1px solid #E2E8F0"><tr>${head
    .map((h) => `<th style="padding:9px 10px;background:#F1F5F9;color:${GREY};font-size:12px;text-align:right">${h}</th>`)
    .join('')}</tr>${rows.join('')}</table>`
const title = (text: string) => `<h2 style="margin:26px 0 10px;font-size:17px;color:${NAVY}">${text}</h2>`
const code = (text: string) => `<b dir="ltr" style="color:${NAVY};white-space:nowrap">${esc(text)}</b>`
const figure = (value: string, label: string, colour = NAVY) =>
  `<td width="25%" style="padding:12px 6px;border:1px solid #E2E8F0;text-align:center"><div style="font-size:23px;font-weight:bold;color:${colour}">${value}</div><div style="font-size:12px;color:${GREY}">${label}</div></td>`

export function reportHtml(d: ReportData, siteUrl = ''): string {
  const down = d.machines.reduce((n, m) => n + m.breakdown_hours, 0)
  const internal = d.machines.reduce((n, m) => n + m.internal_hours, 0)
  const stopped = d.machines.filter((m) => m.breakdown_hours > 0 || m.internal_hours > 0)
  const fine = d.machines.length - stopped.length
  const late = d.open.filter((o) => o.late).length
  const parts = [
    `<p style="margin:0 0 16px;font-size:15px">صباح الخير ${esc(d.name)}، ده تقرير ماكيناتك عن يوم ${esc(reportDay(d.day))}.</p>`,
    `<table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="border-collapse:collapse"><tr>${figure(String(d.machines.length), 'ماكينة')}${figure(hours(down), 'ساعة أعطال', down > 0 ? RED : NAVY)}${
      d.internal ? figure(hours(internal), 'ساعة توقف داخلي') : figure(String(stopped.length), 'ماكينة وقفت')}${figure(String(d.open.length), late ? `بلاغ مفتوح (${late} متأخر)` : 'بلاغ مفتوح', late ? RED : NAVY)}</tr></table>`,
    title('الماكينات اللي وقفت'),
    stopped.length
      ? table(
          ['الماكينة', 'القسم', 'اشتغلت', 'أعطال', ...(d.internal ? ['توقف داخلي'] : [])],
          stopped.map((m) => `<tr><td style="${cell}">${code(m.code)}<br><span style="font-size:12px;color:${GREY}">${esc(m.name)}</span></td><td style="${cell}">${esc(m.department)}</td><td style="${cell}">${m.running}%</td><td style="${cell}">${
            m.breakdown_hours > 0 ? `${hours(m.breakdown_hours)} ساعة` : '-'}</td>${d.internal ? `<td style="${cell}">${m.internal_hours > 0 ? `${hours(m.internal_hours)} ساعة` : '-'}</td>` : ''}</tr>`))
      : `<p style="margin:0;font-size:14px">مفيش ولا ماكينة وقفت.</p>`,
    stopped.length && fine > 0 ? `<p style="margin:8px 0 0;font-size:13px;color:${GREY}">باقي الماكينات (${fine}) من غير أي توقف متسجل.</p>` : '',
  ]
  if (d.stops.length) {
    parts.push(title('إيه اللي حصل'), table(['البلاغ', 'العطل', 'النوع', 'المدة'], d.stops.slice(0, 60).map((s) =>
      `<tr><td style="${cell}">${code(s.order ?? s.code)}</td><td style="${cell}">${esc(s.title) || '-'}${s.cause ? `<br><span style="font-size:12px;color:${GREY}">السبب: ${esc(s.cause)}</span>` : ''}${s.technician ? `<br><span style="font-size:12px;color:${GREY}">${esc(s.technician)}</span>` : ''}</td><td style="${cell}">${KINDS[s.kind] ?? esc(s.kind)}</td><td style="${cell}">${hours(s.hours)} ساعة${s.open ? '<br><span style="font-size:12px;color:' + RED + '">لسه واقفة</span>' : ''}</td></tr>`)))
  }
  if (d.open.length) {
    parts.push(title('بلاغات مفتوحة دلوقتي'), table(['البلاغ', 'العطل', 'الحالة', 'من إمتى'], d.open.slice(0, 60).map((o) =>
      `<tr><td style="${cell}">${code(o.order)}</td><td style="${cell}">${esc(o.title)}</td><td style="${cell}">${STATUS[o.status] ?? esc(o.status)}</td><td style="${cell}${o.late ? `;color:${RED}` : ''}">${age(o.hours)}${o.late ? ' (متأخر)' : ''}</td></tr>`)))
  }
  return page('تقرير الماكينات اليومي', parts.join(''), siteUrl, 'افتح التقرير على السيستم')
}

/** A short message for the admin: who wrote and what. */
export type Notice = { subject: string; lines: [string, string][]; heading?: string; button?: string }
export const noticeHtml = (n: Notice, siteUrl = '') =>
  page(esc(n.heading ?? 'رسالة جديدة'), `<table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="border-collapse:collapse;border:1px solid #E2E8F0">${n.lines
    .map(([k, v]) => `<tr><td style="${cell};min-width:90px;color:${GREY}">${esc(k)}</td><td style="${cell};white-space:pre-wrap">${esc(v)}</td></tr>`).join('')}</table>`, siteUrl, esc(n.button ?? 'افتح الرسايل على السيستم'))

function page(heading: string, content: string, siteUrl: string, button: string): string {
  const link = /^https?:\/\/[^\s"<>]+$/.test(siteUrl) ? `<p style="margin:26px 0 0"><a href="${esc(siteUrl)}" style="display:inline-block;background:#0C4595;color:#ffffff;text-decoration:none;padding:11px 22px;font-size:14px;font-weight:bold">${button}</a></p>` : ''
  return `<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head><body style="margin:0;background:#EEF2F7;font-family:Tahoma,Arial,sans-serif;color:#1E293B"><table role="presentation" width="100%" cellspacing="0" cellpadding="0"><tr><td align="center" style="padding:18px 8px"><table role="presentation" width="680" cellspacing="0" cellpadding="0" style="max-width:680px;width:100%;background:#ffffff"><tr><td style="background:${NAVY};padding:18px 22px;color:#ffffff;font-size:18px;font-weight:bold;border-bottom:4px solid #F04E37">Energya Cables<br><span style="font-size:13px;font-weight:normal">${heading}</span></td></tr><tr><td dir="rtl" style="padding:22px;text-align:right">${content}${link}</td></tr><tr><td style="padding:14px 22px;background:#F8FAFC;font-size:12px;color:${GREY};text-align:right">الرسالة دي بتتبعت لوحدها من سيستم الصيانة. لو مش عايزها كلّم الأدمن.</td></tr></table></td></tr></table></body></html>`
}
