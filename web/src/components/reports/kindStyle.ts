import { Bolt, HelpCircle, Settings2, TimerReset, Zap } from 'lucide-vue-next'

/** One icon, tile tone and colour for each type of stop, wherever it is shown. */
export const KIND_STYLE = {
  mechanical: { icon: Settings2, tone: 'brand', color: '#1D63C4' },
  electrical: { icon: Zap, tone: 'amber', color: '#F59E0B' },
  mechanical_electrical: { icon: Bolt, tone: 'violet', color: '#7c3aed' },
  internal: { icon: TimerReset, tone: 'emerald', color: '#0f9b8e' },
  unspecified: { icon: HelpCircle, tone: 'red', color: '#94a3b8' },
} as const
