<script setup lang="ts">
import { ArrowUpNarrowWide, Bell, CheckCheck, CircleCheck, CircleX, ClipboardCheck, Flag, Hourglass, Play, Split, UserCheck, UserRoundCog, Wrench, FlaskConical, LockKeyhole, type LucideIcon } from 'lucide-vue-next'
import { computed } from 'vue'
import type { FlowNode } from '../../lib/flow/model'
// The drawing on a card. `node` can be half a node, for the menu of what comes next.
const props = withDefaults(defineProps<{ node?: Partial<FlowNode>; size?: number }>(), { size: 20 })
const icon = computed<LucideIcon>(() => {
  const n = props.node as FlowNode | undefined
  switch (n?.kind) {
    case 'stage': return { assigned: UserRoundCog, inProgress: Wrench, completed: CheckCheck, verified: FlaskConical, verifiedClosed: LockKeyhole }[n.stage]
    case 'approval': return UserCheck
    case 'task': return ClipboardCheck
    case 'condition': return Split
    case 'wait': return Hourglass
    case 'action': return n.act?.do === 'priority' ? ArrowUpNarrowWide : Bell
    case 'end': return n.result === 'ok' ? CircleCheck : n.result === 'refused' ? CircleX : Flag
    default: return Play
  }
})
</script>
<template><span class="flow-icon"><component :is="icon" :size="size" aria-hidden="true" /></span></template>
