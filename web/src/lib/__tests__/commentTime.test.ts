import { describe, expect, it } from 'vitest'
import { formatCommentTime } from '../commentTime'

describe('formatCommentTime', () => {
  const now = new Date('2026-12-04T12:00:00Z').getTime()

  it('formats under 60 seconds as just now', () => {
    expect(formatCommentTime('2026-12-04T11:59:40Z', 'en', now)).toBe('Just now')
    expect(formatCommentTime('2026-12-04T11:59:40Z', 'ar', now)).toBe('الآن')
  })

  it('formats minutes ago in English and Arabic', () => {
    expect(formatCommentTime('2026-12-04T11:55:00Z', 'en', now)).toBe('5 min ago')
    expect(formatCommentTime('2026-12-04T11:55:00Z', 'ar', now)).toBe('منذ 5 دقائق')
    expect(formatCommentTime('2026-12-04T11:59:00Z', 'ar', now)).toBe('منذ دقيقة')
    expect(formatCommentTime('2026-12-04T11:45:00Z', 'ar', now)).toBe('منذ 15 دقيقة')
  })

  it('formats hours and days ago', () => {
    expect(formatCommentTime('2026-12-04T09:00:00Z', 'en', now)).toBe('3h ago')
    expect(formatCommentTime('2026-12-04T09:00:00Z', 'ar', now)).toBe('منذ 3 ساعات')
    expect(formatCommentTime('2026-12-02T12:00:00Z', 'en', now)).toBe('2d ago')
    expect(formatCommentTime('2026-12-02T12:00:00Z', 'ar', now)).toBe('منذ يومين')
  })

  it('returns fallback dash on invalid date', () => {
    expect(formatCommentTime('not-a-date', 'en', now)).toBe('—')
  })
})
