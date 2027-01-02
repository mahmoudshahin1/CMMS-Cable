import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import { inflateSync } from 'node:zlib'
import { describe, expect, it } from 'vitest'
import { joinLetters, runsRtl, seenOrder, writtenAs } from '../arabicText'
import { drawPages, makePdf, PdfFont, wrapText, type PdfBlock, type PdfInput } from '../pdf'

const font = (name: string) => new PdfFont(new Uint8Array(readFileSync(`src/assets/fonts/Cairo-${name}.ttf`)))
const fonts = () => ({ regular: font('Regular'), bold: font('Bold') })
const codes = (text: string) => [...text].map((c) => c.codePointAt(0)!.toString(16))

describe('Arabic drawn letter by letter', () => {
  it('joins every letter as its place asks', () => {
    expect(codes(joinLetters('بيت'))).toEqual(['fe91', 'fef4', 'fe96'])
    expect(codes(joinLetters('دار'))).toEqual(['fea9', 'fe8d', 'fead']) // None of them joins what follows.
    expect(codes(joinLetters('لا بلاغ'))).toEqual(['fefb', '20', 'fe91', 'fefc', 'fecd'])
    expect(codes(joinLetters('شيء'))).toEqual(['feb7', 'fef2', 'fe80'])
    expect(codes(joinLetters('ڤولت گير'))).toEqual(['fb6c', 'feee', 'fedf', 'fe96', '20', 'fb94', 'fef4', 'feae'])
    expect(joinLetters('خَلَّصها')).toBe(joinLetters('خلصها')) // Without the vowel marks.
    expect([...joinLetters('الإصلاح لأنه')].map(writtenAs).join('')).toBe('الإصلاح لأنه')
  })
  it('puts a line in the order it is seen', () => {
    expect(seenOrder('ابج 12 دهو', true)).toBe('وهد 12 جبا')
    expect(seenOrder('كود DR01-012 (جديد)', true)).toBe('(ديدج) DR01-012 دوك')
    expect(seenOrder('من 2026-12-01 لحد 2026-12-31', true)).toBe('2026-12-31 دحل 2026-12-01 نم')
    expect(seenOrder('10:30، 96%', true)).toBe('96% ،10:30')
    expect(seenOrder('Cause: سبب 3 (old)', false)).toBe('Cause: 3 ببس (old)')
    // Numbers typed with Arabic digits, and a pair of brackets around a word of the other language.
    expect(seenOrder('ضغط ٦.٥ بار', true)).toBe('راب ٦.٥ طغض')
    expect(seenOrder('ضغط ٦،٥ بار', true)).toBe('راب ٦،٥ طغض')
    expect(seenOrder('١٥/١٢ الساعة ٣:٣٠', true)).toBe('٣:٣٠ ةعاسلا ١٥/١٢')
    expect(seenOrder('Motor (محرك) 5.5 kW', false)).toBe('Motor (كرحم) 5.5 kW')
    expect(seenOrder('Bearing (رولمان) 6205', false)).toBe('Bearing (ناملور) 6205')
    expect(seenOrder('رولمان (SKF) جديد', true)).toBe('ديدج (SKF) ناملور')
    expect([runsRtl('12 سير', false), runsRtl('DR01 سير', true), runsRtl('12-5', true)]).toEqual([true, false, true])
  })
  it('breaks a line between words, and a word only when it has no line of its own', () => {
    const f = font('Regular')
    for (const text of ['تغيير الرولمان وتشحيم الماكينة بالكامل', 'a-very-long-code-without-any-space-in-it ثم كلام']) {
      const lines = wrapText(text, f, 8, 60)
      expect(lines.length).toBeGreaterThan(1)
      for (const line of lines) expect(f.measure(joinLetters(line)) * 0.008).toBeLessThanOrEqual(60)
      expect(lines.join('').replace(/\s/g, '')).toBe(text.replace(/\s/g, ''))
    }
    expect(wrapText('', f, 8, 60)).toEqual([''])
  })
})

const blocks: PdfBlock[] = [
  { type: 'title', text: 'تقرير التوقفات', sub: 'من 2026-12-01 لحد 2026-12-31' },
  { type: 'facts', rows: [['التقرير عن', 'DR01 · السحب 1'], ['شخص الصيانة', 'أحمد سمير، سيد (مساعد: علي)'], ['الضغط', '٦.٥ بار · 5 kΩ → 12 μm (Motor (محرك) 5.5 kW) ڤولت 😀'], ['ملحوظة', 'كلام طويل '.repeat(40).trim()]] },
  { type: 'heading', text: 'نوع التوقف' },
  { type: 'table', share: 0.6, total: true, columns: [{ title: 'النوع', width: 5 }, { title: 'العدد', width: 1, figure: true }], rows: [['ميكانيكا', '14'], ['الإجمالي', '23']] },
  { type: 'note', text: 'لو الماكينة عليها توقفين في نفس الوقت، الإجمالي بيحسب الساعة مرة واحدة.' },
  { type: 'heading', text: 'كهرباء', aside: '45 توقف · 12.5 ساعة', color: 'F59E0B' },
  {
    type: 'table', columns: [{ title: 'كود الأمر', width: 2 }, { title: 'العطل والسبب واللي اتعمل بالتفصيل', width: 3 }, { title: 'المدة', width: 1, figure: true }],
    rows: Array.from({ length: 45 }, (_, i) => [`DR01-${String(i).padStart(3, '0')}`, i === 20 ? 'سطر طويل جدًا في Panel رقم 7 '.repeat(260).trim() : `الماكينة فصلت فجأة ${i}`, i % 7 ? `${i / 2} ساعة` : '—']),
  },
]
const arabic: PdfInput = { blocks, rtl: true, title: 'تقرير', foot: 'تقرير التوقفات · اتعمل 2027-01-02 20:00', page: (n, of) => `صفحة ${n} من ${of}` }
const english: PdfInput = {
  blocks: [{ type: 'title', text: 'Stop report', sub: '2026-12-01 to 2026-12-31' }, { type: 'heading', text: 'By machine' }, { type: 'table', columns: [{ title: 'Machine', width: 1 }, { title: 'Problem', width: 2 }], rows: [['DR01', 'سير مقطوع (V-belt)'], ['DR02', 'Bearing <old> & "worn"']] }],
  rtl: false, title: 'Report', foot: 'Stop report', page: (n, of) => `Page ${n} of ${of}`,
}

describe('the PDF', () => {
  it('draws the pages that the phone app is held to as well', () => {
    const path = 'src/lib/__tests__/fixtures/pdf_pages.json'
    const now = [arabic, english].map((input) => ({ blocks: input.blocks, rtl: input.rtl, foot: input.foot, page: input.page(7, 9).replace('7', '{n}').replace('9', '{of}'), pages: drawPages(input, fonts()).map((p) => p.split('\n')) }))
    if (process.env.WRITE_FIXTURES || !existsSync(path)) writeFileSync(path, `${JSON.stringify(now)}\n`)
    expect(now).toEqual(JSON.parse(readFileSync(path, 'utf8')))
  })
  it('repeats the headings on every page of a table, keeps a row whole, and never draws below the foot', () => {
    const pages = drawPages(arabic, fonts())
    expect(pages.length).toBeGreaterThan(3)
    for (const page of pages) {
      expect(page.split('\n').filter((l) => l.startsWith('BT')).every((l) => Number(l.match(/ (-?[\d.]+) Td/)![1]) >= 30)).toBe(true)
    }
    const navy = pages.map((p) => p.split('\n').filter((l) => l.startsWith('0.03 0.16 0.34 rg') && l.endsWith('re f')).length)
    expect(navy.slice(2).every((n) => n === 1)).toBe(true)
  })
  it('is a whole file: every object where the index says, with the font and the text that can be copied', async () => {
    const bytes = await makePdf(arabic, fonts())
    const text = Buffer.from(bytes).toString('latin1')
    expect(text.startsWith('%PDF-1.7')).toBe(true)
    const xref = Number(text.match(/startxref\n(\d+)\n%%EOF\n$/)![1])
    const offsets = [...text.slice(xref).matchAll(/(\d{10}) 00000 n/g)].map((m) => Number(m[1]))
    offsets.forEach((at, i) => expect(text.slice(at, at + 12).startsWith(`${i + 1} 0 obj`), `object ${i + 1}`).toBe(true))
    const streams = [...text.matchAll(/\/Length (\d+) \/Filter \/FlateDecode[^\n]*\nstream\n/g)].map((m) => inflateSync(bytes.subarray(m.index + m[0].length, m.index + m[0].length + Number(m[1]))))
    expect(streams[0]!.length).toBe(font('Regular').bytes.length)
    expect(streams[1]!.toString('latin1')).toContain(`> <${[...'لا'].map((c) => c.charCodeAt(0).toString(16).padStart(4, '0')).join('')}>`) // Lam-alef stands for two letters.
  })
})
