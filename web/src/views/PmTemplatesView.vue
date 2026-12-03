<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { ArrowDown, ArrowUp, CalendarClock, ClipboardCheck, Play, Plus, Trash2 } from 'lucide-vue-next'
import {
  addPmTemplateItem,
  canEditPmTemplates,
  createPmTemplate,
  deletePmTemplate,
  deletePmTemplateItem,
  generateDuePm,
  listPmTemplateItems,
  listPmTemplates,
  nextDueAt,
  updatePmTemplate,
  updatePmTemplateItem,
  validateItem,
  type PmItemType,
  type PmTemplate,
  type PmTemplateItem,
} from '../api/pm'
import { supabase } from '../api/supabase'
import { departmentLabel, formatDateTime } from '../lib/workOrders'
import { useAuthStore } from '../stores/auth'
import { useLocaleStore } from '../stores/locale'

const auth = useAuthStore()
const locale = useLocaleStore()
const t = locale.t

const canEdit = computed(() => canEditPmTemplates(auth.role))

const templates = ref<PmTemplate[]>([])
const selectedId = ref<string | null>(null)
const items = ref<PmTemplateItem[]>([])
const departments = ref<Array<{ code: string; name_ar: string; name_en: string }>>([])

const loading = ref(true)
const itemsLoading = ref(false)
const generating = ref(false)
const saving = ref(false)
const error = ref('')
const notice = ref('')

// New template dialog
const showNewTemplate = ref(false)
const newTplNameAr = ref('')
const newTplNameEn = ref('')
const newTplDepartment = ref('drawing')
const newTplFrequency = ref(7)

// New item form
const newItemLabelAr = ref('')
const newItemLabelEn = ref('')
const newItemType = ref<PmItemType>('numeric')
const newItemUnit = ref('')
const newItemMin = ref<string>('0')
const newItemMax = ref<string>('100')
const newItemRequired = ref(true)
const itemFormError = ref('')

const selectedTemplate = computed(
  () => templates.value.find((tpl) => tpl.id === selectedId.value) ?? null,
)

async function loadTemplates() {
  loading.value = true
  error.value = ''
  try {
    const [tpls, deptRes] = await Promise.all([
      listPmTemplates(),
      supabase
        ? supabase.from('factory_departments').select('code, name_ar, name_en').order('sort_order')
        : Promise.resolve({ data: [] }),
    ])
    templates.value = tpls
    departments.value = (deptRes.data ?? []) as Array<{ code: string; name_ar: string; name_en: string }>
    if (!selectedId.value && tpls.length > 0) {
      selectedId.value = tpls[0].id
    } else if (selectedId.value && !tpls.some((x) => x.id === selectedId.value)) {
      selectedId.value = tpls[0]?.id ?? null
    }
  } catch (err) {
    error.value = err instanceof Error ? err.message : t('pm.loadFailed')
  } finally {
    loading.value = false
  }
}

async function loadItems(templateId: string | null) {
  if (!templateId) {
    items.value = []
    return
  }
  itemsLoading.value = true
  try {
    items.value = await listPmTemplateItems(templateId)
  } catch (err) {
    error.value = err instanceof Error ? err.message : t('pm.loadFailed')
  } finally {
    itemsLoading.value = false
  }
}

watch(selectedId, (id) => void loadItems(id))
onMounted(() => void loadTemplates())

async function onGenerateDuePm() {
  if (!canEdit.value || generating.value) return
  generating.value = true
  error.value = ''
  notice.value = ''
  try {
    const count = await generateDuePm()
    notice.value =
      count > 0
        ? t('pm.generatedCount').replace('{count}', String(count))
        : t('pm.generatedNone')
    await loadTemplates()
  } catch (err) {
    error.value = err instanceof Error ? err.message : t('pm.generateFailed')
  } finally {
    generating.value = false
  }
}

async function onCreateTemplate() {
  if (!canEdit.value || saving.value) return
  if (!newTplNameAr.value.trim() || !newTplNameEn.value.trim()) {
    error.value = t('pm.validationLabelRequired')
    return
  }
  if (!Number.isFinite(newTplFrequency.value) || newTplFrequency.value < 1) {
    error.value = t('pm.validationFrequency')
    return
  }
  saving.value = true
  error.value = ''
  notice.value = ''
  try {
    const created = await createPmTemplate({
      name_ar: newTplNameAr.value,
      name_en: newTplNameEn.value,
      department: newTplDepartment.value || null,
      machine_id: null,
      frequency_days: Math.round(newTplFrequency.value),
      is_active: true,
    })
    showNewTemplate.value = false
    newTplNameAr.value = ''
    newTplNameEn.value = ''
    newTplFrequency.value = 7
    await loadTemplates()
    selectedId.value = created.id
    notice.value = t('pm.templateCreated')
  } catch (err) {
    error.value = err instanceof Error ? err.message : t('pm.saveFailed')
  } finally {
    saving.value = false
  }
}

async function onToggleActive(tpl: PmTemplate) {
  if (!canEdit.value || saving.value) return
  saving.value = true
  error.value = ''
  try {
    const updated = await updatePmTemplate(tpl.id, { is_active: !tpl.is_active })
    templates.value = templates.value.map((x) => (x.id === updated.id ? updated : x))
  } catch (err) {
    error.value = err instanceof Error ? err.message : t('pm.saveFailed')
  } finally {
    saving.value = false
  }
}

async function onDeleteTemplate(tpl: PmTemplate) {
  if (!canEdit.value || saving.value) return
  saving.value = true
  error.value = ''
  try {
    await deletePmTemplate(tpl.id)
    await loadTemplates()
    notice.value = t('pm.templateDeleted')
  } catch (err) {
    error.value = err instanceof Error ? err.message : t('pm.saveFailed')
  } finally {
    saving.value = false
  }
}

async function onAddItem() {
  if (!canEdit.value || !selectedId.value || saving.value) return
  itemFormError.value = ''
  const parsedMin = newItemType.value === 'numeric' ? Number(newItemMin.value) : null
  const parsedMax = newItemType.value === 'numeric' ? Number(newItemMax.value) : null
  const draft = {
    label_ar: newItemLabelAr.value,
    label_en: newItemLabelEn.value,
    item_type: newItemType.value,
    unit: newItemType.value === 'numeric' ? (newItemUnit.value.trim() || null) : null,
    min_value: newItemType.value === 'numeric' && newItemMin.value !== '' ? parsedMin : null,
    max_value: newItemType.value === 'numeric' && newItemMax.value !== '' ? parsedMax : null,
    is_required: newItemRequired.value,
  }
  const validation = validateItem(draft)
  if (validation) {
    itemFormError.value =
      validation === 'min_gt_max'
        ? t('pm.validationMinGtMax')
        : validation === 'bounds_required'
          ? t('pm.validationBoundsRequired')
          : t('pm.validationLabelRequired')
    return
  }

  saving.value = true
  try {
    const nextPosition = items.value.length > 0 ? Math.max(...items.value.map((x) => x.position)) + 1 : 1
    await addPmTemplateItem(selectedId.value, nextPosition, draft)
    newItemLabelAr.value = ''
    newItemLabelEn.value = ''
    newItemUnit.value = ''
    newItemMin.value = '0'
    newItemMax.value = '100'
    newItemRequired.value = true
    await loadItems(selectedId.value)
  } catch (err) {
    itemFormError.value = err instanceof Error ? err.message : t('pm.saveFailed')
  } finally {
    saving.value = false
  }
}

async function onMoveItem(index: number, delta: -1 | 1) {
  if (!canEdit.value || saving.value) return
  const target = index + delta
  if (target < 0 || target >= items.value.length) return
  const a = items.value[index]
  const b = items.value[target]
  saving.value = true
  error.value = ''
  try {
    await Promise.all([
      updatePmTemplateItem(a.id, { position: b.position }),
      updatePmTemplateItem(b.id, { position: a.position }),
    ])
    await loadItems(selectedId.value)
  } catch (err) {
    error.value = err instanceof Error ? err.message : t('pm.saveFailed')
  } finally {
    saving.value = false
  }
}

async function onDeleteItem(item: PmTemplateItem) {
  if (!canEdit.value || saving.value) return
  saving.value = true
  error.value = ''
  try {
    await deletePmTemplateItem(item.id)
    await loadItems(selectedId.value)
  } catch (err) {
    error.value = err instanceof Error ? err.message : t('pm.saveFailed')
  } finally {
    saving.value = false
  }
}

function deptName(code: string | null): string {
  if (!code) return '—'
  const match = departments.value.find((d) => d.code === code)
  if (match) return locale.locale === 'ar' ? match.name_ar : match.name_en
  return departmentLabel(code, locale.locale)
}
</script>

<template>
  <div class="space-y-6">
    <header class="page-hero enter">
      <div>
        <p class="text-xs font-bold uppercase tracking-[0.2em] text-accent-light">PM</p>
        <h1 class="mt-1 text-2xl font-extrabold md:text-3xl">{{ t('pm.title') }}</h1>
        <p class="mt-2 max-w-2xl text-sm text-white/70">{{ t('pm.subtitle') }}</p>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <button
          v-if="canEdit"
          type="button"
          :disabled="generating"
          class="btn-shine inline-flex items-center gap-2 rounded-xl bg-gradient-to-r from-accent to-accent-dark px-4 py-2.5 text-sm font-bold text-white shadow-accent transition hover:-translate-y-0.5 disabled:opacity-60"
          @click="onGenerateDuePm"
        >
          <Play :size="16" />
          <span>{{ generating ? t('pm.generating') : t('pm.generateDue') }}</span>
        </button>
        <button
          v-if="canEdit"
          type="button"
          class="inline-flex items-center gap-2 rounded-xl border border-white/25 bg-white/10 px-4 py-2.5 text-sm font-bold text-white transition hover:bg-white/20"
          @click="showNewTemplate = !showNewTemplate"
        >
          <Plus :size="16" />
          <span>{{ t('pm.newTemplate') }}</span>
        </button>
      </div>
    </header>

    <div v-if="notice || error" class="space-y-2">
      <p v-if="notice" class="rounded-xl border border-emerald-200 bg-emerald-50 px-4 py-3 text-sm font-semibold text-emerald-800" role="status">{{ notice }}</p>
      <p v-if="error" class="rounded-xl border border-red-200 bg-red-50 px-4 py-3 text-sm font-semibold text-red-700" role="alert">{{ error }}</p>
    </div>

    <section v-if="canEdit && showNewTemplate" class="panel p-5">
      <h2 class="mb-4 text-base font-extrabold text-brand-navy">{{ t('pm.newTemplate') }}</h2>
      <div class="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <label class="block text-xs font-bold text-slate-600">
          <span>{{ t('pm.nameAr') }}</span>
          <input v-model="newTplNameAr" dir="auto" type="text" class="mt-1 w-full rounded-xl border border-slate-200 px-3 py-2 text-sm text-slate-800" />
        </label>
        <label class="block text-xs font-bold text-slate-600">
          <span>{{ t('pm.nameEn') }}</span>
          <input v-model="newTplNameEn" dir="auto" type="text" class="mt-1 w-full rounded-xl border border-slate-200 px-3 py-2 text-sm text-slate-800" />
        </label>
        <label class="block text-xs font-bold text-slate-600">
          <span>{{ t('workOrders.department') }}</span>
          <select v-model="newTplDepartment" class="mt-1 w-full rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm text-slate-800">
            <option v-for="dept in departments" :key="dept.code" :value="dept.code">
              {{ locale.locale === 'ar' ? dept.name_ar : dept.name_en }}
            </option>
          </select>
        </label>
        <label class="block text-xs font-bold text-slate-600">
          <span>{{ t('pm.frequencyDays') }}</span>
          <input v-model.number="newTplFrequency" type="number" min="1" class="mt-1 w-full rounded-xl border border-slate-200 px-3 py-2 text-sm text-slate-800" />
        </label>
      </div>
      <div class="mt-4 flex justify-end gap-2">
        <button type="button" class="rounded-xl border border-slate-200 px-4 py-2 text-sm font-semibold text-slate-600" @click="showNewTemplate = false">{{ t('common.cancel') }}</button>
        <button type="button" :disabled="saving" class="rounded-xl bg-brand px-4 py-2 text-sm font-bold text-white disabled:opacity-60" @click="onCreateTemplate">{{ t('common.save') }}</button>
      </div>
    </section>

    <div class="grid gap-5 lg:grid-cols-[340px_1fr]">
      <aside class="panel p-4">
        <h2 class="mb-3 flex items-center gap-2 text-sm font-extrabold text-brand-navy">
          <CalendarClock :size="16" class="text-brand" />
          <span>{{ t('pm.templatesList') }} ({{ templates.length }})</span>
        </h2>

        <p v-if="loading" class="p-4 text-sm text-slate-500">{{ t('common.loading') }}</p>
        <p v-else-if="!templates.length" class="rounded-xl border border-dashed p-5 text-center text-sm text-slate-500">
          {{ t('pm.noTemplates') }}
        </p>

        <ul v-else class="space-y-2">
          <li v-for="tpl in templates" :key="tpl.id">
            <button
              type="button"
              class="w-full rounded-xl border p-3.5 text-start transition"
              :class="selectedId === tpl.id ? 'border-brand bg-brand/5 shadow-sm' : 'border-slate-200 hover:border-slate-300'"
              @click="selectedId = tpl.id"
            >
              <div class="flex items-start justify-between gap-2">
                <p class="font-bold text-brand-navy" dir="auto">
                  {{ locale.locale === 'ar' ? tpl.name_ar : tpl.name_en }}
                </p>
                <span
                  class="shrink-0 rounded-full px-2 py-0.5 text-[10px] font-bold"
                  :class="tpl.is_active ? 'bg-emerald-100 text-emerald-700' : 'bg-slate-100 text-slate-500'"
                >
                  {{ tpl.is_active ? t('pm.active') : t('pm.inactive') }}
                </span>
              </div>
              <p class="mt-1 text-xs text-slate-500">
                {{ deptName(tpl.department) }} · {{ t('pm.everyDays').replace('{days}', String(tpl.frequency_days)) }}
              </p>
              <p v-if="tpl.last_generated_at" class="mt-1 text-[11px] text-slate-400">
                {{ t('pm.lastGenerated') }}: {{ formatDateTime(tpl.last_generated_at, locale.locale) }}
              </p>
              <p v-if="tpl.last_generated_at" class="mt-0.5 text-[11px] font-semibold text-brand">
                {{ t('pm.nextDue') }}: {{ formatDateTime(nextDueAt(tpl.last_generated_at, tpl.frequency_days), locale.locale) }}
              </p>
            </button>
          </li>
        </ul>
      </aside>

      <section class="panel p-5">
        <div v-if="!selectedTemplate" class="py-10 text-center text-sm text-slate-500">
          {{ t('pm.selectTemplate') }}
        </div>
        <template v-else>
          <div class="mb-5 flex flex-wrap items-start justify-between gap-3 border-b border-slate-100 pb-4">
            <div>
              <h2 class="flex items-center gap-2 text-lg font-extrabold text-brand-navy">
                <ClipboardCheck :size="20" class="text-brand" />
                <span dir="auto">{{ locale.locale === 'ar' ? selectedTemplate.name_ar : selectedTemplate.name_en }}</span>
              </h2>
              <p class="mt-1 text-xs text-slate-500">
                {{ deptName(selectedTemplate.department) }} · {{ t('pm.everyDays').replace('{days}', String(selectedTemplate.frequency_days)) }} · {{ items.length }} {{ t('pm.itemsCount') }}
              </p>
            </div>
            <div v-if="canEdit" class="flex items-center gap-2">
              <button
                type="button"
                class="rounded-lg border border-slate-200 px-3 py-1.5 text-xs font-bold text-slate-700 hover:bg-slate-50"
                @click="onToggleActive(selectedTemplate)"
              >
                {{ selectedTemplate.is_active ? t('pm.deactivate') : t('pm.activate') }}
              </button>
              <button
                type="button"
                class="inline-flex items-center gap-1 rounded-lg border border-red-200 bg-red-50 px-3 py-1.5 text-xs font-bold text-red-700 hover:bg-red-100"
                @click="onDeleteTemplate(selectedTemplate)"
              >
                <Trash2 :size="14" />
                <span>{{ t('common.delete') }}</span>
              </button>
            </div>
          </div>

          <p v-if="itemsLoading" class="text-sm text-slate-500">{{ t('common.loading') }}</p>
          <p v-else-if="!items.length" class="rounded-xl border border-dashed p-6 text-center text-sm text-slate-500">
            {{ t('pm.noItems') }}
          </p>

          <div v-else class="overflow-x-auto">
            <table class="w-full min-w-[540px] text-sm">
              <thead>
                <tr class="border-b border-slate-200 text-xs font-bold text-slate-500">
                  <th class="px-3 py-2 text-start">#</th>
                  <th class="px-3 py-2 text-start">{{ t('pm.item') }}</th>
                  <th class="px-3 py-2 text-start">{{ t('pm.itemType') }}</th>
                  <th class="px-3 py-2 text-start">{{ t('pm.limit') }}</th>
                  <th class="px-3 py-2 text-start">{{ t('pm.required') }}</th>
                  <th v-if="canEdit" class="px-3 py-2 text-end">{{ t('pm.actions') }}</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-slate-100">
                <tr v-for="(item, index) in items" :key="item.id">
                  <td class="px-3 py-2.5 font-mono text-xs text-slate-400">{{ index + 1 }}</td>
                  <td class="px-3 py-2.5">
                    <p class="font-semibold text-slate-800" dir="auto">{{ item.label_ar }}</p>
                    <p class="text-xs text-slate-400" dir="ltr">{{ item.label_en }}</p>
                  </td>
                  <td class="px-3 py-2.5">
                    <span
                      class="rounded-full px-2.5 py-0.5 text-xs font-bold"
                      :class="item.item_type === 'numeric' ? 'bg-blue-50 text-blue-700' : 'bg-slate-100 text-slate-700'"
                    >
                      {{ item.item_type === 'numeric' ? t('pm.numeric') : t('pm.passFail') }}
                    </span>
                  </td>
                  <td class="px-3 py-2.5 font-mono text-xs text-slate-700" dir="ltr">
                    <span v-if="item.item_type === 'numeric'">
                      {{ item.min_value }}–{{ item.max_value }} {{ item.unit || '' }}
                    </span>
                    <span v-else class="text-slate-400">—</span>
                  </td>
                  <td class="px-3 py-2.5 text-xs font-semibold">
                    <span :class="item.is_required ? 'text-brand-navy' : 'text-slate-400'">
                      {{ item.is_required ? t('workOrders.yes') : t('workOrders.no') }}
                    </span>
                  </td>
                  <td v-if="canEdit" class="px-3 py-2.5 text-end">
                    <div class="inline-flex items-center gap-1">
                      <button
                        type="button"
                        :disabled="index === 0 || saving"
                        class="rounded-lg border border-slate-200 p-1 text-slate-600 hover:bg-slate-50 disabled:opacity-30"
                        :aria-label="t('pm.moveUp')"
                        @click="onMoveItem(index, -1)"
                      >
                        <ArrowUp :size="14" />
                      </button>
                      <button
                        type="button"
                        :disabled="index === items.length - 1 || saving"
                        class="rounded-lg border border-slate-200 p-1 text-slate-600 hover:bg-slate-50 disabled:opacity-30"
                        :aria-label="t('pm.moveDown')"
                        @click="onMoveItem(index, 1)"
                      >
                        <ArrowDown :size="14" />
                      </button>
                      <button
                        type="button"
                        :disabled="saving"
                        class="rounded-lg border border-red-200 p-1 text-red-600 hover:bg-red-50 disabled:opacity-30"
                        :aria-label="t('common.delete')"
                        @click="onDeleteItem(item)"
                      >
                        <Trash2 :size="14" />
                      </button>
                    </div>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>

          <div v-if="canEdit" class="mt-6 rounded-2xl border border-slate-200 bg-slate-50/70 p-4">
            <h3 class="mb-3 text-sm font-extrabold text-brand-navy">{{ t('pm.addItem') }}</h3>
            <p v-if="itemFormError" class="mb-3 rounded-lg bg-red-50 px-3 py-2 text-xs font-semibold text-red-700">{{ itemFormError }}</p>
            <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
              <label class="block text-xs font-bold text-slate-600">
                <span>{{ t('pm.itemLabelAr') }}</span>
                <input v-model="newItemLabelAr" dir="auto" type="text" class="mt-1 w-full rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm text-slate-800" />
              </label>
              <label class="block text-xs font-bold text-slate-600">
                <span>{{ t('pm.itemLabelEn') }}</span>
                <input v-model="newItemLabelEn" dir="auto" type="text" class="mt-1 w-full rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm text-slate-800" />
              </label>
              <label class="block text-xs font-bold text-slate-600">
                <span>{{ t('pm.itemType') }}</span>
                <select v-model="newItemType" class="mt-1 w-full rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm text-slate-800">
                  <option value="numeric">{{ t('pm.numeric') }}</option>
                  <option value="pass_fail">{{ t('pm.passFail') }}</option>
                </select>
              </label>
              <template v-if="newItemType === 'numeric'">
                <label class="block text-xs font-bold text-slate-600">
                  <span>{{ t('pm.unit') }}</span>
                  <input v-model="newItemUnit" dir="ltr" type="text" placeholder="°C, bar, A" class="mt-1 w-full rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm text-slate-800" />
                </label>
                <label class="block text-xs font-bold text-slate-600">
                  <span>{{ t('pm.minValue') }}</span>
                  <input v-model="newItemMin" dir="ltr" type="number" step="any" class="mt-1 w-full rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm text-slate-800" />
                </label>
                <label class="block text-xs font-bold text-slate-600">
                  <span>{{ t('pm.maxValue') }}</span>
                  <input v-model="newItemMax" dir="ltr" type="number" step="any" class="mt-1 w-full rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm text-slate-800" />
                </label>
              </template>
            </div>
            <div class="mt-4 flex flex-wrap items-center justify-between gap-3">
              <label class="inline-flex items-center gap-2 text-xs font-bold text-slate-700">
                <input v-model="newItemRequired" type="checkbox" class="h-4 w-4 rounded border-slate-300" />
                <span>{{ t('pm.required') }}</span>
              </label>
              <button
                type="button"
                :disabled="saving"
                class="inline-flex items-center gap-1.5 rounded-xl bg-brand px-4 py-2 text-sm font-bold text-white transition hover:bg-brand-navy disabled:opacity-60"
                @click="onAddItem"
              >
                <Plus :size="15" />
                <span>{{ t('pm.addItem') }}</span>
              </button>
            </div>
          </div>
        </template>
      </section>
    </div>
  </div>
</template>
