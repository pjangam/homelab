import { describe, it, expect, vi, afterEach } from 'vitest'
import { registerServiceWorker } from './registerServiceWorker'

describe('registerServiceWorker', () => {
  afterEach(() => {
    vi.unstubAllGlobals()
  })

  it('registers sw.js under the base path, versioned by build', async () => {
    vi.stubGlobal('isSecureContext', true)
    const register = vi.fn().mockResolvedValue('reg')
    await registerServiceWorker({ base: '/projects/', build: 'abc', nav: { serviceWorker: { register } } })
    expect(register).toHaveBeenCalledWith('/projects/sw.js?v=abc', { scope: '/projects/' })
  })

  it('does nothing on plain http (:8125), where there is no service worker', () => {
    vi.stubGlobal('isSecureContext', false)
    const register = vi.fn()
    expect(registerServiceWorker({ nav: { serviceWorker: { register } } })).toBeNull()
    expect(register).not.toHaveBeenCalled()
    expect(registerServiceWorker({ nav: {} })).toBeNull()
  })

  it('swallows a failed registration so the page keeps working', async () => {
    vi.stubGlobal('isSecureContext', true)
    vi.spyOn(console, 'warn').mockImplementation(() => {})
    const register = vi.fn().mockRejectedValue(new Error('nope'))
    await expect(registerServiceWorker({ nav: { serviceWorker: { register } } })).resolves.toBeNull()
  })
})
