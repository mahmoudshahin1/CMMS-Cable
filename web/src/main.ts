import { createApp } from 'vue'
import { createPinia } from 'pinia'
import App from './App.vue'
import router from './router'
import { initMotion } from './lib/motion'
// Fonts are bundled (no Google Fonts request) so the dashboard looks the same
// on a factory LAN without internet access.
import '@fontsource-variable/cairo'
import '@fontsource-variable/inter'
import './style.css'

initMotion()
createApp(App).use(createPinia()).use(router).mount('#app')
