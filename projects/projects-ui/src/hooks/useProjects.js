import { useEffect, useState } from 'react'
import { parseProjects } from '../lib/parseProjects'
import { combineTrackerFiles, trackerFileNames } from '../lib/trackerFiles'

// The service worker (public/sw.js) answers from its saved copy when xero is
// unreachable and says so with this header: the time that copy was fetched.
const OFFLINE_HEADER = 'X-Offline-Copy'

// cache: 'no-cache' makes the browser revalidate with nginx every time. The
// no-cache response header alone did not fix it: copies cached before that
// header existed (2026-11-29) were still being reused without asking.
async function fetchOk(url, as) {
  const response = await fetch(url, { cache: 'no-cache' })
  if (!response.ok) throw new Error(`Failed to load ${url}: ${response.status}`)
  const savedAt = response.headers?.get?.(OFFLINE_HEADER) ?? null
  const body = await (as === 'json' ? response.json() : response.text())
  return { body, savedAt: savedAt === null ? null : new Date(savedAt) }
}

// The oldest saved copy among the responses, or null when all were live. An
// unparseable stamp still counts as offline (Invalid Date sorts first).
export function oldestSavedAt(results) {
  const saved = results.map((r) => r.savedAt).filter((d) => d !== null)
  if (saved.length === 0) return null
  return saved.reduce((oldest, d) => (isNaN(d) || d < oldest ? d : oldest))
}

// One request for nginx's JSON listing of tracker/, then every project file
// in parallel (~115 small files, the same ~640 KB the single file was). Read
// live through the repo bind mount, so an edit shows on the next refresh.
// savedAt is set when any of it came from the offline copy instead.
export function useProjects(dir = `${import.meta.env.BASE_URL}tracker/`) {
  const [state, setState] = useState({ status: 'loading', sections: [], error: null, savedAt: null })

  useEffect(() => {
    let cancelled = false

    fetchOk(dir, 'json')
      .then(async (listing) => {
        const files = await Promise.all(trackerFileNames(listing.body).map((name) => fetchOk(dir + name)))
        return [listing, ...files]
      })
      .then(([listing, ...files]) => {
        if (cancelled) return
        setState({
          status: 'ready',
          sections: parseProjects(combineTrackerFiles(files.map((f) => f.body))),
          error: null,
          savedAt: oldestSavedAt([listing, ...files]),
        })
      })
      .catch((error) => {
        if (cancelled) return
        setState({ status: 'error', sections: [], error, savedAt: null })
      })

    return () => {
      cancelled = true
    }
  }, [dir])

  return state
}
