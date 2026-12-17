<script setup lang="ts">
import { useLocaleStore } from '../../stores/locale'

// Login hero showcase — one platform, two experiences: the real web dashboard (a
// screenshot of the shipped page) in a browser window at the back, the real mobile
// app (technician home) floating in front of its corner, a report travelling from
// the phone up to the dashboard where it pops as a new work order.
// Desktop only (≥ 1280 px); HTML/CSS/SVG only; still under reduced motion.
const locale = useLocaleStore()
const t = locale.t
const base = import.meta.env.BASE_URL
const phoneUrl = `${base}login/app-tech-home.webp`
const webUrl = `${base}login/web-dashboard.webp`
</script>

<template>
  <div class="login-showcase pointer-events-none absolute hidden xl:block" aria-hidden="true">
    <!-- web dashboard (back) -->
    <div class="ls-web">
      <div class="ls-chrome"><i /><i /><i /><span class="ls-url">cmms.energya.local/dashboard</span></div>
      <div class="ls-web-body">
        <img :src="webUrl" alt="" loading="eager" decoding="async" />
        <div class="ls-web-toast"><span class="ls-dot" />WO-1042 · {{ t('login.cardNewWo') }}</div>
      </div>
    </div>

    <!-- report travelling phone → dashboard -->
    <span class="ls-spark" />

    <!-- mobile app (front) -->
    <div class="ls-phone">
      <span class="ls-btn ls-btn-1" /><span class="ls-btn ls-btn-2" />
      <div class="ls-screen">
        <img :src="phoneUrl" alt="" loading="eager" decoding="async" />
        <span class="ls-glare" />
      </div>
      <span class="ls-island" />
    </div>

  </div>
</template>

<style scoped>
/* 300 × 600 stage anchored to the end side of the hero; children may sit outside it */
.login-showcase { inset-inline-end: 8%; top: 24%; width: 300px; height: 600px; transform-origin: top right; }
[dir='rtl'] .login-showcase { transform-origin: top left; }

/* ---- web dashboard window ---- */
.ls-web {
  position: absolute; top: -126px; inset-inline-start: -64px; width: 290px; border-radius: 12px; overflow: hidden;
  background: #fff; box-shadow: 0 0 0 1px rgb(255 255 255 / .18), 0 34px 60px -26px rgb(0 0 0 / .85);
  transform: perspective(1100px) rotateY(12deg) rotateX(4deg); transform-origin: right center;
}
[dir='rtl'] .ls-web { transform: perspective(1100px) rotateY(-12deg) rotateX(4deg); transform-origin: left center; }
.ls-chrome { display: flex; align-items: center; gap: 4px; height: 18px; padding: 0 8px; background: #E8EDF5; }
.ls-chrome i { width: 6px; height: 6px; border-radius: 9px; background: #B8C2D3; }
.ls-chrome i:first-child { background: #F87171; } .ls-chrome i:nth-child(2) { background: #FBBF24; } .ls-chrome i:nth-child(3) { background: #34D399; }
.ls-url { margin-inline-start: 8px; flex: 1; height: 11px; line-height: 11px; padding: 0 6px; border-radius: 4px; background: #fff; color: #64748B; font-size: 7px; direction: ltr; text-align: left; }
.ls-web-body { position: relative; }
.ls-web-body img { display: block; width: 100%; height: auto; }
.ls-web-toast {
  position: absolute; top: 26%; inset-inline-end: 6%; display: flex; align-items: center; gap: 5px; padding: 4px 8px;
  border-radius: 7px; background: #082957; color: #fff; font-size: 8.5px; font-weight: 800; white-space: nowrap;
  box-shadow: 0 0 0 2px rgb(240 78 55 / .55), 0 8px 18px -8px rgb(0 0 0 / .6);
  animation: ls-toast 5s ease-in-out infinite;
}
.ls-dot { width: 6px; height: 6px; border-radius: 9px; background: #F04E37; }
@keyframes ls-toast { 0%, 34% { opacity: 0; transform: translateY(5px) scale(.96); } 42%, 86% { opacity: 1; transform: none; } 100% { opacity: 0; } }

/* the report travelling up from the phone to the dashboard */
.ls-spark {
  position: absolute; top: 44px; inset-inline-start: 132px; width: 9px; height: 9px; border-radius: 9px; background: #FFB199;
  box-shadow: 0 0 0 4px rgb(240 78 55 / .35), 0 0 16px 4px rgb(240 78 55 / .55); z-index: 2;
  animation: ls-spark 5s cubic-bezier(.5, 0, .3, 1) infinite;
}
@keyframes ls-spark { 0%, 6% { opacity: 0; transform: translateY(0); } 10% { opacity: 1; } 34% { opacity: 1; transform: translateY(-74px); } 40%, 100% { opacity: 0; transform: translateY(-80px); } }

/* ---- phone ---- */
.ls-phone {
  position: absolute; top: 26px; inset-inline-end: 16px; width: 214px; height: 356px; padding: 7px; z-index: 1;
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

/* 1440–1679 px: keep the phone clear of the headline */
@media (min-width: 1440px) and (max-width: 1679px) { .login-showcase { inset-inline-end: 10.5%; top: 31%; transform: scale(.78); } }
/* wide screens (≥ 1680 px): more room, so a larger showcase, kept clear of the logo row and the diagonal */
@media (min-width: 1680px) { .login-showcase { inset-inline-end: 11%; top: 34%; transform: scale(1.06); } }
/* 1280–1439 px: only ~150–230 px between the text and the diagonal edge, so show the phone alone */
@media (max-width: 1439px) {
  .login-showcase { inset-inline-end: 11%; top: 38%; transform: scale(.62); }
  .ls-web, .ls-spark { display: none; }
}

@media (prefers-reduced-motion: reduce) {
  .ls-phone { animation: none; }
  .ls-spark { display: none; }
  .ls-web-toast { animation: none; opacity: 1; }
}
:global(html[data-motion='lite'] .ls-phone) { animation: none; }
:global(html[data-motion='lite'] .ls-spark) { display: none; }
</style>
