import { describe, expect, it } from 'vitest'
import { change, closeOpen, insert, link, place, remove } from '../edit'
import { begin, commit, redo, undo } from '../history'
import { isTidy, placed, tidy } from '../layout'
import { LIMIT, newId, nodeOf, openPorts, START, type FlowGraph, type FlowNode } from '../model'
import { overlap, boxesOf } from '../size'
import { compare, noChoices, renamed, wordsFor } from '../words'

const empty: FlowGraph = { start: { event: 'order_waiting', departments: [], hours: 2, title: { ar: '', en: '' }, x: 0, y: 0 }, first: null, nodes: [] }
const first = { from: START, out: 'done' } as const
const ar = wordsFor('ar', noChoices()), en = wordsFor('en', noChoices())
/** start → notice → approval (yes → end, no → end) */
function sample() {
  const a = insert(empty, first, { kind: 'action', do: 'notify' }, 'order')
  const b = insert(a.graph, { from: a.id, out: 'done' }, { kind: 'approval' }, 'order')
  const c = insert(b.graph, { from: b.id, out: 'yes' }, { kind: 'end', result: 'ok' }, 'order')
  const d = insert(c.graph, { from: b.id, out: 'no' }, { kind: 'end', result: 'refused' }, 'order')
  return { graph: d.graph, say: a.id, ask: b.id, yes: c.id, no: d.id }
}
const apart = (g: FlowGraph) => { const boxes = [...boxesOf(g).values()]; return !boxes.some((a, i) => boxes.some((b, j) => j > i && overlap(a, b))) }

describe('editing the drawing', () => {
  it('puts a step between two others and takes it out again', () => {
    const s = sample()
    const { graph, id } = insert(s.graph, { from: s.say, out: 'done' }, { kind: 'task' }, 'order')
    expect(nodeOf(graph, s.say)?.next).toEqual({ done: id })
    expect(nodeOf(graph, id)?.next).toEqual({ done: s.ask })
    expect(nodeOf(remove(graph, id), s.say)?.next).toEqual({ done: s.ask })
  })
  it('never calls a new step by the name of one that was removed', () => {
    const s = sample()
    const ids = new Set(Array.from({ length: 200 }, () => newId(remove(s.graph, s.ask))))
    expect(ids.size).toBe(200)
    expect(ids.has(s.ask)).toBe(false)
  })
  it('ends the open ways without passing the most steps a flow may have', () => {
    let g = empty
    for (let i = 0; i < LIMIT - 1; i++) g = insert(g, first, { kind: 'condition' }, 'order').graph
    g = closeOpen(g, 'order')
    expect(g.nodes.length).toBe(LIMIT)
    expect(openPorts(sample().graph)).toEqual([])
  })
})

describe('layout', () => {
  it('lays cards out with none on another, and leaves a drawing by hand alone', () => {
    const s = sample()
    const flat: FlowGraph = { ...s.graph, nodes: s.graph.nodes.map((n) => ({ ...n, x: 0, y: 0 })) }
    expect(apart(placed(flat))).toBe(true)
    expect(isTidy(tidy(flat))).toBe(true)
    const byHand = place(tidy(flat), s.ask, 20, 20)
    expect(placed(byHand)).toBe(byHand)
  })
})

describe('the way back', () => {
  it('counts typing in one box as one step', () => {
    let h = commit(begin('a'), 'ab', 'name')
    h = commit(h, 'abc', 'name')
    h = commit(h, 'abcd')
    expect(undo(h).now).toBe('abc')
    expect(undo(undo(h)).now).toBe('a')
    expect(redo(undo(h)).now).toBe('abcd')
  })
})

describe('what is different between two versions', () => {
  const s = sample()
  const lines = (now: FlowGraph) => compare(s.graph, now, 'order', en)
  it('says nothing when cards were only moved', () => expect(lines(place(s.graph, s.ask, 900, 900))).toEqual([]))
  it('names a step that was taken out, also when another kind has its id', () => {
    expect(lines(remove(s.graph, s.ask)).some((x) => x.startsWith('Removed “Approval”'))).toBe(true)
    const other = { ...nodeOf(s.graph, s.say)!, id: s.ask } as FlowNode
    const list = lines(change(s.graph, other))
    expect(list.some((x) => x.startsWith('New step')) && list.some((x) => x.startsWith('Removed “Approval”'))).toBe(true)
  })
  it('names a way that leads elsewhere, and another name of the first stage', () => {
    expect(lines(link(s.graph, { from: s.ask, out: 'no' }, s.yes)).join()).toContain('on “Refused”')
    expect(lines({ ...s.graph, start: { ...s.graph.start, title: { ar: 'جديد', en: 'New' } } }).join()).toContain('“New”')
  })
})

it('a question is named after who is asked until somebody names it', () => {
  const s = sample(), before = nodeOf(s.graph, s.ask) as FlowNode & { kind: 'approval' }
  const asked = renamed(before, { ...before, who: [{ who: 'requester' }] }, 'order', ar, en)
  expect(asked.title).toEqual({ ar: 'موافقة اللي عمل البلاغ', en: 'Approval of whoever reported it' })
  const mine = { ...asked, title: { ar: 'اسمي', en: 'Mine' } } as typeof before
  expect(renamed(mine, { ...mine, who: [{ who: 'technician' }] }, 'order', ar, en).title).toEqual({ ar: 'اسمي', en: 'Mine' })
})
