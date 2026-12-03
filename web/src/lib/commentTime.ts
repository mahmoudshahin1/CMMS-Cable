export function formatCommentTime(
  iso: string | null | undefined,
  locale: 'ar' | 'en' = 'ar',
  nowMs: number = Date.now(),
): string {
  if (!iso) return '—'
  const ts = new Date(iso).getTime()
  if (Number.isNaN(ts)) return '—'

  const diffSec = Math.max(0, Math.floor((nowMs - ts) / 1000))
  if (diffSec < 60) {
    return locale === 'ar' ? 'الآن' : 'Just now'
  }

  const diffMin = Math.floor(diffSec / 60)
  if (diffMin < 60) {
    if (locale === 'en') return `${diffMin} min ago`
    if (diffMin === 1) return 'منذ دقيقة'
    if (diffMin === 2) return 'منذ دقيقتين'
    if (diffMin <= 10) return `منذ ${diffMin} دقائق`
    return `منذ ${diffMin} دقيقة`
  }

  const diffHr = Math.floor(diffMin / 60)
  if (diffHr < 24) {
    if (locale === 'en') return `${diffHr}h ago`
    if (diffHr === 1) return 'منذ ساعة'
    if (diffHr === 2) return 'منذ ساعتين'
    if (diffHr <= 10) return `منذ ${diffHr} ساعات`
    return `منذ ${diffHr} ساعة`
  }

  const diffDay = Math.floor(diffHr / 24)
  if (diffDay < 7) {
    if (locale === 'en') return `${diffDay}d ago`
    if (diffDay === 1) return 'منذ يوم'
    if (diffDay === 2) return 'منذ يومين'
    return `منذ ${diffDay} أيام`
  }

  return new Intl.DateTimeFormat(locale === 'ar' ? 'ar-EG' : 'en-GB', {
    day: 'numeric',
    month: 'short',
    year: 'numeric',
    timeZone: 'Africa/Cairo',
  }).format(new Date(ts))
}
