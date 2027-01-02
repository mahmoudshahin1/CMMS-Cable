// Arabic for a page that is drawn glyph by glyph (the PDF): the letters joined as they are written, and the line in the order it is seen.

// Presentation forms, in blocks that follow each other from U+FE80: the letter and how many forms it has (isolated, final, initial, medial).
const BLOCKS: readonly [string, 1 | 2 | 4][] = [
  ['ء', 1], ['آ', 2], ['أ', 2], ['ؤ', 2], ['إ', 2], ['ئ', 4], ['ا', 2], ['ب', 4], ['ة', 2], ['ت', 4], ['ث', 4], ['ج', 4], ['ح', 4], ['خ', 4], ['د', 2], ['ذ', 2], ['ر', 2], ['ز', 2],
  ['س', 4], ['ش', 4], ['ص', 4], ['ض', 4], ['ط', 4], ['ظ', 4], ['ع', 4], ['غ', 4], ['ف', 4], ['ق', 4], ['ك', 4], ['ل', 4], ['م', 4], ['ن', 4], ['ه', 4], ['و', 2], ['ى', 2], ['ي', 4],
]
/** Letter to its first form and how many it has. */
const FORMS = new Map<string, readonly [number, number]>()
/** What a drawn form stands for, so that text copied or searched in the file is the text that was written. */
const WRITTEN = new Map<string, string>()
let code = 0xfe80
for (const [letter, count] of BLOCKS) {
  FORMS.set(letter, [code, count])
  for (let i = 0; i < count; i++) WRITTEN.set(String.fromCharCode(code + i), letter)
  code += count
}
/** Lam and the alef after it are one letter; isolated, then final. */
const LAM_ALEF: Readonly<Record<string, number>> = { 'آ': 0xfef5, 'أ': 0xfef7, 'إ': 0xfef9, 'ا': 0xfefb }
for (const [alef, at] of Object.entries(LAM_ALEF)) for (const i of [0, 1]) WRITTEN.set(String.fromCharCode(at + i), `ل${alef}`)
// Letters of names and loan words (ڤولت، پاور، گيربوكس), which stand elsewhere.
for (const [letter, at, count] of [['پ', 0xfb56, 4], ['ڤ', 0xfb6a, 4], ['چ', 0xfb7a, 4], ['ژ', 0xfb8a, 2], ['ک', 0xfb8e, 4], ['گ', 0xfb92, 4], ['ی', 0xfbfc, 4]] as const) {
  FORMS.set(letter, [at, count])
  for (let i = 0; i < count; i++) WRITTEN.set(String.fromCharCode(at + i), letter)
}
export const writtenAs = (drawn: string) => WRITTEN.get(drawn) ?? drawn

const MARKS = /[\u064b-\u065f\u0670\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufe0e\ufe0f\ufeff]/g
const TATWEEL = 'ـ'
const joinsNext = (c: string | undefined) => c === TATWEEL || (c !== undefined && FORMS.get(c)?.[1] === 4)
const joinsBefore = (c: string | undefined) => c === TATWEEL || (c !== undefined && (FORMS.get(c)?.[1] ?? 0) > 1)

/** The text with each letter in the form its place in the word asks for; vowel marks, which would need placing one by one, are left out. */
export function joinLetters(text: string): string {
  const letters = [...text.replace(MARKS, '')]
  let out = ''
  for (let i = 0; i < letters.length; i++) {
    const c = letters[i]!
    const before = joinsNext(letters[i - 1]) && joinsBefore(c)
    const alef = c === 'ل' ? LAM_ALEF[letters[i + 1] ?? ''] : undefined
    if (alef) {
      out += String.fromCharCode(alef + (before ? 1 : 0))
      i++
      continue
    }
    const form = FORMS.get(c)
    if (!form) { out += c; continue }
    const after = form[1] === 4 && joinsBefore(letters[i + 1])
    out += String.fromCharCode(form[0] + (before ? (after ? 3 : 1) : after ? 2 : 0))
  }
  return out
}

type Kind = 'L' | 'R' | 'EN' | 'AN' | 'ES' | 'CS' | 'ET' | 'N'
function kindOf(c: string): Kind {
  const n = c.codePointAt(0)!
  if ((n >= 0x660 && n <= 0x669) || n === 0x66b || n === 0x66c) return 'AN'
  if ((n >= 0x590 && n <= 0x8ff) || (n >= 0xfb1d && n <= 0xfdff) || (n >= 0xfe70 && n <= 0xfefc)) return n === 0x60c ? 'CS' : n === 0x61b ? 'N' : 'R'
  if (n >= 0x30 && n <= 0x39) return 'EN'
  if (c === '+' || c === '-') return 'ES'
  if (c === ':' || c === ',' || c === '.' || c === '/') return 'CS'
  if (c === '%' || c === '#' || c === '$' || c === '°' || c === '±') return 'ET'
  return /\p{L}/u.test(c) ? 'L' : 'N'
}
const MIRROR: Readonly<Record<string, string>> = { '(': ')', ')': '(', '[': ']', ']': '[', '{': '}', '}': '{', '<': '>', '>': '<', '«': '»', '»': '«' }

/** The way a text runs: by its first letter; numbers and signs alone go with the page. */
export function runsRtl(text: string, page: boolean): boolean {
  for (const c of text) {
    const kind = kindOf(c)
    if (kind === 'R' || kind === 'L') return kind === 'R'
  }
  return page
}

/** One line in the order it is seen from left to right (the Unicode rules for mixed text, without embedded overrides). */
export function seenOrder(line: string, rtl: boolean): string {
  const chars = [...line]
  const kinds = chars.map(kindOf)
  const n = chars.length
  const own: Kind = rtl ? 'R' : 'L'
  // A sign between two digits belongs to the number; one beside a number belongs to it too.
  for (let i = 1; i < n - 1; i++) {
    if ((kinds[i] === 'ES' || kinds[i] === 'CS') && kinds[i - 1] === 'EN' && kinds[i + 1] === 'EN') kinds[i] = 'EN'
    if (kinds[i] === 'CS' && kinds[i - 1] === 'AN' && kinds[i + 1] === 'AN') kinds[i] = 'AN'
  }
  for (let i = 0; i < n; i++) if (kinds[i] === 'ET' && (kinds[i - 1] === 'EN' || kinds[i + 1] === 'EN')) kinds[i] = 'EN'
  // A number after Latin letters is part of them: DR01-012.
  let strong: Kind = own
  for (let i = 0; i < n; i++) {
    const k = kinds[i]!
    if (k === 'ES' || k === 'CS' || k === 'ET') kinds[i] = 'N'
    if (k === 'L' || k === 'R') strong = k
    else if (k === 'EN' && strong === 'L') kinds[i] = 'L'
  }
  // Numbers count as Arabic from here on.
  const side = (k: Kind | undefined): Kind => (k === undefined ? own : k === 'L' ? 'L' : 'R')
  // The two brackets of a pair go together: with the line when something inside runs its way, otherwise with what stands before them.
  const waiting: [string, number][] = []
  const pairs: [number, number][] = []
  chars.forEach((c, i) => {
    if (kinds[i] !== 'N') return
    if ('([{'.includes(c)) waiting.push([MIRROR[c]!, i])
    else if (')]}'.includes(c)) {
      const at = waiting.map(([close]) => close).lastIndexOf(c)
      if (at < 0) return
      pairs.push([waiting[at]![1], i])
      waiting.length = at
    }
  })
  for (const [from, to] of pairs.sort((a, b) => a[0] - b[0])) {
    const inside = kinds.slice(from + 1, to).filter((k) => k !== 'N').map(side)
    if (!inside.length) continue
    const before = side(kinds.slice(0, from).filter((k) => k !== 'N').at(-1))
    kinds[from] = kinds[to] = inside.includes(own) ? own : before
  }
  // Signs and spaces go with what is on both sides of them, otherwise with the line.
  for (let i = 0; i < n; i++) {
    if (kinds[i] !== 'N') continue
    let end = i
    while (kinds[end] === 'N') end++
    const [a, b] = [side(kinds[i - 1]), side(kinds[end])]
    for (; i < end; i++) kinds[i] = a === b ? a : own
    i--
  }
  const levels = kinds.map((k) => (k === 'R' ? 1 : k === 'L' ? (rtl ? 2 : 0) : 2))
  const order = chars.map((_, i) => i)
  for (let level = 2; level >= 1; level--) {
    for (let i = 0; i < n; i++) {
      if (levels[i]! < level) continue
      let end = i
      while (end < n && levels[end]! >= level) end++
      for (let [l, r] = [i, end - 1]; l < r; l++, r--) [order[l], order[r]] = [order[r]!, order[l]!]
      i = end
    }
  }
  return order.map((i) => (levels[i]! % 2 ? MIRROR[chars[i]!] ?? chars[i]! : chars[i]!)).join('')
}
