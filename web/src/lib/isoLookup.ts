import type { Component } from 'vue'
import { Activity, AlarmClock, AlertTriangle, Bell, CalendarClock, CalendarDays, ChartColumn, CircleAlert, CircleCheck, CircleCheckBig, ClipboardCheck, ClipboardList, Clock, Factory, Hammer, Headphones, Hourglass, Inbox, LockKeyhole, Mail, MessageCircle, MessageSquare, OctagonAlert, Package, PackageMinus, PackageX, Play, QrCode, Repeat, Settings2, ShieldAlert, Smartphone, Square, Timer, TimerReset, TriangleAlert, Truck, UsersRound, Wrench, Zap } from 'lucide-vue-next'
import type { IsoName } from './isoIcons'

/** The machine a department works with. */
export function isoForDepartment(code?: string | null): IsoName {
  switch (code) {
    case 'drawing': return 'drawing'
    case 'extrusion': case 'ccv': case 'tel_extrusion': return 'extruder'
    case 'stranding': case 'tel_bunching': case 'tel_twisting': return 'strander'
    case 'tapeArmour': case 'screening': return 'armour'
    case 'tel_mica': return 'tape'
    case 'assembly': case 'tel_rewinding': case 'tel_coiling': return 'rewind'
    default: return 'gear'
  }
}
/** What an order is about: its trade for a breakdown, its kind for the rest. */
export function isoForOrder(type?: string | null, trades: readonly string[] = []): IsoName {
  if (type === 'preventive' || type === 'inspection') return 'calendar'
  const has = (t: string) => trades.some((x) => x.toLowerCase().includes(t))
  if (has('mechanical') && has('electrical')) return 'wrench'
  if (has('mechanical')) return 'gear'
  if (has('electrical')) return 'bolt'
  return type === 'corrective' ? 'wrench' : 'alarm'
}
const GROUPS: [IsoName, Component[]][] = [
  ['alarm', [TriangleAlert, AlertTriangle, OctagonAlert, ShieldAlert, CircleAlert]],
  ['clock', [Timer, TimerReset, Clock, AlarmClock, Hourglass]],
  ['wrench', [Wrench]], ['hammer', [Hammer]], ['bolt', [Zap]], ['gear', [Settings2, Repeat, Activity]],
  ['check', [CircleCheck, CircleCheckBig, Play]],
  ['report', [ClipboardList, ClipboardCheck]], ['calendar', [CalendarClock, CalendarDays]], ['chart', [ChartColumn]],
  ['parts', [Package, PackageMinus, PackageX]], ['people', [UsersRound]], ['message', [Inbox, Mail, MessageSquare, MessageCircle, Headphones]],
  ['factory', [Factory, Square]], ['truck', [Truck]], ['phone', [Smartphone]], ['scan', [QrCode]], ['lock', [LockKeyhole]], ['bell', [Bell]],
]
const BY_ICON = new Map(GROUPS.flatMap(([name, icons]) => icons.map((i) => [i, name] as const)))
/** The app's own drawing for a stock icon, so every tile speaks the same language. */
export const isoForLucide = (icon?: Component): IsoName | undefined => (icon ? BY_ICON.get(icon) : undefined)
export const MACHINE_TONE = (status?: string | null) => (status === 'running' || status === 'idle' ? '#1D63C4' : status === 'offline' ? '#64748B' : '#F04E37')
