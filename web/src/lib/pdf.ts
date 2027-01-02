// A small PDF writer for the reports: text, tables and page numbers, in Arabic or English, with the app's own font inside the file.
import { joinLetters, runsRtl, seenOrder, writtenAs } from './arabicText'

/** What of a TrueType font the file needs: which glyph a letter has, and how wide it is. */
export class PdfFont {
  private readonly view: DataView
  private readonly tables = new Map<string, number>()
  private readonly glyphs = new Map<number, number>()
  readonly unitsPerEm: number
  readonly ascent: number
  readonly descent: number
  readonly box: number[]
  private readonly metrics: number
  /** The glyphs that were drawn, each with the text it stands for. */
  readonly used = new Map<number, string>()

  constructor(readonly bytes: Uint8Array) {
    const v = this.view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength)
    for (let i = 0; i < v.getUint16(4); i++) {
      const at = 12 + i * 16
      this.tables.set(String.fromCharCode(...bytes.subarray(at, at + 4)), v.getUint32(at + 8))
    }
    const [head, hhea] = [this.tables.get('head')!, this.tables.get('hhea')!]
    this.unitsPerEm = v.getUint16(head + 18)
    this.box = [36, 38, 40, 42].map((o) => this.scale(v.getInt16(head + o)))
    this.ascent = this.scale(v.getInt16(hhea + 4))
    this.descent = this.scale(v.getInt16(hhea + 6))
    this.metrics = v.getUint16(hhea + 34)
    this.readLetters(this.tables.get('cmap')!)
  }
  private scale(units: number) { return Math.round((units * 1000) / this.unitsPerEm) }
  private readLetters(cmap: number) {
    const v = this.view
    for (let i = 0; i < v.getUint16(cmap + 2); i++) {
      const at = cmap + v.getUint32(cmap + 8 + i * 8)
      if (v.getUint16(at) === 4) {
        const segments = v.getUint16(at + 6) / 2
        const [ends, starts] = [at + 14, at + 16 + segments * 2]
        for (let s = 0; s < segments; s++) {
          const [end, start, delta, offsetAt] = [v.getUint16(ends + s * 2), v.getUint16(starts + s * 2), v.getUint16(starts + segments * 2 + s * 2), starts + segments * 4 + s * 2]
          const offset = v.getUint16(offsetAt)
          for (let c = start; c <= end && c < 0xffff; c++) {
            const raw = offset ? v.getUint16(offsetAt + offset + (c - start) * 2) : c
            if (!offset || raw) this.glyphs.set(c, (raw + delta) & 0xffff)
          }
        }
      } else if (v.getUint16(at) === 12) {
        for (let g = 0; g < v.getUint32(at + 12); g++) {
          const from = at + 16 + g * 12
          for (let c = v.getUint32(from); c <= v.getUint32(from + 4); c++) this.glyphs.set(c, v.getUint32(from + 8) + c - v.getUint32(from))
        }
      }
    }
  }
  /** The glyph of a letter. A form the font does not have is drawn as the letter it was made from, and a sign it does not know as a question mark. */
  glyph(c: string): number { return this.own(c) ?? this.glyphs.get(0x3f) ?? 0 }
  private own(c: string): number | undefined { return this.glyphs.get(c.codePointAt(0)!) ?? this.glyphs.get(writtenAs(c).codePointAt(0)!) }
  widthOf(glyph: number): number { return this.scale(this.view.getUint16(this.tables.get('hmtx')! + Math.min(glyph, this.metrics - 1) * 4)) }
  /** Width of joined text, in thousandths of its size. */
  measure(joined: string): number {
    let width = 0
    for (const c of joined) width += this.widthOf(this.glyph(c))
    return width
  }
  /** The glyph numbers of a line in the order it is seen, as the file writes them. */
  encode(seen: string): string {
    let hex = ''
    for (const c of seen) {
      const glyph = this.glyph(c)
      if (!this.used.has(glyph)) this.used.set(glyph, this.own(c) === undefined ? '?' : writtenAs(c))
      hex += glyph.toString(16).padStart(4, '0')
    }
    return hex
  }
}

// Signs the font does not have, in letters that say the same.
const SIGNS: Readonly<Record<string, string>> = { 'Ω': 'ohm', '\u2126': 'ohm', 'μ': 'µ', '→': '-', '←': '-', '↔': '-', '⇒': '-', '≈': '~', '≤': '<=', '≥': '>=', '≠': '<>', '√': '', '✓': '+', '✔': '+', '\u00a0': ' ', '\t': ' ' }
const drawable = (text: string) => text.replace(/[Ω\u2126μ→←↔⇒≈≤≥≠√✓✔\u00a0\t]/g, (c) => SIGNS[c] ?? c)

/** The words of a text on lines no wider than `width`; a word that is too long by itself is cut. */
export function wrapText(text: string, font: PdfFont, size: number, width: number): string[] {
  const room = (width * 1000) / size
  const lines: string[] = []
  for (const part of text.split(/\r?\n/)) {
    let line = ''
    for (let word of part.split(/\s+/).filter(Boolean)) {
      if (line && font.measure(joinLetters(`${line} ${word}`)) <= room) { line += ` ${word}`; continue }
      if (line) lines.push(line)
      while (font.measure(joinLetters(word)) > room && [...word].length > 1) {
        const letters = [...word]
        let n = letters.length - 1
        while (n > 1 && font.measure(joinLetters(letters.slice(0, n).join(''))) > room) n--
        lines.push(letters.slice(0, n).join(''))
        word = letters.slice(n).join('')
      }
      line = word
    }
    lines.push(line)
  }
  while (lines.length > 1 && !lines.at(-1)) lines.pop()
  return lines
}

export type PdfColumn = { title: string; /** Its share of the width. */ width: number; /** Figures stand in the middle of their column. */ figure?: boolean }
export type PdfBlock =
  | { type: 'title'; text: string; sub: string }
  | { type: 'facts'; rows: readonly (readonly [string, string])[] }
  | { type: 'note'; text: string }
  | { type: 'heading'; text: string; aside?: string; color?: string }
  | { type: 'table'; columns: readonly PdfColumn[]; rows: readonly (readonly string[])[]; /** The last line is the sum of the others. */ total?: boolean; /** How much of the page's width it takes; all of it when not given. */ share?: number }

const [WIDTH, HEIGHT, MARGIN, FOOT] = [841.89, 595.28, 30, 24]
const [NAVY, INK, GREY, LINE, STRIPE] = ['082957', '1e293b', '64748b', 'cbd5e1', 'f4f7fb']
const num = (x: number) => String(Math.round(x * 100) / 100)
const paint = (hex: string) => [0, 2, 4].map((i) => num(parseInt(hex.slice(i, i + 2), 16) / 255)).join(' ')

export type PdfInput = { blocks: readonly PdfBlock[]; rtl: boolean; title: string; foot: string; page: (n: number, of: number) => string }
type Fonts = { regular: PdfFont; bold: PdfFont }

export async function makePdf(input: PdfInput, fonts: Fonts): Promise<Uint8Array> {
  return assemble(drawPages(input, fonts), fonts, input.title, input.rtl)
}

/** A4 pages on their side: the blocks one under the other, tables carried on with their headings, and the page number at the foot.
 *  The phone app draws its PDF by the same rules (mobile/lib/core/share/pdf_writer.dart); one test file holds both to the same pages. */
export function drawPages(input: PdfInput, fonts: Fonts): string[] {
  const { rtl } = input
  const pages: string[][] = [[]]
  let y = HEIGHT - MARGIN
  const bottom = MARGIN + FOOT
  const out = () => pages.at(-1)!
  const turn = () => { pages.push([]); y = HEIGHT - MARGIN }
  const rect = (x: number, top: number, w: number, h: number, color: string) => out().push(`${paint(color)} rg ${num(rtl ? WIDTH - x - w : x)} ${num(top - h)} ${num(w)} ${num(h)} re f`)
  /** One line of text; `x` is measured from the side where the page begins to be read. */
  const write = (raw: string, x: number, baseline: number, width: number, font: 'regular' | 'bold', size: number, color: string, align: 'start' | 'middle' | 'end' = 'start', runs = runsRtl(raw, rtl)) => {
    if (!raw) return
    const text = drawable(raw)
    const joined = joinLetters(text)
    const wide = (fonts[font].measure(joined) * size) / 1000
    const at = align === 'start' ? x : align === 'end' ? x + width - wide : x + (width - wide) / 2
    out().push(`BT /${font === 'bold' ? 'B' : 'R'} ${num(size)} Tf ${paint(color)} rg ${num(rtl ? WIDTH - at - wide : at)} ${num(baseline)} Td <${fonts[font].encode(seenOrder(joined, runs))}> Tj ET`)
  }
  const lines = (text: string, width: number, font: 'regular' | 'bold', size: number) => wrapText(drawable(text), fonts[font], size, width)
  const full = WIDTH - 2 * MARGIN

  const table = (b: Extract<PdfBlock, { type: 'table' }>) => {
    const [size, leading, pad] = [7.8, 11.5, 4]
    const wide = full * (b.share ?? 1)
    const sum = b.columns.reduce((n, c) => n + c.width, 0)
    const widths = b.columns.map((c) => (c.width / sum) * wide)
    const starts = widths.map((_, i) => MARGIN + widths.slice(0, i).reduce((n, w) => n + w, 0))
    const line = (cells: readonly string[][], top: number, font: 'regular' | 'bold', color: string, from: number, count: number) => cells.forEach((cell, i) => {
      // Every line of a cell runs the way the cell does, also one that begins with a word of the other language.
      const runs = runsRtl(cell.join(' '), rtl)
      cell.slice(from, from + count).forEach((text, n) => write(text, starts[i]! + pad, top - pad - 7.5 - n * leading, widths[i]! - 2 * pad, font, size, color, b.columns[i]!.figure ? 'middle' : 'start', runs))
    })
    const head = b.columns.map((c, i) => lines(c.title, widths[i]! - 2 * pad, 'bold', size))
    const headHeight = Math.max(...head.map((c) => c.length)) * leading + 2 * pad - 1
    const drawHead = () => { rect(MARGIN, y, wide, headHeight, NAVY); line(head, y, 'bold', 'ffffff', 0, 99); y -= headHeight }
    const rowLines = b.rows.map((row, r) => row.map((cell, i) => lines(cell, widths[i]! - 2 * pad, b.total && r === b.rows.length - 1 ? 'bold' : 'regular', size)))
    const heightOf = (n: number) => n * leading + 2 * pad - 1
    const first = rowLines[0] ? heightOf(Math.min(4, Math.max(...rowLines[0].map((c) => c.length)))) : 0
    if (y - headHeight - first < bottom) turn()
    drawHead()
    rowLines.forEach((cells, r) => {
      const bold = b.total && r === b.rows.length - 1
      let left = Math.max(1, ...cells.map((c) => c.length))
      for (let from = 0; left > 0;) {
        const fits = Math.floor((y - bottom - 2 * pad + 1) / leading)
        // A line that does not fit goes to the next page whole; only one longer than half a page is divided.
        if (fits < left && (left <= 18 || fits < 4)) {
          if (y < HEIGHT - MARGIN - headHeight - 1) { turn(); drawHead(); continue }
        }
        const count = Math.max(1, Math.min(left, fits))
        const h = heightOf(count)
        if (bold || r % 2) rect(MARGIN, y, wide, h, bold ? 'e6edf8' : STRIPE)
        line(cells, y, bold ? 'bold' : 'regular', INK, from, count)
        y -= h
        rect(MARGIN, y + 0.4, wide, 0.4, LINE)
        from += count
        left -= count
        if (left > 0) { turn(); drawHead() }
      }
    })
    y -= 14
  }

  input.blocks.forEach((b, i) => {
    if (b.type === 'title') {
      rect(0, HEIGHT, WIDTH, 58, NAVY)
      rect(0, HEIGHT - 58, WIDTH, 3, 'F04E37')
      write(b.text, MARGIN, HEIGHT - 28, full, 'bold', 17, 'ffffff')
      write(b.sub, MARGIN, HEIGHT - 46, full, 'regular', 10, 'dbe5f5')
      y = HEIGHT - 78
    } else if (b.type === 'facts') {
      for (const [title, value] of b.rows) {
        const text = lines(value, full - 170, 'regular', 9.5)
        if (y - text.length * 14 < bottom) turn()
        write(title, MARGIN, y - 9, 160, 'bold', 9.5, NAVY)
        text.forEach((t, n) => write(t, MARGIN + 170, y - 9 - n * 14, full - 170, 'regular', 9.5, INK))
        y -= text.length * 14 + 2
      }
      y -= 8
    } else if (b.type === 'note') {
      const text = lines(b.text, full, 'regular', 8.5)
      if (y - text.length * 12.5 < bottom) turn()
      text.forEach((t, n) => write(t, MARGIN, y - 8 - n * 12.5, full, 'regular', 8.5, GREY))
      y -= text.length * 12.5 + 6
    } else if (b.type === 'heading') {
      // A heading stays with what it is for.
      const next = input.blocks[i + 1]
      if (y - 26 - (next?.type === 'table' ? 60 : next?.type === 'note' ? 80 : 14) < bottom) turn()
      rect(MARGIN, y, 4, 17, b.color ?? '0C4595')
      write(b.text, MARGIN + 11, y - 13, full - 240, 'bold', 12.5, NAVY)
      if (b.aside) write(b.aside, MARGIN + full - 230, y - 12.5, 230, 'regular', 9.5, GREY, 'end')
      y -= 25
    } else table(b)
  })
  pages.forEach((page, i) => {
    pages.push(page) // Written to as the last one.
    rect(MARGIN, MARGIN + 13, full, 0.5, LINE)
    write(input.foot, MARGIN, MARGIN, full - 120, 'regular', 8, GREY)
    write(input.page(i + 1, pages.length - 1), MARGIN + full - 120, MARGIN, 120, 'regular', 8, GREY, 'end')
    pages.pop()
  })
  return pages.map((p) => p.join('\n'))
}

async function deflated(data: Uint8Array): Promise<Uint8Array | null> {
  if (typeof CompressionStream === 'undefined') return null
  const packer = new CompressionStream('deflate')
  const packed = new Response(packer.readable).arrayBuffer()
  const into = packer.writable.getWriter()
  void into.write(data as BufferSource)
  void into.close()
  return new Uint8Array(await packed)
}
const utf16 = (text: string) => [...Array(text.length).keys()].map((i) => text.charCodeAt(i).toString(16).padStart(4, '0')).join('')

async function assemble(pages: readonly string[], fonts: Fonts, title: string, rtl: boolean): Promise<Uint8Array> {
  const ascii = (text: string) => new TextEncoder().encode(text)
  const objects: Uint8Array[][] = []
  const add = (...parts: (string | Uint8Array)[]) => objects.push(parts.map((p) => (typeof p === 'string' ? ascii(p) : p)))
  const addStream = async (data: Uint8Array, extra = '') => {
    const packed = await deflated(data)
    add(`<< /Length ${(packed ?? data).length}${packed ? ' /Filter /FlateDecode' : ''}${extra} >>\nstream\n`, packed ?? data, '\nendstream')
  }
  // 1 catalog, 2 page tree, 3 information, then five for each of the two fonts, then two for each page.
  const firstPage = 14
  add(`<< /Type /Catalog /Pages 2 0 R /ViewerPreferences << /DisplayDocTitle true${rtl ? ' /Direction /R2L' : ''} >> >>`)
  add(`<< /Type /Pages /Count ${pages.length} /Kids [${pages.map((_, i) => `${firstPage + i * 2} 0 R`).join(' ')}] >>`)
  add(`<< /Title <feff${utf16(title)}> >>`)
  for (const [n, font] of [fonts.regular, fonts.bold].entries()) {
    const at = 4 + n * 5
    const name = n ? 'AAAAAB+Cairo-Bold' : 'AAAAAA+Cairo-Regular'
    const glyphs = [...font.used.keys()].sort((a, b) => a - b)
    add(`<< /Type /Font /Subtype /Type0 /BaseFont /${name} /Encoding /Identity-H /DescendantFonts [${at + 1} 0 R] /ToUnicode ${at + 4} 0 R >>`)
    add(`<< /Type /Font /Subtype /CIDFontType2 /BaseFont /${name} /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> /FontDescriptor ${at + 2} 0 R /CIDToGIDMap /Identity /DW 500 /W [${glyphs.map((g) => `${g} [${font.widthOf(g)}]`).join(' ')}] >>`)
    add(`<< /Type /FontDescriptor /FontName /${name} /Flags 4 /FontBBox [${font.box.join(' ')}] /ItalicAngle 0 /Ascent ${font.ascent} /Descent ${font.descent} /CapHeight ${font.ascent} /StemV ${n ? 120 : 80} /FontFile2 ${at + 3} 0 R >>`)
    await addStream(font.bytes, ` /Length1 ${font.bytes.length}`)
    const lines: string[] = []
    for (let i = 0; i < glyphs.length; i += 100) {
      const some = glyphs.slice(i, i + 100)
      lines.push(`${some.length} beginbfchar`, ...some.map((g) => `<${g.toString(16).padStart(4, '0')}> <${utf16(font.used.get(g)!)}>`), 'endbfchar')
    }
    await addStream(ascii(['/CIDInit /ProcSet findresource begin 12 dict begin begincmap', '/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def /CMapName /Adobe-Identity-UCS def /CMapType 2 def',
      '1 begincodespacerange <0000> <ffff> endcodespacerange', ...lines, 'endcmap CMapName currentdict /CMap defineresource pop end end'].join('\n')))
  }
  for (const [i, page] of pages.entries()) {
    add(`<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${WIDTH} ${HEIGHT}] /Resources << /Font << /R 4 0 R /B 9 0 R >> >> /Contents ${firstPage + i * 2 + 1} 0 R >>`)
    await addStream(ascii(page))
  }

  const parts: Uint8Array[] = [new Uint8Array([...ascii('%PDF-1.7\n%'), 0xe2, 0xe3, 0xcf, 0xd3, 0x0a])]
  let length = parts[0]!.length
  const push = (p: Uint8Array) => { parts.push(p); length += p.length }
  const offsets = objects.map((object, i) => {
    const at = length
    push(ascii(`${i + 1} 0 obj\n`))
    object.forEach(push)
    push(ascii('\nendobj\n'))
    return at
  })
  const xref = length
  push(ascii(`xref\n0 ${objects.length + 1}\n0000000000 65535 f \n${offsets.map((o) => `${String(o).padStart(10, '0')} 00000 n \n`).join('')}trailer\n<< /Size ${objects.length + 1} /Root 1 0 R /Info 3 0 R >>\nstartxref\n${xref}\n%%EOF\n`))
  const file = new Uint8Array(length)
  let at = 0
  for (const p of parts) { file.set(p, at); at += p.length }
  return file
}
