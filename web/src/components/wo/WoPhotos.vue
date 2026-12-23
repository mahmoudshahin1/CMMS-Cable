<script setup lang="ts">
import { onUnmounted, ref, watch } from 'vue'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { Camera, Mic, X } from 'lucide-vue-next'
import { liveChannel, supabase } from '../../api/supabase'
import { useLocaleStore } from '../../stores/locale'
import { friendlyError } from '../../lib/adminUi'
import { formatDateTime, uploadWorkOrderPhoto, uploadWorkOrderSound } from '../../lib/workOrders'

type PhotoRow = {
  id: string
  kind: string
  phase: 'before' | 'after'
  storage_path: string
  created_at: string
  signedUrl: string | null
}

const props = defineProps<{ workOrderId: string; canAdd?: boolean; status?: string }>()
const locale = useLocaleStore()
const t = locale.t

const photos = ref<PhotoRow[]>([])
const sounds = ref<PhotoRow[]>([])
const loading = ref(true)
const error = ref('')
const activePhoto = ref<PhotoRow | null>(null)
let channel: RealtimeChannel | null = null
let requestId = 0

async function loadPhotos() {
  const req = ++requestId
  if (!supabase || !props.workOrderId) {
    loading.value = false
    return
  }
  error.value = ''
  try {
    const { data, error: queryError } = await supabase
      .from('work_order_attachments')
      .select('id, kind, phase, storage_path, created_at')
      .eq('work_order_id', props.workOrderId)
      .order('created_at', { ascending: true })
    if (queryError) throw queryError
    if (req !== requestId) return

    const rows = (data ?? []) as Omit<PhotoRow, 'signedUrl'>[]
    const withUrls = await Promise.all(
      rows.map(async (row) => {
        const { data: signed } = await supabase!.storage
          .from('work-order-attachments')
          .createSignedUrl(row.storage_path, 3600)
        return { ...row, signedUrl: signed?.signedUrl ?? null }
      }),
    )
    if (req !== requestId) return
    photos.value = withUrls.filter((row) => row.kind !== 'voice')
    sounds.value = withUrls.filter((row) => row.kind === 'voice')
  } catch (cause) {
    if (req === requestId) {
      error.value = friendlyError(cause, locale.locale === 'ar')
    }
  } finally {
    if (req === requestId) loading.value = false
  }
}

const adding = ref(false)
/** A picture of the fault, or of the work done. It follows the order, and the person can change it. */
const phase = ref<'before' | 'after'>('before')
watch(() => props.status, (s) => { phase.value = ['completed', 'verified', 'verifiedClosed'].includes(s ?? '') ? 'after' : 'before' }, { immediate: true })
const addPhoto = (id: string, file: File) => uploadWorkOrderPhoto(id, file, phase.value)
const phaseLabel = (p: string) => (locale.locale === 'ar' ? (p === 'after' ? 'بعد الإصلاح' : 'قبل الإصلاح') : p === 'after' ? 'After' : 'Before')
async function add(event: Event, upload: (woId: string, file: File) => Promise<string>) {
  const input = event.target as HTMLInputElement
  const files = [...(input.files ?? [])].slice(0, 6)
  input.value = ''
  if (!files.length) return
  adding.value = true
  error.value = ''
  try {
    for (const f of files) await upload(props.workOrderId, f)
  } catch (cause) { error.value = friendlyError(cause, locale.locale === 'ar') }
  adding.value = false
  const problem = error.value
  await loadPhotos()
  error.value = problem
}

function onKeydown(e: KeyboardEvent) {
  if (e.key === 'Escape' && activePhoto.value) activePhoto.value = null
}

watch(
  () => props.workOrderId,
  async (id) => {
    if (supabase && channel) {
      await supabase.removeChannel(channel)
      channel = null
    }
    loading.value = true
    await loadPhotos()
    if (!supabase || !id) return
    channel = liveChannel(`wo-photos-${id}`)
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'work_order_attachments', filter: `work_order_id=eq.${id}` },
        () => void loadPhotos(),
      )
      .subscribe()
  },
  { immediate: true },
)

window.addEventListener('keydown', onKeydown)
onUnmounted(() => {
  window.removeEventListener('keydown', onKeydown)
  if (supabase && channel) void supabase.removeChannel(channel)
})
</script>

<template>
  <section class="panel p-5">
    <div class="mb-4 flex items-center justify-between gap-3">
      <h2 class="flex items-center gap-2 text-lg font-extrabold text-brand-navy">
        <Camera :size="18" class="text-brand" />
        {{ locale.locale === 'ar' ? 'الصور والصوت' : 'Photos and sounds' }}
      </h2>
      <div v-if="canAdd" class="flex flex-wrap items-center gap-2">
        <button v-for="p in (['before', 'after'] as const)" :key="p" type="button" class="chip" :class="{ 'is-on': phase === p }" :aria-pressed="phase === p" @click="phase = p">{{ phaseLabel(p) }}</button>
        <label class="btn-outline cursor-pointer focus-within:border-brand"><Camera :size="14" />{{ adding ? (locale.locale === 'ar' ? 'بترفع…' : 'Uploading…') : locale.locale === 'ar' ? 'أضف صورة' : 'Add a photo' }}<input type="file" accept="image/*" multiple class="sr-only" :disabled="adding" @change="add($event, addPhoto)" /></label>
        <label class="btn-outline cursor-pointer focus-within:border-brand"><Mic :size="14" />{{ locale.locale === 'ar' ? 'أضف ملف صوت' : 'Add a sound' }}<input type="file" accept="audio/*,.opus,.m4a" class="sr-only" :disabled="adding" @change="add($event, uploadWorkOrderSound)" /></label>
      </div>
      <span v-else class="rounded-full bg-slate-100 px-2.5 py-1 text-xs font-semibold text-slate-600">{{ photos.length + sounds.length }}</span>
    </div>

    <p v-if="loading" class="py-4 text-sm text-slate-500" role="status">{{ t('workOrders.loadingPhotos') }}</p>
    <p v-if="error" class="mb-3 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ error }}</p>
    <div v-if="!loading && !photos.length && !sounds.length" class="rounded-lg border border-dashed p-5 text-center text-sm text-slate-500">
      {{ t('workOrders.noPhotos') }}
    </div>
    <div v-else-if="photos.length" class="grid grid-cols-2 gap-3 sm:grid-cols-3 md:grid-cols-4">
      <button
        v-for="photo in photos"
        :key="photo.id"
        type="button"
        class="group relative aspect-square overflow-hidden rounded-xl border border-slate-200 bg-slate-100 transition hover:border-brand focus:outline-none focus:ring-2 focus:ring-brand"
        @click="activePhoto = photo"
      >
        <img
          v-if="photo.signedUrl"
          :src="photo.signedUrl"
          :alt="photo.storage_path"
          class="h-full w-full object-cover transition duration-200"
          loading="lazy"
        />
        <span v-else class="grid h-full w-full place-items-center text-xs text-slate-400">—</span>
        <span class="absolute bottom-1.5 start-1.5 rounded-full px-2 py-0.5 text-[11px] font-bold text-white" :class="photo.phase === 'after' ? 'bg-emerald-800' : 'bg-red-800'">{{ phaseLabel(photo.phase) }}</span>
      </button>
    </div>
    <ul v-if="sounds.length" class="space-y-2" :class="{ 'mt-4': photos.length > 0 }">
      <li v-for="sound in sounds" :key="sound.id" class="flex flex-wrap items-center gap-3 rounded-xl bg-slate-50 p-2.5">
        <audio v-if="sound.signedUrl" :src="sound.signedUrl" controls preload="metadata" class="h-10 min-w-0 flex-1" />
        <span class="text-xs text-slate-500">{{ formatDateTime(sound.created_at, locale.locale) }}</span>
      </li>
    </ul>

    <div
      v-if="activePhoto"
      class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/85 p-4"
      role="dialog"
      aria-modal="true"
      @click.self="activePhoto = null"
    >
      <div class="relative max-h-[90vh] max-w-4xl overflow-hidden rounded-2xl bg-slate-900 shadow-2xl">
        <button
          type="button"
          class="absolute end-3 top-3 z-10 grid h-9 w-9 place-items-center rounded-full bg-black/60 text-white transition hover:bg-black/80"
          :aria-label="t('workOrders.closeLightbox')"
          @click="activePhoto = null"
        >
          <X :size="18" />
        </button>
        <img
          v-if="activePhoto.signedUrl"
          :src="activePhoto.signedUrl"
          :alt="activePhoto.storage_path"
          class="max-h-[82vh] max-w-full object-contain"
        />
        <p class="px-4 py-2.5 text-xs text-slate-300">
          {{ formatDateTime(activePhoto.created_at, locale.locale) }}
        </p>
      </div>
    </div>
  </section>
</template>
