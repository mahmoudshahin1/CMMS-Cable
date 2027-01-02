// What a flow is made of: its kinds of step, the outcomes of each, and how a new one starts.
// The database (supabase/migrations/*_flow_engine.sql) walks the same drawing.
export type L = { ar: string; en: string }
export type Subject = 'order' | 'internal_stop' | 'request'
export type StageKey = 'assigned' | 'inProgress' | 'completed' | 'verified' | 'verifiedClosed'
export type WhoKind = 'trade_supervisors' | 'department_supervisors' | 'department_engineer' | 'section_workshop' | 'making_workshop' | 'requester' | 'technician' | 'roles' | 'people'
export type Who = { who: WhoKind; roles?: string[]; people?: string[] }
export type Priority = 'critical' | 'high' | 'medium' | 'low'
export type Test = { field: string; op: 'in' | '>=' | '<'; value: string[] | number }
export type Act = { do: 'notify'; to: Who[]; msg: 'new_order' | 'done' | 'text'; text: L; whatsapp: boolean } | { do: 'priority'; value: Priority }
export type Rules = Partial<Record<'allow_pending_parts' | 'require_root_cause' | 'require_failure_code' | 'require_photo' | 'required' | 'reviewer_must_differ', boolean>> & { auto_close_hours?: number }
type Base = { id: string; x: number; y: number; title: L }
type To = string | null
export type Late = 'remind' | 'escalate' | 'yes' | 'no' | 'done'
type Asked = { who: Who[]; text: L; note_required: boolean; hours: number | null; late: Late; late_to: Who[] }
export type FlowNode =
  | (Base & { kind: 'stage'; stage: StageKey; rules: Rules; next: { done: To } })
  | (Base & Asked & { kind: 'approval'; need: 'any' | 'all'; next: { yes: To; no: To } })
  | (Base & Asked & { kind: 'task'; next: { done: To } })
  | (Base & { kind: 'condition'; test: Test; next: { yes: To; no: To } })
  | (Base & { kind: 'wait'; hours: number; next: { done: To } })
  | (Base & { kind: 'action'; act: Act; next: { done: To } })
  | (Base & { kind: 'end'; result: 'ok' | 'refused' | 'none'; next: Record<string, never> })
export type FlowStart = { event: string; departments: string[]; due?: Record<Priority, number>; hours?: number; title: L; x: number; y: number }
export type FlowGraph = { start: FlowStart; first: To; nodes: FlowNode[] }
export type Kind = FlowNode['kind']
export type NodeOf<K extends Kind> = Extract<FlowNode, { kind: K }>
export type Outcome = 'yes' | 'no' | 'done'
/** Where a line starts: an outcome of a step, or the start card. */
export type Port = { from: string; out: Outcome }
export type Problem = { node: string | null; stops: boolean; ar: string; en: string }

export const START = 'start'
export const LIMIT = 60
export const empty = (): L => ({ ar: '', en: '' })

export const KINDS: Record<Kind, { name: L; hint: L }> = {
  stage: { name: { ar: 'مرحلة في البلاغ', en: 'Stage of the report' }, hint: { ar: 'الفني أو المشرف بيوصل البلاغ ليها من الموبايل', en: 'The repair reaches it from the phone' } },
  approval: { name: { ar: 'موافقة', en: 'Approval' }, hint: { ar: 'حد يوافق أو يرفض قبل ما يكمل', en: 'Somebody approves or refuses first' } },
  task: { name: { ar: 'مهمة لحد', en: 'Task for somebody' }, hint: { ar: 'حد يعمل حاجة ويدوس تم', en: 'Somebody does something, then presses done' } },
  condition: { name: { ar: 'شرط', en: 'Condition' }, hint: { ar: 'السيستم يجاوب أيوه أو لأ ويختار الطريق', en: 'The system answers yes or no and picks the way' } },
  wait: { name: { ar: 'انتظار', en: 'Wait' }, hint: { ar: 'يستنى عدد ساعات وبعدين يكمل', en: 'Waits some hours, then goes on' } },
  action: { name: { ar: 'السيستم يعمل', en: 'The system does it' }, hint: { ar: 'إشعار أو تغيير أولوية', en: 'A notice, or another priority' } },
  end: { name: { ar: 'نهاية', en: 'End' }, hint: { ar: 'الفلو يقف هنا', en: 'The flow stops here' } },
}
/** The stages of a repair, in order. The optional ones may be left out of a drawing. */
export const STAGES: Record<StageKey, { name: L; optional: boolean; hint: L }> = {
  assigned: { name: { ar: 'اتحدد فني', en: 'Assigned' }, optional: true, hint: { ar: 'المشرف يوزّع العطل على فني. من غيرها المشرف يبدأ التصليح بنفسه.', en: 'The lead gives the fault to a technician. Without it the lead starts the repair.' } },
  inProgress: { name: { ar: 'شغالين فيه', en: 'In work' }, optional: false, hint: { ar: 'التصليح بدأ.', en: 'The repair has started.' } },
  completed: { name: { ar: 'اتصلح', en: 'Repaired' }, optional: false, hint: { ar: 'اللي بيصلّح قفل شغله.', en: 'Whoever repairs has finished.' } },
  verified: { name: { ar: 'الإنتاج جرّب', en: 'Tested by production' }, optional: true, hint: { ar: 'الإنتاج يجرّب الماكينة. من غيرها مفيش خطوة تجربة.', en: 'Production tries the machine. Without it there is no test.' } },
  verifiedClosed: { name: { ar: 'اتقفل', en: 'Closed' }, optional: false, hint: { ar: 'المهندس أو المشرف راجع وقفل.', en: 'The engineer or lead has reviewed and closed it.' } },
}
export const RESULTS: Record<NodeOf<'end'>['result'], L> = { ok: { ar: 'انتهى بالموافقة', en: 'Ends approved' }, refused: { ar: 'انتهى بالرفض', en: 'Ends refused' }, none: { ar: 'انتهى', en: 'Ends' } }
export const PRIORITIES: Record<Priority, L> = { critical: { ar: 'حرج', en: 'Critical' }, high: { ar: 'عالي', en: 'High' }, medium: { ar: 'متوسط', en: 'Medium' }, low: { ar: 'عادي', en: 'Low' } }
export const WHO: Record<WhoKind, { name: L; subjects: Subject[] }> = {
  trade_supervisors: { name: { ar: 'مشرفين الصيانة (نفس التخصص)', en: 'maintenance leads of the same trade' }, subjects: ['order'] },
  department_supervisors: { name: { ar: 'مشرفين إنتاج القسم', en: 'the department’s production supervisors' }, subjects: ['order', 'internal_stop', 'request'] },
  department_engineer: { name: { ar: 'مهندس القسم', en: 'the department’s engineer' }, subjects: ['order', 'internal_stop', 'request'] },
  section_workshop: { name: { ar: 'ورشة القسم', en: 'the department’s workshop' }, subjects: ['order', 'internal_stop', 'request'] },
  making_workshop: { name: { ar: 'ورشة التصنيع', en: 'the making workshop' }, subjects: ['request'] },
  requester: { name: { ar: 'اللي عمل البلاغ', en: 'whoever reported it' }, subjects: ['order', 'internal_stop', 'request'] },
  technician: { name: { ar: 'الفني اللي على البلاغ', en: 'the technician on it' }, subjects: ['order'] },
  roles: { name: { ar: 'دور معيّن', en: 'people of a role' }, subjects: ['order', 'internal_stop', 'request'] },
  people: { name: { ar: 'ناس بالاسم', en: 'people by name' }, subjects: ['order', 'internal_stop', 'request'] },
}

export const SUBJECTS: Record<Subject, L> = { order: { ar: 'بلاغات الصيانة', en: 'Fault reports' }, internal_stop: { ar: 'التوقفات الداخلية', en: 'Internal stops' }, request: { ar: 'الطلبات', en: 'Requests' } }
/** What can start a flow. The first of each subject is the report itself. */
export const EVENTS: Record<string, { subject: Subject; name: L; hours?: L }> = {
  order_new: { subject: 'order', name: { ar: 'بلاغ صيانة جديد يتعمل', en: 'a new fault report is made' } },
  order_waiting: { subject: 'order', name: { ar: 'بلاغ يعدّي عليه وقت ومحدش بدأ فيه', en: 'nobody has started a report for some time' }, hours: { ar: 'بعد كام ساعة؟', en: 'After how many hours?' } },
  order_late: { subject: 'order', name: { ar: 'بلاغ يتأخر عن المهلة بتاعته', en: 'a report is past its time' } },
  order_started: { subject: 'order', name: { ar: 'التصليح يبدأ', en: 'a repair starts' } },
  order_hold: { subject: 'order', name: { ar: 'بلاغ يقف مستني قطع غيار', en: 'a report waits for parts' } },
  order_transferred: { subject: 'order', name: { ar: 'بلاغ يتحوّل لتخصص تاني', en: 'a report goes to the other trade' } },
  order_done: { subject: 'order', name: { ar: 'العطل يتصلح', en: 'a fault is repaired' } },
  order_back: { subject: 'order', name: { ar: 'العطل يرجع بعد ما اتصلح', en: 'a fault comes back' } },
  order_closed: { subject: 'order', name: { ar: 'بلاغ يتقفل', en: 'a report is closed' } },
  stop_new: { subject: 'internal_stop', name: { ar: 'توقف داخلي يتسجل', en: 'an internal stop is logged' } },
  request_new: { subject: 'request', name: { ar: 'طلب جديد يتبعت', en: 'a new request is sent' } },
  request_done: { subject: 'request', name: { ar: 'طلب يخلص', en: 'a request is finished' } },
  request_refused: { subject: 'request', name: { ar: 'طلب يترفض', en: 'a request is refused' } },
}

export type Field = { key: string; kind: 'list' | 'number'; name: L; unit?: L }
export const FIELDS: Record<Subject, Field[]> = {
  order: [
    { key: 'trade', kind: 'list', name: { ar: 'نوع العطل', en: 'Trade' } }, { key: 'priority', kind: 'list', name: { ar: 'الأولوية', en: 'Priority' } },
    { key: 'department', kind: 'list', name: { ar: 'القسم', en: 'Department' } }, { key: 'machine', kind: 'list', name: { ar: 'الماكينة', en: 'Machine' } },
    { key: 'shift', kind: 'list', name: { ar: 'الوردية', en: 'Shift' } },
    { key: 'minutes', kind: 'number', name: { ar: 'مدة العطل لحد دلوقتي', en: 'How long it has been down' }, unit: { ar: 'دقيقة', en: 'minutes' } },
    { key: 'repeats', kind: 'number', name: { ar: 'عدد أعطال الماكينة في 30 يوم', en: 'Faults of the machine in 30 days' }, unit: { ar: 'عطل', en: 'faults' } },
  ],
  internal_stop: [
    { key: 'reason', kind: 'list', name: { ar: 'سبب التوقف', en: 'Cause' } }, { key: 'department', kind: 'list', name: { ar: 'القسم', en: 'Department' } },
    { key: 'machine', kind: 'list', name: { ar: 'الماكينة', en: 'Machine' } }, { key: 'shift', kind: 'list', name: { ar: 'الوردية', en: 'Shift' } },
    { key: 'minutes', kind: 'number', name: { ar: 'مدة التوقف', en: 'How long' }, unit: { ar: 'دقيقة', en: 'minutes' } },
  ],
  request: [
    { key: 'kind', kind: 'list', name: { ar: 'نوع الطلب', en: 'Kind of request' } }, { key: 'urgent', kind: 'list', name: { ar: 'مستعجل', en: 'Urgent' } },
    { key: 'department', kind: 'list', name: { ar: 'القسم', en: 'Department' } }, { key: 'machine', kind: 'list', name: { ar: 'الماكينة', en: 'Machine' } },
  ],
}
export const fieldOf = (subject: Subject, key: string) => FIELDS[subject].find((f) => f.key === key)
/** What a notice can fill in by itself. */
export const VARIABLES: Record<string, L> = {
  machine: { ar: 'الماكينة', en: 'machine' }, title: { ar: 'العنوان', en: 'title' }, code: { ar: 'رقم البلاغ', en: 'number' }, by: { ar: 'اللي بلّغ', en: 'reporter' }, minutes: { ar: 'المدة بالدقايق', en: 'minutes' }, reason: { ar: 'سبب التوقف', en: 'cause' },
}
export const variablesFor = (subject: Subject) => (subject === 'internal_stop' ? ['machine', 'reason', 'minutes', 'by'] : subject === 'request' ? ['machine', 'title', 'code', 'by'] : ['machine', 'title', 'code', 'by', 'minutes'])

export const outcomesOf = (node: FlowNode | undefined): Outcome[] => (!node ? ['done'] : node.kind === 'approval' || node.kind === 'condition' ? ['yes', 'no'] : node.kind === 'end' ? [] : ['done'])
export function outcomeName(node: FlowNode | undefined, out: Outcome): L {
  if (node?.kind === 'approval') return out === 'yes' ? { ar: 'وافق', en: 'Approved' } : { ar: 'رفض', en: 'Refused' }
  if (node?.kind === 'condition') return out === 'yes' ? { ar: 'أيوه', en: 'Yes' } : { ar: 'لأ', en: 'No' }
  return node?.kind === 'task' ? { ar: 'تم', en: 'Done' } : { ar: 'بعدها', en: 'Then' }
}
/** A refusal need not lead anywhere: then nobody can refuse. */
export const mayStayOpen = (node: FlowNode | undefined, out: Outcome) => node?.kind === 'approval' && out === 'no'
export const isMandatory = (node: FlowNode | undefined) => node?.kind === 'stage' && !STAGES[node.stage].optional

/** What the "next step" menu offers. */
export type Choice = { kind: 'approval' | 'task' | 'condition' | 'wait' } | { kind: 'action'; do: Act['do'] } | { kind: 'end'; result: NodeOf<'end'>['result'] } | { kind: 'stage'; stage: StageKey }
export function blankNode(choice: Choice, id: string, subject: Subject): FlowNode {
  const base = { id, x: 0, y: 0, title: empty() }
  const asked = (late: Late): Asked => ({ who: [], text: empty(), note_required: false, hours: null, late, late_to: [] })
  switch (choice.kind) {
    case 'approval': return { ...base, ...asked('remind'), kind: 'approval', need: 'any', next: { yes: null, no: null } }
    case 'task': return { ...base, ...asked('remind'), kind: 'task', next: { done: null } }
    case 'condition': return { ...base, kind: 'condition', test: testOf(FIELDS[subject][0]!), next: { yes: null, no: null } }
    case 'wait': return { ...base, kind: 'wait', hours: 1, next: { done: null } }
    case 'action': return { ...base, kind: 'action', act: choice.do === 'priority' ? { do: 'priority', value: 'high' } : { do: 'notify', to: [], msg: 'text', text: empty(), whatsapp: false }, next: { done: null } }
    case 'stage': return { ...base, kind: 'stage', stage: choice.stage, rules: choice.stage === 'verified' ? { required: false } : {}, next: { done: null } }
    case 'end': return { ...base, kind: 'end', result: choice.result, next: {} }
  }
}
export const testOf = (field: Field): Test => (field.kind === 'number' ? { field: field.key, op: '>=', value: field.key === 'repeats' ? 3 : 60 } : { field: field.key, op: 'in', value: [] })

/** Never one that was used before: versions are compared step by step. */
export function newId(graph: Pick<FlowGraph, 'nodes'>): string {
  const id = `n${Math.random().toString(36).slice(2, 9)}`
  return nodeOf(graph, id) ? newId(graph) : id
}
export const nodeOf = (graph: Pick<FlowGraph, 'nodes'>, id: string | null | undefined) => (id ? graph.nodes.find((n) => n.id === id) : undefined)
export const stageOf = (graph: Pick<FlowGraph, 'nodes'>, stage: StageKey) => graph.nodes.find((n): n is NodeOf<'stage'> => n.kind === 'stage' && n.stage === stage)
/** Where an outcome leads now. */
export function nextOf(graph: FlowGraph, { from, out }: Port): To {
  if (from === START) return graph.first
  return (nodeOf(graph, from)?.next as Partial<Record<Outcome, To>> | undefined)?.[out] ?? null
}
export const portsOf = (graph: FlowGraph): Port[] => [{ from: START, out: 'done' }, ...graph.nodes.flatMap((n) => outcomesOf(n).map((out) => ({ from: n.id, out })))]
export const linksOf = (graph: FlowGraph) => portsOf(graph).flatMap((port) => { const to = nextOf(graph, port); return to && nodeOf(graph, to) ? [{ ...port, to }] : [] })
export type Link = ReturnType<typeof linksOf>[number]
export const portKey = (port: Port) => `${port.from}:${port.out}`
/** Ways that lead nowhere yet. */
export const openPorts = (graph: FlowGraph) => portsOf(graph).filter((p) => !nodeOf(graph, nextOf(graph, p)) && !mayStayOpen(nodeOf(graph, p.from), p.out))
/** Steps numbered the way they are read: down the first outcome, then the others; loose ones last. */
export function orderOf(graph: FlowGraph): Map<string, number> {
  const order = new Map<string, number>()
  const out = new Map<string, string[]>()
  for (const { from, to } of linksOf(graph)) out.set(from, [...(out.get(from) ?? []), to])
  const walk = (id: string) => {
    if (order.has(id)) return
    if (id !== START) order.set(id, order.size + 1)
    for (const next of out.get(id) ?? []) walk(next)
  }
  walk(START)
  graph.nodes.forEach((n) => walk(n.id))
  return order
}
/** One colour per kind; an end takes the colour of its result. */
export const toneOf = (node: FlowNode | undefined) => (!node ? START : node.kind === 'end' ? `end-${node.result}` : node.kind)
