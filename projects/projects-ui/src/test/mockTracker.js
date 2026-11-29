import { vi } from 'vitest'

// Stubs fetch with a tracker/ directory: the JSON listing nginx serves for
// the directory URL, and each file's text for its own URL.
//
// `savedCopies` maps a file name ('' for the listing) to the time the service
// worker saved it: those responses carry X-Offline-Copy, as public/sw.js
// sends when xero is unreachable.
export function mockTracker(files, savedCopies = {}) {
  const headersFor = (name) =>
    new Headers(name in savedCopies ? { 'X-Offline-Copy': savedCopies[name] } : {})
  const fetch = vi.fn((url) => {
    const name = url.split('/').pop()
    if (name === '') {
      const listing = Object.keys(files).map((n) => ({ name: n, type: 'file' }))
      return Promise.resolve({ ok: true, headers: headersFor(''), json: () => Promise.resolve(listing) })
    }
    if (!(name in files)) return Promise.resolve({ ok: false, status: 404, text: () => Promise.resolve('') })
    return Promise.resolve({ ok: true, headers: headersFor(name), text: () => Promise.resolve(files[name]) })
  })
  vi.stubGlobal('fetch', fetch)
  return fetch
}
