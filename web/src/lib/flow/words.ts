// The drawing in words: names and second lines of the cards, and what is different between two versions.
import { EVENTS, fieldOf, nextOf, nodeOf, outcomeName, outcomesOf, PRIORITIES, RESULTS, STAGES, VARIABLES, WHO, type Act, type FlowGraph, type FlowNode, type FlowStart, type L, type Priority, type Subject, type Test, type Who } from './model'

export type Option = { value: string; label: string }
/** The names a flow can point at, in the language of the page. */
export type Choices = { departments: Option[]; roles: Option[]; machines: Option[]; people: Option[]; requests: Option[]; reasons: string[] }
export const noChoices = (): Choices => ({ departments: [], roles: [], machines: [], people: [], requests: [], reasons: [] })

export const TRADES: Record<string, L> = { mechanical: { ar: 'ميكانيكا', en: 'mechanical' }, electrical: { ar: 'كهربا', en: 'electrical' } }
export const YES_NO: Record<string, L> = { yes: { ar: 'أيوه', en: 'yes' }, no: { ar: 'لأ', en: 'no' } }
export const SHIFTS: Record<string, L> = { shift1: { ar: 'الأولى', en: 'first' }, shift2: { ar: 'التانية', en: 'second' }, shift3: { ar: 'التالتة', en: 'third' } }

export function wordsFor(lang: 'ar' | 'en', c: Choices) {
  const t = (ar: string, en: string) => (lang === 'ar' ? ar : en)
  const l = (text: L | undefined) => (lang === 'en' ? text?.en.trim() || text?.ar : text?.ar.trim() || text?.en) ?? ''
  const join = (items: string[], all = false) => (items.length < 2 ? (items[0] ?? '') : `${items.slice(0, -1).join(t('، ', ', '))} ${all ? t('و', 'and ') : t('أو ', 'or ')}${items.at(-1)}`)
  const label = (list: Option[], value: string) => list.find((o) => o.value === value)?.label ?? value
  const some = (items: string[], all = false) => (items.length > 3 ? t(`${join(items.slice(0, 2)).replace(' أو ', '، ')} و${items.length - 2} غيرهم`, `${items.slice(0, 2).join(', ')} and ${items.length - 2} more`) : join(items, all))
  const who = (w: Who): string => {
    if (w.who === 'roles') return w.roles?.length ? some(w.roles.map((r) => label(c.roles, r))) : t('دور لسه متحددش', 'a role not chosen yet')
    if (w.who === 'people') return w.people?.length ? some(w.people.map((p) => label(c.people, p))) : t('ناس لسه متحددوش', 'people not chosen yet')
    return l(WHO[w.who].name)
  }
  const whoAll = (list: Who[], all = false) => (list.length ? some(list.map(who), all) : t('لسه محدش متحدد', 'nobody chosen yet'))
  const hours = (n: number | null | undefined) => {
    if (!n) return '…'
    if (n < 1) { const m = Math.round(n * 60); return t(`${m} دقيقة`, `${m} minutes`) }
    if (n >= 24 && n % 24 === 0) { const d = n / 24; return d === 1 ? t('يوم', 'a day') : d === 2 ? t('يومين', '2 days') : t(`${d} ${d < 11 ? 'أيام' : 'يوم'}`, `${d} days`) }
    return n === 1 ? t('ساعة', 'an hour') : n === 2 ? t('ساعتين', '2 hours') : t(`${n} ${n < 11 ? 'ساعات' : 'ساعة'}`, `${n} hours`)
  }
  /** What a yes/no question about this field can pick from. */
  const named = (list: Record<string, L>): Option[] => Object.entries(list).map(([v, text]) => ({ value: v, label: l(text) }))
  const optionsOf = (field: string): Option[] => {
    switch (field) {
      case 'trade': return named(TRADES)
      case 'priority': return named(PRIORITIES)
      case 'shift': return named(SHIFTS)
      case 'urgent': return named(YES_NO)
      case 'department': return c.departments
      case 'machine': return c.machines
      case 'kind': return c.requests
      case 'reason': return c.reasons.map((r) => ({ value: r, label: r }))
      default: return []
    }
  }
  const value = (field: string, v: string) => label(optionsOf(field), v)
  const test = (x: Test, subject: Subject): string => {
    const field = fieldOf(subject, x.field)
    const name = l(field?.name) || x.field
    if (Array.isArray(x.value)) return t(`${name}: ${some(x.value.map((v) => value(x.field, v))) || '…'}؟`, `${name}: ${some(x.value.map((v) => value(x.field, v))) || '…'}?`)
    const amount = `${Number.isFinite(x.value) ? x.value : '…'} ${l(field?.unit)}`
    return x.op === '>=' ? t(`${name}: ${amount} أو أكتر؟`, `${name}: ${amount} or more?`) : t(`${name}: أقل من ${amount}؟`, `${name}: less than ${amount}?`)
  }
  const action = (a: Act): string => {
    if (a.do === 'priority') return t(`خلّي الأولوية ${l(PRIORITIES[a.value])}`, `Make the priority ${l(PRIORITIES[a.value]).toLowerCase()}`)
    const to = a.to.length ? whoAll(a.to, true) : '…'
    return a.msg === 'new_order' ? t(`بلّغ ${to} بالعطل`, `Tell ${to} about the fault`) : a.msg === 'done' ? t(`قول لـ ${to} إن العطل خلص`, `Tell ${to} the fault is repaired`) : t(`إشعار لـ ${to}`, `Notice to ${to}`)
  }
  /** {machine} in a text is shown the way its button is called. */
  const written = (text: L) => l(text).replace(/\{([a-z]+)\}/g, (all, key: string) => (VARIABLES[key] ? `[${l(VARIABLES[key])}]` : all))
  const LATE: Record<string, string> = { remind: t('وبعدها تذكير', 'then a reminder'), escalate: t('وبعدها تتصعّد', 'then it is passed on'), yes: t('وبعدها تتحسب موافقة', 'then it counts as approved'), no: t('وبعدها تتحسب رفض', 'then it counts as refused'), done: t('وبعدها تكمل', 'then it goes on') }

  /** The name a step has until somebody gives it one. */
  const title = (n: FlowNode, subject: Subject): string => {
    switch (n.kind) {
      case 'stage': return l(STAGES[n.stage].name)
      case 'approval': return n.who.length ? t(`موافقة ${whoAll(n.who, n.need === 'all')}`, `Approval of ${whoAll(n.who, n.need === 'all')}`) : t('موافقة', 'Approval')
      case 'task': return n.who.length ? t(`مهمة على ${whoAll(n.who)}`, `Task for ${whoAll(n.who)}`) : t('مهمة', 'Task')
      case 'condition': return test(n.test, subject)
      case 'wait': return t(`استنى ${hours(n.hours)}`, `Wait ${hours(n.hours)}`)
      case 'action': return action(n.act)
      case 'end': return l(RESULTS[n.result])
    }
  }
  /** What is on the card: the name somebody gave it, otherwise its own. */
  const name = (n: FlowNode, subject: Subject) => l(n.title) || title(n, subject)
  /** The quiet second line of a card. */
  const about = (n: FlowNode, subject: Subject): string => {
    switch (n.kind) {
      case 'stage': {
        const r = n.rules
        const list = n.stage === 'inProgress' ? [r.allow_pending_parts === false && t('من غير انتظار قطع غيار', 'no waiting for parts')]
          : n.stage === 'completed' ? [r.require_root_cause && t('السبب مطلوب', 'cause needed'), r.require_failure_code && t('كود العطل مطلوب', 'code needed'), r.require_photo && t('صورة مطلوبة', 'photo needed')]
            : n.stage === 'verified' ? [r.required ? t('لازم قبل القفل', 'needed before closing') : t('ينفع تتفوّت', 'may be skipped')]
              : n.stage === 'verifiedClosed' ? [r.reviewer_must_differ !== false && t('حد غير اللي صلّح', 'not whoever repaired it'), r.auto_close_hours ? t(`لوحده بعد ${hours(r.auto_close_hours)}`, `by itself after ${hours(r.auto_close_hours)}`) : ''] : []
        return list.filter(Boolean).join(t('، ', ', ')) || l(STAGES[n.stage].hint)
      }
      case 'approval': case 'task': {
        const text = written(n.text)
        return [l(n.title) ? whoAll(n.who, n.kind === 'approval' && n.need === 'all') : '', text, n.hours ? `${t('خلال', 'within')} ${hours(n.hours)} ${LATE[n.late] ?? ''}` : ''].filter(Boolean).join(' · ') || t('من غير مهلة', 'no time limit')
      }
      case 'condition': return l(n.title) ? test(n.test, subject) : t('السيستم بيجاوب لوحده', 'the system answers')
      case 'wait': return t('وبعدين يكمل لوحده', 'then it goes on')
      case 'action': return n.act.do === 'notify' && n.act.msg === 'text' ? written(n.act.text) || t('لسه من غير نص', 'no text yet') : t('بيتعمل لوحده على طول', 'done at once')
      case 'end': return ''
    }
  }
  const start = (s: FlowStart) => `${l(EVENTS[s.event]?.name) || '…'}${EVENTS[s.event]?.hours && s.hours ? ` (${hours(s.hours)})` : ''}`
  const scope = (s: FlowStart) => (s.departments.length ? some(s.departments.map((d) => label(c.departments, d))) : t('كل الأقسام', 'every department'))
  /** "… then …": the way through the first outcomes, a few steps at most. */
  const steps = (graph: FlowGraph, subject: Subject): string => {
    const list: string[] = []
    const seen = new Set<string>()
    let id = graph.first
    while (id && !seen.has(id)) {
      seen.add(id)
      const n = nodeOf(graph, id)
      if (!n || n.kind === 'end') break
      list.push(name(n, subject))
      id = nextOf(graph, { from: n.id, out: outcomesOf(n)[0]! })
    }
    return list.slice(0, 5).join(t(' ← ', ' → ')) + (list.length > 5 ? '…' : '')
  }
  return { t, l, join, optionsOf, who, whoAll, hours, value, test, action, written, title, name, about, start, scope, steps }
}
export type Words = ReturnType<typeof wordsFor>

/** Names for the people who get a question: the step's own, kept in both languages until somebody writes another. */
const automatic = (n: FlowNode, subject: Subject, ar: Words, en: Words): L => ({ ar: ar.title(n, subject).slice(0, 80), en: en.title(n, subject).slice(0, 80) })
export function renamed(before: FlowNode, after: FlowNode, subject: Subject, ar: Words, en: Words): FlowNode {
  if ((after.kind !== 'approval' && after.kind !== 'task') || after.title.ar !== before.title.ar || after.title.en !== before.title.en) return after
  const old = automatic(before, subject, ar, en)
  const next = automatic(after, subject, ar, en)
  return { ...after, title: { ar: !before.title.ar.trim() || before.title.ar === old.ar ? next.ar : before.title.ar, en: !before.title.en.trim() || before.title.en === old.en ? next.en : before.title.en } }
}

/** Without where it stands and where it leads. */
const content = (n: FlowNode) => JSON.stringify({ ...n, x: 0, y: 0, title: null, next: null })
/** What is different between two versions, one plain line each. Moving cards about is no change. */
export function compare(old: FlowGraph, now: FlowGraph, subject: Subject, w: Words): string[] {
  const { t, l } = w
  const list: string[] = []
  const name = (n: FlowNode | undefined) => (n ? t(`«${w.name(n, subject)}»`, `“${w.name(n, subject)}”`) : t('ولا حاجة', 'nothing'))
  const bare = (s: FlowStart) => JSON.stringify({ ...s, x: 0, y: 0, due: null, title: null })
  if (bare(old.start) !== bare(now.start)) list.push(t(`بيبدأ دلوقتي لما ${w.start(now.start)} (${w.scope(now.start)})`, `It now starts when ${w.start(now.start)} (${w.scope(now.start)})`))
  for (const p of Object.keys(PRIORITIES) as Priority[]) if (old.start.due?.[p] !== now.start.due?.[p]) list.push(t(`مهلة الأولوية "${l(PRIORITIES[p])}" بقت ${w.hours(now.start.due?.[p])} بدل ${w.hours(old.start.due?.[p])}`, `“${l(PRIORITIES[p])}” now has ${w.hours(now.start.due?.[p])} instead of ${w.hours(old.start.due?.[p])}`))
  if (l(old.start.title) !== l(now.start.title)) list.push(t(`اسم المرحلة الأولى بقى «${l(now.start.title) || 'مفتوح'}»`, `The first stage is now called “${l(now.start.title) || 'Open'}”`))
  for (const node of now.nodes) {
    const before = nodeOf(old, node.id)
    if (!before || before.kind !== node.kind) { list.push(t(`خطوة جديدة: ${name(node)}`, `New step: ${name(node)}`)); continue }
    if (content(before) !== content(node)) list.push(t(`اتغيّرت ${name(node)}: ${w.about(node, subject) || w.title(node, subject)}`, `Changed ${name(node)}: ${w.about(node, subject) || w.title(node, subject)}`))
    else if (JSON.stringify(before.title) !== JSON.stringify(node.title) && name(before) !== name(node)) list.push(t(`اسم ${name(before)} بقى ${name(node)}`, `${name(before)} is now called ${name(node)}`))
    for (const out of outcomesOf(node)) {
      const a = nextOf(old, { from: node.id, out })
      const b = nextOf(now, { from: node.id, out })
      if (a === b) continue
      const at = outcomesOf(node).length > 1 ? t(` لو «${l(outcomeName(node, out))}»`, ` on “${l(outcomeName(node, out))}”`) : ''
      list.push(t(`بعد ${name(node)}${at} بقى ييجي ${name(nodeOf(now, b))}`, `After ${name(node)}${at} now comes ${name(nodeOf(now, b))}`))
    }
  }
  if (old.first !== now.first) list.push(t(`أول خطوة بقت ${name(nodeOf(now, now.first))}`, `The first step is now ${name(nodeOf(now, now.first))}`))
  for (const node of old.nodes) if (nodeOf(now, node.id)?.kind !== node.kind) list.push(t(`اتشالت ${name(node)}`, `Removed ${name(node)}`))
  return list
}
