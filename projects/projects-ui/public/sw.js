// Offline support for the projects dashboard (see ../README.md, "Offline").
//
// Network first, cache as the fallback: when xero answers within TIMEOUT_MS
// the page gets the live response (nginx's no-cache still makes the browser
// revalidate, so nothing goes stale while xero is reachable) and a copy is
// saved; when the request fails, times out or gets a 5xx (Caddy's 502 when
// the container is down), the saved copy is served instead with an
// X-Offline-Copy header carrying when it was saved, which useProjects.js
// turns into the "Showing saved copy" banner.
//
// Registered as sw.js?v=<build id> (src/lib/registerServiceWorker.js), so
// every build is a new worker with its own app cache; activate deletes the
// old ones. Tracker files live in one unversioned cache that survives builds.

const VERSION = new URL(self.location).searchParams.get('v') || 'dev'
const SCOPE = new URL(self.registration.scope).pathname // "/projects/"
const APP_CACHE = `projects-ui-app-${VERSION}`
const DATA_CACHE = 'projects-ui-data'
const TRACKER = `${SCOPE}tracker/`
const INDEX = `${SCOPE}index.html`
const TIMEOUT_MS = 3000

// Stamp the copy we keep with the time it was fetched; the response handed to
// the page stays untouched.
async function stamped(response) {
  const headers = new Headers(response.headers)
  headers.set('X-Saved-At', new Date().toISOString())
  return new Response(await response.blob(), { status: response.status, statusText: response.statusText, headers })
}

function markedOffline(cached) {
  const headers = new Headers(cached.headers)
  headers.set('X-Offline-Copy', headers.get('X-Saved-At') || headers.get('Date') || '')
  return new Response(cached.body, { status: cached.status, statusText: cached.statusText, headers })
}

async function save(cacheName, key, response) {
  const cache = await caches.open(cacheName)
  const listing = key === TRACKER ? response.clone() : null
  await cache.put(key, await stamped(response))
  if (listing) await pruneDeletedFiles(cache, listing)
}

// A renamed or deleted tracker file must not linger in the offline copy.
async function pruneDeletedFiles(cache, listingResponse) {
  let names
  try {
    names = new Set((await listingResponse.json()).map((entry) => entry.name))
  } catch {
    return
  }
  for (const request of await cache.keys()) {
    const path = new URL(request.url).pathname
    if (path.startsWith(TRACKER) && path !== TRACKER && !names.has(decodeURIComponent(path.slice(TRACKER.length)))) {
      await cache.delete(request)
    }
  }
}

// After one request fails or times out, the next ones in DOWN_MS go straight
// to the saved copy instead of each waiting out its own timeout: a page load
// is a chain (page, then script, then listing, then files), and 4 x 3s in a
// shop is too long. The network is still tried in the background, and any
// success ends the window early.
const DOWN_MS = 15000
let downUntil = 0

async function networkFirst(event, cacheName, key) {
  // Tracker files always revalidate with nginx, even if the browser's HTTP
  // cache holds a copy from before nginx sent no-cache (useProjects.js asks
  // for the same; this makes sure the worker's own leg does too).
  const request =
    cacheName === DATA_CACHE ? new Request(event.request, { cache: 'no-cache' }) : event.request
  const network = fetch(request).then(async (response) => {
    if (response.ok) {
      downUntil = 0
      // Kept alive past the timeout, so a slow answer still refreshes the copy.
      event.waitUntil(save(cacheName, key, response.clone()))
    }
    return response
  })
  network.catch(() => {}) // a late failure after the timeout is not an error

  const wait = Date.now() < downUntil ? 0 : TIMEOUT_MS
  const timeout = new Promise((resolve) => setTimeout(() => resolve(null), wait))
  const live = await Promise.race([network.catch(() => null), timeout])
  if (live && live.status < 500) return live
  if (wait) downUntil = Date.now() + DOWN_MS

  const cached = await caches.match(key, { cacheName })
  if (cached) return markedOffline(cached)
  // Nothing saved: wait for the network after all, and let its error through.
  return live || network
}

function cacheFor(url) {
  return url.pathname.startsWith(TRACKER) ? DATA_CACHE : APP_CACHE
}

self.addEventListener('fetch', (event) => {
  const { request } = event
  if (request.method !== 'GET') return
  const url = new URL(request.url)
  if (url.origin !== self.location.origin || !url.pathname.startsWith(SCOPE)) return

  // Every page under /projects/ is the SPA's index.html (nginx try_files).
  const key = request.mode === 'navigate' ? INDEX : url.pathname
  event.respondWith(networkFirst(event, cacheFor(url), key))
})

// Warm both caches on install, so even the first visit works offline later:
// the page's own requests ran before this worker existed.
async function precache() {
  const app = await caches.open(APP_CACHE)
  const indexResponse = await fetch(INDEX, { cache: 'no-cache' })
  if (!indexResponse.ok) throw new Error(`index.html: ${indexResponse.status}`)
  const html = await indexResponse.clone().text()
  await app.put(INDEX, await stamped(indexResponse))
  const assets = [...html.matchAll(/(?:src|href)="([^"]+)"/g)]
    .map((match) => new URL(match[1], self.location).pathname)
    .filter((path) => path.startsWith(SCOPE))
  await Promise.all(
    [...new Set(assets)].map(async (path) => {
      const response = await fetch(path, { cache: 'no-cache' })
      if (response.ok) await app.put(path, await stamped(response))
    }),
  )

  // Tracker: best effort - a failure here must not stop the app shell.
  try {
    const listing = await fetch(TRACKER, { cache: 'no-cache' })
    if (!listing.ok) return
    await save(DATA_CACHE, TRACKER, listing.clone())
    const files = (await listing.json()).filter((e) => e.type === 'file').map((e) => e.name)
    await Promise.all(
      files.map(async (name) => {
        const path = TRACKER + encodeURIComponent(name)
        const response = await fetch(path, { cache: 'no-cache' })
        if (response.ok) await save(DATA_CACHE, path, response)
      }),
    )
  } catch {
    // The page's next live load fills it in.
  }
}

self.addEventListener('install', (event) => {
  event.waitUntil(precache().then(() => self.skipWaiting()))
})

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((names) =>
        Promise.all(
          names.filter((n) => n.startsWith('projects-ui-app-') && n !== APP_CACHE).map((n) => caches.delete(n)),
        ),
      )
      .then(() => self.clients.claim()),
  )
})
