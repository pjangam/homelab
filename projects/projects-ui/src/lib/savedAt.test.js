import { describe, it, expect } from 'vitest'
import { formatSavedAt } from './savedAt'

describe('formatSavedAt', () => {
  it('is day-month and 24-hour, in local time', () => {
    expect(formatSavedAt(new Date(2026, 10, 29, 14, 5))).toBe('29 Nov 14:05')
    expect(formatSavedAt(new Date(2026, 0, 3, 7, 0))).toBe('3 Jan 07:00')
  })

  it('does not throw on a bad date', () => {
    expect(formatSavedAt(new Date(''))).toBe('an unknown time')
    expect(formatSavedAt(null)).toBe('an unknown time')
  })
})
