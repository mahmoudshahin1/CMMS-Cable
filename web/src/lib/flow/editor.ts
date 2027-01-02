// The open drawing: what it is now, what is chosen, the way back, and saving it by itself.
import { computed, onScopeDispose, ref, shallowRef, type Ref } from 'vue'
import { friendlyError } from '../adminUi'
import { flowApi, type FlowDetail } from './api'
import { change, closeOpen, insert, link, place, remove } from './edit'
import { begin, commit, redo, undo } from './history'
import { isTidy, placed, tidy } from './layout'
import { isMandatory, nodeOf, START, type Choice, type FlowGraph, type FlowNode, type L, type Port, type Problem } from './model'
import { renamed, wordsFor, type Choices } from './words'

type Doc = { name: L; graph: FlowGraph }
const docOf = (f: FlowDetail): Doc => ({ name: { ar: f.name_ar, en: f.name_en }, graph: placed(f.draft) })
const SAVE_AFTER = 900
/** A flow keeps the name it had until the new one is long enough. */
export const named = (name: L) => name.ar.trim().length >= 2
/** Typing in one box is one step back; each press of a button is a step of its own. */
const typed = (what: string, patch: object) => (Object.keys(patch).every((k) => ['title', 'text', 'hours', 'due'].includes(k)) ? `${what}:${Object.keys(patch).sort().join()}` : null)
/** What changed in a step, one level deeper for what the system does and for a question's number. */
function changedIn(before: FlowNode, node: FlowNode): object {
  const top = Object.fromEntries(Object.entries(node).filter(([k, v]) => v !== before[k as keyof FlowNode]))
  if (before.kind === 'action' && node.kind === 'action' && before.act.do === 'notify' && node.act.do === 'notify' && JSON.stringify({ ...before.act, text: 0 }) === JSON.stringify({ ...node.act, text: 0 })) { delete top.act; top.text = 1 }
  if (before.kind === 'condition' && node.kind === 'condition' && typeof node.test.value === 'number' && JSON.stringify({ ...before.test, value: 0 }) === JSON.stringify({ ...node.test, value: 0 })) { delete top.test; top.hours = 1 }
  return top
}

export function useFlowEditor(initial: FlowDetail, choices: Ref<{ ar: Choices; en: Choices }>, arabic: Ref<boolean>) {
  const flow = shallowRef(initial)
  const history = shallowRef(begin(docOf(initial)))
  const saved = shallowRef(history.value.now)
  const problems = shallowRef<Problem[]>(initial.problems)
  const selected = ref<string | null>(null)
  const state = ref<'saved' | 'waiting' | 'saving' | 'failed' | 'elsewhere'>('saved')
  const error = ref('')
  const doc = computed(() => history.value.now)
  const graph = computed(() => doc.value.graph)
  const subject = initial.subject
  let timer: ReturnType<typeof setTimeout> | undefined
  let going: Promise<void> | null = null

  /** What the database says now. A drawing that changed there without this page is not to be saved over. */
  function take(next: FlowDetail, ours = false) {
    if (!ours && next.draft_at !== flow.value.draft_at) { clearTimeout(timer); state.value = 'elsewhere'; error.value = friendlyError('flow_changed_elsewhere', arabic.value); return }
    flow.value = next
    problems.value = next.problems
  }
  async function write(): Promise<void> {
    clearTimeout(timer)
    while (going) await going
    const sent = doc.value
    if (sent === saved.value || state.value === 'elsewhere') return
    state.value = 'saving'
    going = (async () => {
      try {
        const next = await flowApi.save(flow.value.id, named(sent.name) ? sent.name : { ar: flow.value.name_ar, en: sent.name.en }, sent.graph, flow.value.draft_at)
        saved.value = sent
        take(next, true)
        error.value = ''
        state.value = doc.value === sent ? 'saved' : 'waiting'
      } catch (cause) {
        const text = `${(cause as { message?: string })?.message ?? cause}`
        state.value = /flow_changed_elsewhere/.test(text) ? 'elsewhere' : 'failed'
        error.value = friendlyError(cause, arabic.value)
      }
    })()
    await going
    going = null
    if ((state.value as string) === 'waiting') later()
  }
  function later(after = SAVE_AFTER) { clearTimeout(timer); timer = setTimeout(() => void write(), after) }
  /** Everything on the page is in the database; false = it could not be saved. */
  async function settled(): Promise<boolean> {
    await write()
    if (doc.value !== saved.value && state.value !== 'elsewhere' && state.value !== 'failed') await write()
    return doc.value === saved.value
  }
  let given = false
  /** The admin leaves without what could not be saved. */
  const giveUp = () => { given = true }
  onScopeDispose(() => { clearTimeout(timer); if (!given && doc.value !== saved.value) void write() })

  function put(next: Doc, tag: string | null = null) {
    const before = history.value
    history.value = commit(before, next, tag)
    if (history.value !== before) changed()
  }
  function changed() {
    if (state.value === 'elsewhere') return
    if (doc.value === saved.value) { clearTimeout(timer); state.value = 'saved'; return }
    state.value = 'waiting'
    later()
  }
  /** While nobody has placed cards by hand, the drawing stays laid out by itself. */
  function reshape(make: (g: FlowGraph) => FlowGraph) {
    const now = doc.value
    const next = make(now.graph)
    if (next !== now.graph) put({ ...now, graph: isTidy(now.graph) ? tidy(next) : next })
  }
  const act = {
    name: (name: L) => put({ ...doc.value, name }, 'name'),
    start: (patch: Partial<FlowGraph['start']>, tag = typed('start', patch)) => put({ ...doc.value, graph: { ...graph.value, start: { ...graph.value.start, ...patch } } }, tag),
    node(node: FlowNode) {
      const before = nodeOf(graph.value, node.id)
      if (before) put({ ...doc.value, graph: change(graph.value, renamed(before, node, subject, wordsFor('ar', choices.value.ar), wordsFor('en', choices.value.en))) }, typed(`node:${node.id}`, changedIn(before, node)))
    },
    add(port: Port, choice: Choice): string {
      let id = ''
      reshape((g) => { const made = insert(g, port, choice, subject); id = made.id; return made.graph })
      selected.value = id
      return id
    },
    connect: (port: Port, to: string | null) => reshape((g) => link(g, port, to)),
    remove(id: string) {
      if (id === START || isMandatory(nodeOf(graph.value, id))) return
      reshape((g) => remove(g, id))
      selected.value = null
    },
    move: (id: string, x: number, y: number) => put({ ...doc.value, graph: place(graph.value, id, x, y) }),
    tidy: () => put({ ...doc.value, graph: tidy(graph.value) }),
    close: () => reshape((g) => closeOpen(g, subject)),
    undo() { const h = undo(history.value); if (h !== history.value) { history.value = h; changed() } },
    redo() { const h = redo(history.value); if (h !== history.value) { history.value = h; changed() } },
  }
  /** Opens what the database holds, in place of what is on the page. */
  function reopen(next: FlowDetail) {
    clearTimeout(timer)
    history.value = begin(docOf(next))
    saved.value = history.value.now
    selected.value = null
    state.value = 'saved'
    error.value = ''
    take(next, true)
  }
  const chosen = computed(() => (selected.value === START || nodeOf(graph.value, selected.value) ? selected.value : null))
  return {
    flow, doc, graph, subject, problems, selected: chosen, state, error, act, take, reopen, settled, giveUp,
    select: (id: string | null) => { selected.value = id },
    canUndo: computed(() => history.value.past.length > 0), canRedo: computed(() => history.value.future.length > 0),
  }
}
export type FlowEditor = ReturnType<typeof useFlowEditor>
