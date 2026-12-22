// A small SMTP client. The factory server has no internet for libraries, and
// sending one HTML message needs little.

export type MailServer = { host: string; port: number; security: 'starttls' | 'tls' | 'none'; username: string; password: string | null; from_email: string; from_name: string; ca_cert?: string }
export type Mail = { to: string; subject: string; html: string }

const TIMEOUT = 20_000
const utf8 = new TextEncoder()
const base64 = (bytes: Uint8Array) => { let s = ''; for (const b of bytes) s += String.fromCharCode(b); return btoa(s) }
const b64 = (text: string) => base64(utf8.encode(text))
const clean = (text: string) => text.replace(/[\r\n\0]+/g, ' ').trim()
const lines = (text: string) => text.replace(/.{76}/g, '$&\r\n')

// Header words longer than 75 characters must be split, never inside a letter.
function header(text: string): string {
  const words: string[] = []
  let part = ''
  for (const ch of clean(text)) {
    if (utf8.encode(part + ch).length > 42) { words.push(part); part = '' }
    part += ch
  }
  if (part) words.push(part)
  return words.map((w) => `=?UTF-8?B?${b64(w)}?=`).join('\r\n ')
}

class Session {
  private buffer = ''
  private decoder = new TextDecoder()
  constructor(public conn: Deno.Conn) {}
  private async within<T>(work: Promise<T>): Promise<T> {
    let timer = 0
    try {
      return await Promise.race([work, new Promise<never>((_, no) => { timer = setTimeout(() => no(new Error('سيرفر الإيميل مردش في الوقت')), TIMEOUT) })])
    } finally { clearTimeout(timer) }
  }
  async reply(expect: number): Promise<string> {
    while (true) {
      const done = this.buffer.match(/^(?:\d{3}-[^\n]*\n)*(\d{3})(?: [^\n]*)?\n/)
      if (done) {
        const text = done[0]
        this.buffer = this.buffer.slice(text.length)
        if (Math.floor(Number(done[1]) / 100) !== expect) throw new Error(`سيرفر الإيميل رفض: ${clean(text).slice(0, 300)}`)
        return text
      }
      const chunk = new Uint8Array(4096)
      const n = await this.within(this.conn.read(chunk))
      if (n === null) throw new Error('سيرفر الإيميل قفل الاتصال')
      this.buffer += this.decoder.decode(chunk.subarray(0, n), { stream: true })
      if (this.buffer.length > 65536) throw new Error('رد سيرفر الإيميل مش مفهوم')
    }
  }
  async write(text: string) {
    const data = utf8.encode(text)
    let sent = 0
    while (sent < data.length) sent += await this.within(this.conn.write(data.subarray(sent)))
  }
  async say(text: string, expect = 2) { await this.write(`${text}\r\n`); return await this.reply(expect) }
}

/** Sends the messages over one connection and reports each one: null = sent, otherwise why not. */
export async function sendMails(server: MailServer, mails: Mail[]): Promise<(string | null)[]> {
  const trust = server.ca_cert ? { caCerts: [server.ca_cert] } : {}
  let conn: Deno.Conn = server.security === 'tls' ? await Deno.connectTls({ hostname: server.host, port: server.port, ...trust }) : await Deno.connect({ hostname: server.host, port: server.port })
  let s = new Session(conn)
  try {
    await s.reply(2)
    const hello = 'EHLO cmms.energya'
    let can = await s.say(hello)
    if (server.security === 'starttls') {
      if (!/STARTTLS/i.test(can)) throw new Error('السيرفر ده مش بيدعم STARTTLS')
      await s.say('STARTTLS')
      conn = await Deno.startTls(conn as Deno.TcpConn, { hostname: server.host, ...trust })
      s = new Session(conn)
      can = await s.say(hello)
    }
    if (server.username) {
      if (server.security === 'none') throw new Error('كلمة السر مش بتتبعت على اتصال مش مشفّر. اختار STARTTLS أو TLS')
      if (/AUTH[^\r\n]*\bLOGIN\b/i.test(can)) {
        await s.say('AUTH LOGIN', 3)
        await s.say(b64(server.username), 3)
        await s.say(b64(server.password ?? ''))
      } else await s.say(`AUTH PLAIN ${b64(`\0${server.username}\0${server.password ?? ''}`)}`)
    }
    const results: (string | null)[] = []
    for (const mail of mails) {
      try {
        await s.say(`MAIL FROM:<${clean(server.from_email)}>`)
        await s.say(`RCPT TO:<${clean(mail.to)}>`)
        await s.say('DATA', 3)
        await s.say([
          `From: ${header(server.from_name || 'CMMS')} <${clean(server.from_email)}>`, `To: <${clean(mail.to)}>`, `Subject: ${header(mail.subject)}`,
          `Date: ${new Date().toUTCString().replace('GMT', '+0000')}`, `Message-ID: <${crypto.randomUUID()}@${clean(server.from_email).split('@')[1]}>`,
          'MIME-Version: 1.0', 'Content-Type: text/html; charset=utf-8', 'Content-Transfer-Encoding: base64', 'Auto-Submitted: auto-generated', '',
          lines(b64(mail.html)), '.',
        ].join('\r\n'))
        results.push(null)
      } catch (e) {
        results.push(e instanceof Error ? e.message : String(e))
        await s.say('RSET').catch(() => '')
      }
    }
    await s.say('QUIT').catch(() => '')
    return results
  } finally { try { conn.close() } catch { /* already closed */ } }
}
