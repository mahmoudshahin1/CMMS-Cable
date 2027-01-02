import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { effectScope, ref, type EffectScope } from 'vue'
import { START } from '../model'
import { noChoices } from '../words'

const save = vi.hoisted(() => vi.fn())
vi.mock('../api', () => ({ flowApi: { save } }))
import type { FlowDetail } from '../api'
import { useFlowEditor } from '../editor'

const first = { from: START, out: 'done' } as const
const flow = (draft_at = 't0') => ({ id: 'f', key: null, subject: 'order', name_ar: 'فلو', name_en: '', draft_at, problems: [], versions: [], changed: false,
  draft: { start: { event: 'order_waiting', departments: [], hours: 2, title: { ar: '', en: '' }, x: 0, y: 0 }, first: null, nodes: [] } }) as unknown as FlowDetail
/** A database that refuses a page that has not seen the newest drawing. */
let stored = 't0', count = 0
let scope: EffectScope
let editor: ReturnType<typeof useFlowEditor>
beforeEach(() => {
  vi.useFakeTimers()
  stored = 't0'; count = 0
  save.mockReset().mockImplementation(async (_id: string, name: { ar: string }, draft: unknown, seen: string) => {
    await new Promise((r) => setTimeout(r, 2000))
    if (seen !== stored) throw { message: 'CONFLICT: flow_changed_elsewhere' }
    stored = `t${++count}`
    return { ...flow(stored), name_ar: name.ar, draft }
  })
  scope = effectScope()
  editor = scope.run(() => useFlowEditor(flow(), ref({ ar: noChoices(), en: noChoices() }), ref(false)))!
})
afterEach(() => { scope.stop(); vi.useRealTimers() })

describe('saving by itself', () => {
  it('saves a moment after the last change', async () => {
    editor.act.add(first, { kind: 'task' })
    expect(editor.state.value).toBe('waiting')
    await vi.advanceTimersByTimeAsync(4000)
    expect(save).toHaveBeenCalledTimes(1)
    expect(editor.state.value).toBe('saved')
  })
  it('on a slow connection two savings at once do not look like somebody else', async () => {
    editor.act.add(first, { kind: 'task' })
    await vi.advanceTimersByTimeAsync(1000)
    editor.act.add(first, { kind: 'task' })
    await vi.advanceTimersByTimeAsync(950)
    const one = editor.settled(), two = editor.settled()
    await vi.advanceTimersByTimeAsync(20000)
    expect([await one, await two, editor.state.value]).toEqual([true, true, 'saved'])
  })
  it('does not write over a drawing that somebody else saved, also when it is heard of from a trial', async () => {
    stored = 't9'
    editor.take({ ...flow('t9') })
    expect(editor.state.value).toBe('elsewhere')
    editor.act.add(first, { kind: 'task' })
    await vi.advanceTimersByTimeAsync(5000)
    expect(save).not.toHaveBeenCalled()
    expect(await editor.settled()).toBe(false)
    editor.reopen(flow('t9'))
    expect(editor.state.value).toBe('saved')
  })
  it('keeps the old name while the new one is empty, and saves the steps all the same', async () => {
    editor.act.name({ ar: '', en: '' })
    editor.act.add(first, { kind: 'task' })
    await vi.advanceTimersByTimeAsync(4000)
    expect(save.mock.calls[0]![1].ar).toBe('فلو')
    expect(editor.state.value).toBe('saved')
  })
  it('says so when it could not be saved, and saves nothing once given up', async () => {
    save.mockRejectedValue({ message: 'Failed to fetch' })
    editor.act.add(first, { kind: 'task' })
    expect(await editor.settled()).toBe(false)
    expect(editor.state.value).toBe('failed')
    const calls = save.mock.calls.length
    editor.giveUp()
    scope.stop()
    expect(save).toHaveBeenCalledTimes(calls)
  })
  it('each press is a step back of its own, typing is one', () => {
    const id = editor.act.add(first, { kind: 'task' })
    const node = () => editor.graph.value.nodes.find((n) => n.id === id)! as Extract<(typeof editor.graph.value.nodes)[number], { kind: 'task' }>
    editor.act.node({ ...node(), who: [{ who: 'requester' }] })
    editor.act.node({ ...node(), text: { ar: 'ا', en: '' } })
    editor.act.node({ ...node(), text: { ar: 'اك', en: '' } })
    editor.act.undo()
    expect(node().text.ar).toBe('')
    expect(node().who).toHaveLength(1)
    editor.act.undo()
    expect(node().who).toHaveLength(0)
  })
  it('so it is inside a notice: each recipient is a step, its text one', () => {
    const id = editor.act.add(first, { kind: 'action', do: 'notify' })
    type Notice = { do: 'notify'; to: { who: 'requester' | 'department_engineer' }[]; text: { ar: string; en: string } }
    const act = () => (editor.graph.value.nodes.find((n) => n.id === id) as unknown as { act: Notice }).act
    const set = (patch: Partial<Notice>) => editor.act.node({ ...editor.graph.value.nodes.find((n) => n.id === id)!, act: { ...act(), ...patch } } as never)
    set({ to: [{ who: 'requester' }] })
    set({ to: [{ who: 'requester' }, { who: 'department_engineer' }] })
    set({ text: { ar: 'ا', en: '' } })
    set({ text: { ar: 'اب', en: '' } })
    editor.act.undo()
    expect([act().text.ar, act().to.length]).toEqual(['', 2])
    editor.act.undo()
    expect(act().to).toHaveLength(1)
  })
})
