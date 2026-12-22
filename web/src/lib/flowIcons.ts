import { AirVent, ClipboardList, Hammer, Snowflake, Truck, Wrench, type LucideIcon } from 'lucide-vue-next'
export const FLOW_ICONS: Record<string, LucideIcon> = { hammer: Hammer, truck: Truck, snowflake: Snowflake, wrench: Wrench, air: AirVent, clipboard: ClipboardList }
export const flowIcon = (name: string): LucideIcon => FLOW_ICONS[name] ?? ClipboardList
