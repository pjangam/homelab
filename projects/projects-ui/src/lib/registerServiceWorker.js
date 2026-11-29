// Offline copy for the shop (public/sw.js). Service workers need a secure
// context: https://xero.<tailnet>/projects/ and http://localhost get one,
// plain http://<LAN-IP>:8125 does not and simply stays online-only.
//
// The build id in the URL makes every build a new worker with its own app
// cache, so a rebuild is never stuck behind an old one.
export function registerServiceWorker({ base = import.meta.env.BASE_URL, build = __BUILD_ID__, nav = navigator } = {}) {
  if (!nav.serviceWorker || !globalThis.isSecureContext) return null
  return nav.serviceWorker.register(`${base}sw.js?v=${build}`, { scope: base }).catch((error) => {
    // Without it the page still works online; nothing to show the user.
    console.warn('service worker registration failed', error)
    return null
  })
}
