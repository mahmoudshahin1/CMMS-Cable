// The drawing as a numbered list with steps inside outcomes: the way in on phones and for screen readers.
import { mayStayOpen, nextOf, nodeOf, orderOf, outcomesOf, START, type FlowGraph, type FlowNode, type Outcome, type Port } from './model'

export type Item = { type: 'step'; node: FlowNode; from: Port | null; branches: { out: Outcome; items: Item[] }[] } | { type: 'jump'; node: FlowNode; from: Port } | { type: 'open'; from: Port; may: boolean }

/** `loose` = steps that nothing leads to. */
export function outlineOf(graph: FlowGraph): { main: Item[]; loose: Item[][] } {
  const drawn = new Set<string>()
  /** One way down: steps under each other until it ends, splits, or meets a step already shown. */
  const way = (first: Port): Item[] => {
    const items: Item[] = []
    let port: Port | null = first
    while (port) {
      const from: Port = port
      const node = nodeOf(graph, nextOf(graph, from))
      if (!node) { items.push({ type: 'open', from, may: mayStayOpen(nodeOf(graph, from.from), from.out) }); break }
      if (drawn.has(node.id)) { items.push({ type: 'jump', node, from }); break }
      drawn.add(node.id)
      const outs = outcomesOf(node)
      items.push({ type: 'step', node, from, branches: outs.length > 1 ? outs.map((out) => ({ out, items: way({ from: node.id, out }) })) : [] })
      port = outs.length === 1 ? { from: node.id, out: outs[0]! } : null
    }
    return items
  }
  const main = way({ from: START, out: 'done' })
  const order = orderOf(graph)
  const loose: Item[][] = []
  for (const node of [...graph.nodes].sort((a, b) => order.get(a.id)! - order.get(b.id)!)) {
    if (drawn.has(node.id)) continue
    drawn.add(node.id)
    const outs = outcomesOf(node)
    loose.push([{ type: 'step', node, from: null, branches: outs.length > 1 ? outs.map((out) => ({ out, items: way({ from: node.id, out }) })) : [] }, ...(outs.length === 1 ? way({ from: node.id, out: outs[0]! }) : [])])
  }
  return { main, loose }
}
