/// <reference types="vitest/config" />
import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// https://vite.dev/config/
export default defineConfig({
  // Served both directly on :8125 and reverse-proxied under /projects via
  // Caddy (see services/caddy/Caddyfile) - base must match the proxied path so built
  // asset URLs (and useProjects.js's default fetch of tracker/) resolve
  // correctly through the proxy, not just when hit directly on :8125.
  base: '/projects/',
  // Names the service worker's app cache (src/lib/registerServiceWorker.js):
  // each build gets a new one and the old is deleted on activate.
  define: { __BUILD_ID__: JSON.stringify(Date.now().toString(36)) },
  plugins: [react()],
  test: {
    environment: 'jsdom',
    setupFiles: './src/setupTests.js',
    globals: true,
  },
})
