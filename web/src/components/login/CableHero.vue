<script setup lang="ts">
import { CheckCircle2, ClipboardList, Factory } from 'lucide-vue-next'
import { useLocaleStore } from '../../stores/locale'

// A stepped ("peeled") power cable seen at an angle, the way a cut sample sits on a
// bench: PVC jacket → steel-wire armour → XLPE insulation → stranded copper.
// It turns slowly about its axis (helical lay lines travel along it), a light pulse
// runs from the jacket to the copper face (data moving), and three platform cards
// float beside it. Pure SVG + CSS; everything stops under reduced motion.
// Vue casts a missing boolean prop to false, so the default must be explicit.
const props = withDefaults(defineProps<{ cards?: boolean }>(), { cards: true })
const locale = useLocaleStore()
const t = locale.t

// Drawn in local units with the cable axis along +x; the group is tilted once.
const K = 0.34 // ellipse ratio of a cut face seen from this angle
const layers = {
  jacket: { r: 64, x0: -300, x1: 250 },
  armour: { r: 55, x0: 250, x1: 375 },
  insulation: { r: 45, x0: 375, x1: 495 },
  copper: { r: 33, x0: 495, x1: 600 },
}
const armourWires = Array.from({ length: 34 }, (_, i) => {
  const a = (i / 34) * Math.PI * 2
  return { x: Math.cos(a) * 50 * K, y: Math.sin(a) * 50, front: Math.cos(a) > -0.2 }
})
// 1 + 6 + 12 strands (a class-2 19-wire conductor)
const strands = [
  { x: 0, y: 0 },
  ...Array.from({ length: 6 }, (_, i) => ({ x: Math.cos((i * Math.PI) / 3) * 11.4 * K, y: Math.sin((i * Math.PI) / 3) * 11.4 })),
  ...Array.from({ length: 12 }, (_, i) => ({ x: Math.cos((i * Math.PI) / 6 + 0.26) * 22.6 * K, y: Math.sin((i * Math.PI) / 6 + 0.26) * 22.6 })),
]
const lay = (x0: number, x1: number, r: number, step: number, lean: number) => {
  const d: string[] = []
  for (let x = x0 - lean - step; x <= x1 + step * 2; x += step) d.push(`M${x} ${-r}l${lean} ${2 * r}`)
  return d.join('')
}
const armourLay = lay(layers.armour.x0, layers.armour.x1, 55, 9, 26)
const copperLay = lay(layers.copper.x0, layers.copper.x1, 33, 7, 18)
const body = (l: { r: number; x0: number; x1: number }) => `M${l.x0} ${-l.r}H${l.x1}V${l.r}H${l.x0}Z`
</script>

<template>
  <div class="cable-hero pointer-events-none absolute inset-0 hidden xl:block" aria-hidden="true">
    <svg class="cable-svg" viewBox="0 0 320 900" preserveAspectRatio="xMidYMax meet">
      <defs>
        <!-- across-the-axis shading: light from the top edge, a specular streak, dark underside -->
        <linearGradient id="chJacket" x1="0" y1="-64" x2="0" y2="64" gradientUnits="userSpaceOnUse">
          <stop offset="0" stop-color="#FF9A7E" /><stop offset=".22" stop-color="#F7684D" /><stop offset=".55" stop-color="#D9412B" /><stop offset="1" stop-color="#6E1A0E" />
        </linearGradient>
        <linearGradient id="chArmour" x1="0" y1="-55" x2="0" y2="55" gradientUnits="userSpaceOnUse">
          <stop offset="0" stop-color="#E4ECF7" /><stop offset=".25" stop-color="#B7C5D9" /><stop offset=".6" stop-color="#7D8CA3" /><stop offset="1" stop-color="#2F3A4C" />
        </linearGradient>
        <linearGradient id="chIns" x1="0" y1="-45" x2="0" y2="45" gradientUnits="userSpaceOnUse">
          <stop offset="0" stop-color="#9FD3FF" /><stop offset=".25" stop-color="#3D8EF0" /><stop offset=".62" stop-color="#1957B8" /><stop offset="1" stop-color="#0A2C66" />
        </linearGradient>
        <linearGradient id="chCu" x1="0" y1="-33" x2="0" y2="33" gradientUnits="userSpaceOnUse">
          <stop offset="0" stop-color="#FFE2C8" /><stop offset=".25" stop-color="#F3A06A" /><stop offset=".62" stop-color="#C4612F" /><stop offset="1" stop-color="#5E2810" />
        </linearGradient>
        <radialGradient id="chStrand" cx="38%" cy="32%" r="70%">
          <stop offset="0" stop-color="#FFE7D2" /><stop offset=".55" stop-color="#E58A52" /><stop offset="1" stop-color="#8A3B16" />
        </radialGradient>
        <linearGradient id="chPulse" x1="0" y1="0" x2="1" y2="0">
          <stop offset="0" stop-color="#38BDF8" stop-opacity="0" /><stop offset=".5" stop-color="#E0F6FF" stop-opacity=".85" /><stop offset="1" stop-color="#38BDF8" stop-opacity="0" />
        </linearGradient>
        <radialGradient id="chHalo"><stop offset="0" stop-color="#38BDF8" stop-opacity=".55" /><stop offset="1" stop-color="#38BDF8" stop-opacity="0" /></radialGradient>
        <radialGradient id="chShadow"><stop offset="0" stop-color="#000" stop-opacity=".45" /><stop offset="1" stop-color="#000" stop-opacity="0" /></radialGradient>
        <clipPath id="chArmourClip"><path :d="body(layers.armour)" /><ellipse :cx="layers.armour.x0" cy="0" :rx="55 * K" ry="55" /></clipPath>
        <clipPath id="chCuClip"><path :d="body(layers.copper)" /><ellipse :cx="layers.copper.x0" cy="0" :rx="33 * K" ry="33" /></clipPath>
        <clipPath id="chAll">
          <path :d="body(layers.jacket)" /><ellipse :cx="layers.jacket.x1" cy="0" :rx="64 * K" ry="64" />
          <path :d="body(layers.armour)" /><ellipse :cx="layers.armour.x1" cy="0" :rx="55 * K" ry="55" />
          <path :d="body(layers.insulation)" /><ellipse :cx="layers.insulation.x1" cy="0" :rx="45 * K" ry="45" />
          <path :d="body(layers.copper)" /><ellipse :cx="layers.copper.x1" cy="0" :rx="33 * K" ry="33" />
        </clipPath>
      </defs>

      <!-- soft contact shadow on the panel behind the cable -->
      <ellipse cx="236" cy="540" rx="330" ry="52" fill="url(#chShadow)" transform="rotate(72 236 540)" />

      <g transform="translate(284.7 749) rotate(-108) scale(1.05 -1.05)">
        <!-- 1 · PVC jacket -->
        <path :d="body(layers.jacket)" fill="url(#chJacket)" />
        <path :d="`M${layers.jacket.x0} -50H${layers.jacket.x1 - 4}`" stroke="#fff" stroke-opacity=".28" stroke-width="2" />
        <ellipse :cx="layers.jacket.x1" cy="0" :rx="64 * K" ry="64" fill="#FF8A6C" />
        <ellipse :cx="layers.jacket.x1" cy="0" :rx="64 * K" ry="64" fill="none" stroke="#7A1E10" stroke-opacity=".5" stroke-width="1.2" />
        <ellipse :cx="layers.jacket.x1" cy="0" :rx="58 * K" ry="58" fill="#3B1A14" fill-opacity=".55" />

        <!-- 2 · steel-wire armour: wires laid in a helix (the lay lines travel = the cable turns) -->
        <path :d="body(layers.armour)" fill="url(#chArmour)" />
        <g clip-path="url(#chArmourClip)">
          <g class="ch-turn ch-turn-armour"><path :d="armourLay" stroke="#1E2836" stroke-opacity=".55" stroke-width="2.2" fill="none" /><path :d="armourLay" stroke="#fff" stroke-opacity=".35" stroke-width="1" fill="none" transform="translate(2.5 0)" /></g>
          <rect :x="layers.armour.x0 - 30" y="-55" width="180" height="110" fill="url(#chArmour)" opacity=".35" />
        </g>
        <ellipse :cx="layers.armour.x0" cy="0" :rx="55 * K" ry="55" fill="none" stroke="#1E2836" stroke-opacity=".5" stroke-width="1.2" />
        <ellipse :cx="layers.armour.x1" cy="0" :rx="55 * K" ry="55" fill="#8C9AB0" />
        <g :transform="`translate(${layers.armour.x1} 0)`">
          <ellipse v-for="(w, i) in armourWires" :key="i" :cx="w.x" :cy="w.y" :rx="3.6 * K + 0.6" ry="3.6" fill="#D5DEEA" stroke="#3A4659" stroke-width=".6" />
        </g>
        <ellipse :cx="layers.armour.x1" cy="0" :rx="46.5 * K" ry="46.5" fill="#1B2638" />

        <!-- 3 · XLPE insulation (blue) with its thin semiconducting screen -->
        <ellipse :cx="layers.insulation.x0" cy="0" :rx="45 * K" ry="45" fill="url(#chIns)" />
        <path :d="body(layers.insulation)" fill="url(#chIns)" />
        <path :d="`M${layers.insulation.x0 + 6} -33H${layers.insulation.x1 - 2}`" stroke="#E6F4FF" stroke-opacity=".45" stroke-width="2.4" stroke-linecap="round" />
        <ellipse :cx="layers.insulation.x1" cy="0" :rx="45 * K" ry="45" fill="#7CBBF6" />
        <ellipse :cx="layers.insulation.x1" cy="0" :rx="45 * K" ry="45" fill="none" stroke="#0A2C66" stroke-opacity=".6" stroke-width="1.2" />
        <ellipse :cx="layers.insulation.x1" cy="0" :rx="35 * K" ry="35" fill="#141A24" />

        <!-- 4 · stranded copper conductor -->
        <ellipse :cx="layers.copper.x0" cy="0" :rx="33 * K" ry="33" fill="url(#chCu)" />
        <path :d="body(layers.copper)" fill="url(#chCu)" />
        <g clip-path="url(#chCuClip)">
          <g class="ch-turn ch-turn-cu"><path :d="copperLay" stroke="#5E2810" stroke-opacity=".5" stroke-width="1.6" fill="none" /><path :d="copperLay" stroke="#FFE2C8" stroke-opacity=".45" stroke-width=".9" fill="none" transform="translate(2 0)" /></g>
        </g>
        <ellipse :cx="layers.copper.x1" cy="0" :rx="33 * K" ry="33" fill="#6B2E12" />
        <g :transform="`translate(${layers.copper.x1} 0)`">
          <ellipse v-for="(s, i) in strands" :key="i" :cx="s.x" :cy="s.y" :rx="5.6 * K + 0.5" ry="5.6" fill="url(#chStrand)" stroke="#5E2810" stroke-width=".5" />
        </g>
        <ellipse class="ch-tip" :cx="layers.copper.x1 + 4" cy="0" rx="46" ry="62" fill="url(#chHalo)" />

        <!-- data pulse running down the cable, clipped to its silhouette -->
        <g clip-path="url(#chAll)">
          <rect class="ch-pulse" :x="layers.jacket.x0 - 120" y="-70" width="120" height="140" fill="url(#chPulse)" />
        </g>
      </g>
    </svg>

    <!-- platform cards: the cable's story told by the CMMS -->
    <template v-if="props.cards">
    <div class="ch-card ch-card-1">
      <span class="ch-icon bg-emerald-400/15 text-emerald-300"><Factory :size="16" /></span>
      <span><b>{{ t('login.cardRunning') }}</b><small>{{ t('login.cardRunningSub') }}</small></span>
      <i class="ch-live" />
    </div>
    <div class="ch-card ch-card-2">
      <span class="ch-icon bg-accent/20 text-accent-light"><ClipboardList :size="16" /></span>
      <span><b>{{ t('login.cardNewWo') }}</b><small>{{ t('login.cardNewWoSub') }}</small></span>
    </div>
    <div class="ch-card ch-card-3">
      <span class="ch-icon bg-sky-400/15 text-sky-300"><CheckCircle2 :size="16" /></span>
      <span><b>{{ t('login.cardFixed') }}</b><small>{{ t('login.cardFixedSub') }}</small></span>
    </div>
    </template>
  </div>
</template>

<style scoped>
.cable-svg { position: absolute; inset-inline-end: 6%; bottom: 0; width: 34%; height: 92%; overflow: visible; }
[dir='rtl'] .cable-svg { transform: scaleX(-1); }

.ch-turn { animation: ch-turn 1.6s linear infinite; }
.ch-turn-cu { animation-duration: 1.25s; }
@keyframes ch-turn { from { transform: translateX(0); } to { transform: translateX(9px); } }
.ch-turn-cu { animation-name: ch-turn-cu; }
@keyframes ch-turn-cu { from { transform: translateX(0); } to { transform: translateX(7px); } }

.ch-pulse { animation: ch-pulse 3.6s cubic-bezier(.45, 0, .3, 1) infinite; }
@keyframes ch-pulse { 0% { transform: translateX(0); opacity: 0; } 8% { opacity: 1; } 88% { opacity: 1; } 100% { transform: translateX(1020px); opacity: 0; } }
.ch-tip { opacity: .25; animation: ch-tip 3.6s ease-in-out infinite; }
@keyframes ch-tip { 0%, 78% { opacity: .2; } 92% { opacity: 1; } 100% { opacity: .2; } }

.ch-card {
  position: absolute; display: flex; align-items: center; gap: .6rem; padding: .55rem .8rem .55rem .6rem;
  border-radius: .9rem; border: 1px solid rgb(255 255 255 / .16); background: rgb(8 41 87 / .62);
  backdrop-filter: blur(8px); box-shadow: 0 14px 30px -14px rgb(0 0 0 / .7); color: #fff; white-space: nowrap;
  animation: ch-float 6s ease-in-out infinite;
}
.ch-card b { display: block; font-size: .78rem; font-weight: 800; line-height: 1.2; }
.ch-card small { display: block; font-size: .68rem; color: rgb(219 234 254 / .78); line-height: 1.3; }
.ch-icon { display: grid; place-items: center; width: 2rem; height: 2rem; border-radius: .6rem; flex: none; }
.ch-live { width: .5rem; height: .5rem; border-radius: 9999px; background: #34D399; box-shadow: 0 0 0 0 rgb(52 211 153 / .6); animation: ch-live 2s ease-out infinite; }
/* placed in the free areas around the text column of the hero */
.ch-card-1 { top: 9%; inset-inline-start: 46%; }
.ch-card-2 { top: 54%; inset-inline-end: 9%; animation-delay: -2s; }
.ch-card-3 { top: 80%; inset-inline-start: 40%; animation-delay: -4s; }
@keyframes ch-float { 0%, 100% { transform: translateY(0); } 50% { transform: translateY(-8px); } }
@keyframes ch-live { to { box-shadow: 0 0 0 8px rgb(52 211 153 / 0); } }

@media (prefers-reduced-motion: reduce) {
  .ch-turn, .ch-pulse, .ch-tip, .ch-card, .ch-live { animation: none; }
  .ch-pulse { opacity: 0; }
}
:global(html[data-motion='lite']) .ch-turn, :global(html[data-motion='lite']) .ch-pulse,
:global(html[data-motion='lite']) .ch-tip, :global(html[data-motion='lite']) .ch-card { animation: none; }
</style>
