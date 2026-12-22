<script setup lang="ts">
import { onUnmounted, ref, watch } from 'vue'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { Camera, X } from 'lucide-vue-next'
import { liveChannel, supabase } from '../../api/supabase'
import { useLocaleStore } from '../../stores/locale'
import { friendlyError } from '../../lib/adminUi'
import { formatDateTime, uploadWorkOrderPhoto } from '../../lib/workOrders'

type PhotoRow = {
  id: string
  storage_path: string
  created_at: string
  signedUrl: string | null
}

const props = defineProps<{ workOrderId: string; canAdd?: boolean }>()
const locale = useLocaleStore()
const t = locale.t

const photos = ref<PhotoRow[]>([])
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
      .select('id, storage_path, created_at')
      .eq('work_order_id', props.workOrderId)
      .eq('kind', 'photo')
      .order('created_at', { ascending: true })
    if (queryError) throw queryError
    if (req !== requestId) return

    const rows = (data ?? []) as { id: string; storage_path: string; created_at: string }[]
    const withUrls = await Promise.all(
      rows.map(async (row) => {
        const { data: signed } = await supabase!.storage
          .from('work-order-attachments')
          .createSignedUrl(row.storage_path, 3600)
        return { ...row, signedUrl: signed?.signedUrl ?? null }
      }),
    )
    if (req !== requestId) return
    photos.value = withUrls
  } catch (cause) {
    if (req === requestId) {
      error.value = friendlyError(cause, locale.locale === 'ar')
    }
  } finally {
    if (req === requestId) loading.value = false
  }
}

const adding = ref(false)
async function add(event: Event) {
  const input = event.target as HTMLInputElement
  const files = [...(input.files ?? [])].filter((f) => f.type.startsWith('image/')).slice(0, 6)
  input.value = ''
  if (!files.length) return
  adding.value = true
  error.value = ''
  try {
    for (const f of files) await uploadWorkOrderPhoto(props.workOrderId, f)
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
        {{ t('workOrders.photos') }}
      </h2>
      <label v-if="canAdd" class="btn-outline cursor-pointer focus-within:border-brand"><Camera :size="14" />{{ adding ? (locale.locale === 'ar' ? 'بترفع…' : 'Uploading…') : locale.locale === 'ar' ? 'أضف صورة' : 'Add a photo' }}<input type="file" accept="image/*" multiple class="sr-only" :disabled="adding" @change="add" /></label>
      <span v-else class="rounded-full bg-slate-100 px-2.5 py-1 text-xs font-semibold text-slate-600">{{ photos.length }}</span>
    </div>

    <p v-if="loading" class="py-4 text-sm text-slate-500" role="status">{{ t('workOrders.loadingPhotos') }}</p>
    <p v-if="error" class="mb-3 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ error }}</p>
    <div v-if="!loading && !photos.length" class="rounded-lg border border-dashed p-5 text-center text-sm text-slate-500">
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
      </button>
    </div>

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
