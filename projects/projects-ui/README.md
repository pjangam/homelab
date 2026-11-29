# projects-ui

The dashboard that renders the project files in [`tracker/`](../../tracker/README.md) as a browsable page at
**`https://xero.<tailnet>/projects`** (tailnet only, through Caddy). A React +
Vite app, built into an nginx image by its own `Dockerfile` and run from the
root `docker-compose.yml`. It carries
`com.centurylinklabs.watchtower.enable=false` because it is built locally, so
Watchtower could only ever 401 against Docker Hub.

It is **read-only**: the `tracker/` files stay the source of truth and are
edited as text. The app fetches nginx's JSON listing of `tracker/` and then
every file, live through the repo bind mount (`src/hooks/useProjects.js`),
joins them back into one document (`src/lib/trackerFiles.js`), parses it
(`src/lib/parseProjects.js`), groups projects by Status, shows each one's
Cost / Effort under its title,
and pulls out two cross-cutting views:

- **Open items** (`src/lib/openItems.js`, `components/OpenItems.jsx`) - every
  project's `#### Open items` checklist in one panel, so what is waiting on whom
  is visible at a glance. This is why the checklist format is enforced at
  commit time by `.githooks/pre-commit`: an item that breaks the format is
  invisible here, which means it is effectively forgotten.
- **Shopping list** (`src/lib/parts.js`, `components/ShoppingList.jsx`) - the
  parts named across projects, collected.

## Offline (the shop)

Opening the page with xero out of reach (at the shop, Tailscale dropped) shows the last copy the phone saw, with an amber **"Showing saved copy from 29 Nov 14:05"** banner. When xero answers there is no banner and nothing is stale.

| Piece | File | What it does |
|---|---|---|
| Service worker | `public/sw.js` | Network first, 3 s timeout, then the saved copy. Covers the app (page, JS, CSS, icons) and `tracker/` (listing + every file) |
| Registration | `src/lib/registerServiceWorker.js` | Registers `sw.js?v=<build id>` only in a secure context |
| Banner | `src/hooks/useProjects.js`, `src/App.jsx` | The worker marks saved copies with `X-Offline-Copy: <saved time>`; the hook shows the oldest one |
| Home Screen app | `public/manifest.webmanifest`, `apple-touch-icon.png`, `icon-*.png`, iOS meta tags in `index.html` | "Add to Home Screen" opens full-screen as "Projects" |

- **Freshness when online:** every request still goes to nginx first, and tracker fetches use `cache: 'no-cache'` (the hook and the worker), so a closed project never lingers. Old HTTP-cache copies from before nginx sent `no-cache` were the 2026-11-29 stale-Backlog bug.
- **Offline counts as:** the request fails, takes longer than 3 s, or gets a 5xx (Caddy's 502 when the container is down). After one such request, the worker answers straight from the saved copy for 15 s so a page load is ~3.5 s, not 4 timeouts in a row.
- **First visit warms it:** on install the worker fetches index.html, its assets and every tracker file, so the page works offline after a single online visit.
- **A rebuild replaces it:** each build gets a new worker (`?v=` from `__BUILD_ID__` in `vite.config.js`) and its own app cache. Activate deletes the old app caches. Tracker copies live in `projects-ui-data`, shared across builds. Files deleted from `tracker/` are pruned when the listing is next fetched.
- **The shopping list** was already in `localStorage` and needs nothing new.

### Traps

- **Plain `http://<LAN-IP>:8125` is online-only.** Service workers need https or localhost, so there it registers nothing and behaves as before. Use `https://xero.<tailnet>/projects/` on the phone.
- **iOS Safari deletes site data after ~7 days unused** (ITP), which takes the saved copy and the shopping list with it, unless the page is a Home Screen app. Add it to the Home Screen and use that icon.
- **Open it once at home before the shop trip.** The saved copy is whatever the phone last loaded.
- **Playwright's `setOffline` does not reach the worker's fetches** in Chromium. To test, take the server away (pause or stop it), as `scripts/offline-check.sh` does.

### iPhone setup (once)

1. In Safari, on the tailnet, open `https://xero.<tailnet>/projects/`.
2. Tap Share, then **Add to Home Screen**, then Add.
3. Open it from the new "Projects" icon once, so the Home Screen copy has its own saved copy (it keeps separate storage from Safari).

## Develop

```bash
cd projects/projects-ui
npm install
npm run dev        # vite dev server
npm test           # vitest - the parsers have real coverage, keep it
npm run lint       # oxlint
npm run build      # what the Dockerfile runs
scripts/screenshot.sh   # headless screenshot (xero has no browser; Playwright image)
```

xero has no Node: run the npm steps in a container, e.g. `docker run --rm -v "$PWD":/app -w /app node:20-alpine sh -c "npm test && npm run lint"`.

| Script | What it does |
|---|---|
| `scripts/screenshot.sh [OUT] [URL]` | Desktop and phone screenshots of the live app |
| `scripts/offline-check.sh [OUT]` | Runs a throwaway copy of the built image on 127.0.0.1:8139, loads it, then pauses and stops it and checks the page still renders with the banner. Leaves the live container alone. Run `docker compose build projects-ui` first |
| `scripts/offline-check.sh --live URL` | Loads the real site: projects render, no banner, no console errors, worker controlling (https) |

Deploy: `docker compose build projects-ui && docker compose up -d projects-ui` from the repo root.

Served under the `/projects` path with the prefix **kept intact** - its own
`nginx.conf` serves from a matching location and redirects `/projects` to
`/projects/`. See [`services/caddy/README.md`](../../services/caddy/README.md).
