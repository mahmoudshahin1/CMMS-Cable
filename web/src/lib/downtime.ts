const downtimeCategories = [
  { value: 'processSetup', label: 'تجهيز وتشغيل / تغيير مقاس', labelEn: 'Setup / size change' },
  { value: 'processMaterialShortage', label: 'نقص مواد وخامات', labelEn: 'Material shortage' },
  { value: 'processQualityHold', label: 'توقف جودة وفحص', labelEn: 'Quality hold / inspection' },
  { value: 'mechanicalBreakdown', label: 'عطل ميكانيكي', labelEn: 'Mechanical failure' },
  { value: 'electricalBreakdown', label: 'عطل كهربائي', labelEn: 'Electrical failure' },
  { value: 'utilityFailure', label: 'عطل مرافق (كهرباء/هواء/مياه)', labelEn: 'Utility failure (power / air / water)' },
  { value: 'plannedMaintenance', label: 'صيانة وقائية مخططة', labelEn: 'Planned preventive maintenance' },
] as const

export const downtimeCategoryLabel = (value: string | null | undefined, locale: 'ar' | 'en' = 'en') => {
  const category = downtimeCategories.find((item) => item.value === value)
  return category ? (locale === 'ar' ? category.label : category.labelEn) : value ?? (locale === 'ar' ? 'غير محدد' : 'Unspecified')
}

export const formatCairoDate = (value: string | null | undefined, locale: 'ar' | 'en' = 'en') => {
  if (!value) return '—'
  const date = new Date(value)
  return Number.isNaN(date.getTime()) ? '—' : new Intl.DateTimeFormat(locale === 'ar' ? 'ar-EG' : 'en-GB', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Africa/Cairo' }).format(date)
}
