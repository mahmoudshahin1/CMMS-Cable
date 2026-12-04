<script setup lang="ts">
import { CheckCircle2, ClipboardList, RefreshCw } from 'lucide-vue-next'
import { useLocaleStore } from '../../stores/locale'
import CableHero from './CableHero.vue'

// Login hero showcase: the real mobile app (technician home, a screenshot of the
// shipped app) floating in front, the peeled Energya cable behind it as the
// manufacturing signature, and the live link to the web dashboard as a badge and
// two event cards. Desktop only (≥ 1280 px); SVG/CSS only; still under reduced motion.
const locale = useLocaleStore()
const t = locale.t
const screenUrl = `${import.meta.env.BASE_URL}login/app-tech-home.webp`
</script>

<template>
  <CableHero :cards="false" class="ls-cable" />
  <div class="login-showcase pointer-events-none absolute hidden xl:block" aria-hidden="true">
    <div class="ls-badge"><RefreshCw :size="12" class="ls-spin" />{{ t('login.syncWeb') }}</div>

    <div class="ls-phone">
      <span class="ls-btn ls-btn-1" /><span class="ls-btn ls-btn-2" />
      <div class="ls-screen">
        <img :src="screenUrl" alt="" loading="eager" decoding="async" />
        <span class="ls-glare" />
      </div>
      <span class="ls-island" />
    </div>

    <div class="ls-card ls-card-1">
      <span class="ls-icon bg-accent/20 text-accent-light"><ClipboardList :size="15" /></span>
      <span><b>{{ t('login.cardNewWo') }}</b><small>{{ t('login.cardNewWoSub') }}</small></span>
    </div>
    <div class="ls-card ls-card-2">
      <span class="ls-icon bg-emerald-400/15 text-emerald-300"><CheckCircle2 :size="15" /></span>
      <span><b>{{ t('login.cardFixed') }}</b><small>{{ t('login.cardFixedSub') }}</small></span>
    </div>
  </div>
</template>

<style scoped>
/* the cable becomes the secondary layer behind the phone */
.ls-cable { opacity: .82; }
/* move the cable up and toward the text so its copper tip clears the phone's top edge */
.ls-cable :deep(.cable-svg) { inset-inline-end: 13%; bottom: 12%; }
@media (max-width: 1439px) { .ls-cable :deep(.cable-svg) { inset-inline-end: 4%; bottom: 14%; width: 30%; } }

/* 300 × 600 stage anchored to the end side of the hero */
.login-showcase { inset-inline-end: 8%; top: 24%; width: 300px; height: 600px; transform-origin: top right; }
[dir='rtl'] .login-showcase { transform-origin: top left; }


.ls-phone {
  position: absolute; top: 26px; inset-inline-end: 16px; width: 214px; height: 356px; padding: 7px;
  border-radius: 34px; background: linear-gradient(145deg, #2B3A52, #0B1220 55%, #1C2638);
  box-shadow: 0 0 0 1.5px rgb(255 255 255 / .14) inset, 0 40px 70px -28px rgb(0 0 0 / .85), 0 0 60px -10px rgb(56 189 248 / .25);
  transform: perspective(1000px) rotateY(-16deg) rotateX(5deg) rotateZ(3deg);
  animation: ls-float 7s ease-in-out infinite;
}
[dir='rtl'] .ls-phone { transform: perspective(1000px) rotateY(16deg) rotateX(5deg) rotateZ(-3deg); animation-name: ls-float-rtl; }
@keyframes ls-float { 0%, 100% { transform: perspective(1000px) rotateY(-16deg) rotateX(5deg) rotateZ(3deg) translateY(0); } 50% { transform: perspective(1000px) rotateY(-16deg) rotateX(5deg) rotateZ(3deg) translateY(-10px); } }
@keyframes ls-float-rtl { 0%, 100% { transform: perspective(1000px) rotateY(16deg) rotateX(5deg) rotateZ(-3deg) translateY(0); } 50% { transform: perspective(1000px) rotateY(16deg) rotateX(5deg) rotateZ(-3deg) translateY(-10px); } }
.ls-screen { position: relative; height: 100%; border-radius: 28px; overflow: hidden; background: #F3F6FB; }
.ls-screen img { width: 100%; height: 100%; object-fit: cover; object-position: top center; display: block; }
.ls-glare { position: absolute; inset: 0; background: linear-gradient(115deg, rgb(255 255 255 / .22) 0%, rgb(255 255 255 / 0) 32%, rgb(255 255 255 / 0) 70%, rgb(255 255 255 / .06) 100%); }
.ls-island { position: absolute; top: 12px; left: 50%; width: 54px; height: 14px; margin-left: -27px; border-radius: 99px; background: #05080F; }
.ls-btn { position: absolute; inset-inline-end: -3px; width: 3px; border-radius: 2px; background: #3A4A63; }
.ls-btn-1 { top: 92px; height: 34px; } .ls-btn-2 { top: 136px; height: 54px; }

.ls-badge {
  position: absolute; top: 412px; inset-inline-start: -40px; display: flex; align-items: center; gap: 7px; padding: 6px 12px;
  border-radius: 99px; font-size: 11px; font-weight: 800; color: #E0F2FE; white-space: nowrap;
  background: rgb(8 41 87 / .82); border: 1px solid rgb(56 189 248 / .45); backdrop-filter: blur(6px);
  box-shadow: 0 10px 24px -12px rgb(0 0 0 / .7);
}
.ls-spin { color: #38BDF8; animation: ls-spin 3s linear infinite; }
@keyframes ls-spin { to { transform: rotate(360deg); } }

.ls-card {
  position: absolute; display: flex; align-items: center; gap: .55rem; padding: .5rem .75rem .5rem .55rem;
  border-radius: .85rem; border: 1px solid rgb(255 255 255 / .16); background: rgb(8 41 87 / .7);
  backdrop-filter: blur(8px); box-shadow: 0 14px 30px -14px rgb(0 0 0 / .75); color: #fff; white-space: nowrap;
  animation: ls-bob 6s ease-in-out infinite;
}
.ls-card b { display: block; font-size: .76rem; font-weight: 800; line-height: 1.2; }
.ls-card small { display: block; font-size: .66rem; color: rgb(219 234 254 / .78); line-height: 1.3; }
.ls-icon { display: grid; place-items: center; width: 1.85rem; height: 1.85rem; border-radius: .55rem; flex: none; }
.ls-card-1 { top: 236px; inset-inline-start: 8px; }
.ls-card-2 { top: -24px; inset-inline-end: -6px; animation-delay: -3s; }
/* 1280–1439 px: less room between the text and the diagonal edge */
@media (max-width: 1439px) {
  .login-showcase { inset-inline-end: 3%; transform: scale(.74); }
  .ls-card-2 { inset-inline-end: 64px; }
}
@keyframes ls-bob { 0%, 100% { transform: translateY(0); } 50% { transform: translateY(-7px); } }

@media (prefers-reduced-motion: reduce) {
  .ls-phone, .ls-card, .ls-spin { animation: none; }
}
:global(html[data-motion='lite']) .ls-phone, :global(html[data-motion='lite']) .ls-card, :global(html[data-motion='lite']) .ls-spin { animation: none; }
</style>
