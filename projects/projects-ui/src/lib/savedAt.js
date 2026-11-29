// "29 Nov 14:05" - day-month like the rest of the user's dates, in the
// phone's own time zone, 24-hour.
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']

export function formatSavedAt(date) {
  if (!(date instanceof Date) || isNaN(date)) return 'an unknown time'
  const pad = (n) => String(n).padStart(2, '0')
  return `${date.getDate()} ${MONTHS[date.getMonth()]} ${pad(date.getHours())}:${pad(date.getMinutes())}`
}
