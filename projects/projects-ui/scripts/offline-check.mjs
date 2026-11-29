// Driven by offline-check.sh inside the Playwright image; see there.
import { chromium } from 'playwright'
import { existsSync, writeFileSync } from 'node:fs'

const url = process.env.URL
// LIVE=1: only load the given URL and report - for the real site, which must
// not be paused. Over plain http (not localhost) there is no service worker.
const live = process.env.LIVE === '1'
const browser = await chromium.launch()
const context = await browser.newContext({ viewport: { width: 400, height: 860 }, isMobile: true })
const page = await context.newPage()
let failed = false

async function step(name) {
  writeFileSync(`/out/want-${name}`, '')
  while (!existsSync(`/out/go-${name}`)) await new Promise((r) => setTimeout(r, 200))
}

async function check(label, { banner }) {
  const started = Date.now()
  await page.reload()
  await page.getByRole('navigation').getByRole('button').first().waitFor({ timeout: 20000 })
  const count = await page.getByRole('navigation').getByRole('button').count()
  const text = (await page.locator('.offline-banner').count()) ? await page.locator('.offline-banner').innerText() : null
  const ok = banner ? Boolean(text) : !text
  if (!ok) failed = true
  console.log(`${ok ? 'PASS' : 'FAIL'} ${label}: ${count} projects, ${Date.now() - started} ms, banner: ${text ?? 'none'}`)
  await page.screenshot({ path: `/out/${label}.png` })
}

const errors = []
page.on('console', (msg) => msg.type() === 'error' && errors.push(msg.text()))
page.on('pageerror', (error) => errors.push(error.message))

if (live) {
  await page.goto(url)
  await page.getByRole('navigation').getByRole('button').first().waitFor()
  const secure = await page.evaluate(() => window.isSecureContext && 'serviceWorker' in navigator)
  if (secure) await page.waitForFunction(() => navigator.serviceWorker.controller !== null, null, { timeout: 15000 })
  const projects = await page.getByRole('navigation').getByRole('button').count()
  const banner = await page.locator('.offline-banner').count()
  const manifest = await page.evaluate(async () => {
    const href = document.querySelector('link[rel=manifest]').href
    return (await fetch(href)).headers.get('content-type')
  })
  console.log(`${url}: ${projects} projects, service worker ${secure ? 'controlling' : 'n/a (insecure context)'}, banner ${banner ? 'SHOWN' : 'none'}, manifest ${manifest}, console errors: ${errors.length ? errors.join(' | ') : 'none'}`)
  await browser.close()
  process.exit(banner || errors.length ? 1 : 0)
}

try {
  await page.goto(url)
  await page.getByRole('navigation').getByRole('button').first().waitFor()
  await page.evaluate(() => navigator.serviceWorker.ready)
  await page.waitForFunction(() => navigator.serviceWorker.controller !== null, null, { timeout: 15000 })
  const caches = await page.evaluate(async () =>
    Promise.all((await window.caches.keys()).map(async (n) => `${n}: ${(await (await window.caches.open(n)).keys()).length}`)),
  )
  console.log('service worker controlling; caches:', caches.join(', '))
  await check('1-live', { banner: false })

  // Not context.setOffline(): in Chromium it does not reach the service
  // worker's own fetches, so the page would still get live data.

  await step('pause')
  await check('3-server-hangs', { banner: true })
  await step('unpause')
  await check('4-live-again', { banner: false })

  await step('stop')
  await check('5-server-down', { banner: true })
} catch (error) {
  failed = true
  console.log('FAIL', error.message)
  await page.screenshot({ path: '/out/error.png' }).catch(() => {})
}

await browser.close()
process.exit(failed ? 1 : 0)
