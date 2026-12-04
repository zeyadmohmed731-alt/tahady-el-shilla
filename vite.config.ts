import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import { VitePWA } from 'vite-plugin-pwa'
// GitHub Pages serves the site under /<repo>/ — the workflow sets VITE_BASE accordingly.
const base = process.env.VITE_BASE || '/'
export default defineConfig({
  base,
  plugins: [react(), VitePWA({
    registerType: 'autoUpdate',
    manifest: { name: 'TAHADY EL SHILLA', short_name: 'تحدي الشلة', description: 'PLAY TOGETHER. WIN TOGETHER.',
      theme_color: '#050b1f', background_color: '#050b1f', display: 'standalone', dir: 'auto',
      start_url: base, scope: base,
      icons: [{ src: 'icon-192.png', sizes: '192x192', type: 'image/png' },
              { src: 'icon-512.png', sizes: '512x512', type: 'image/png', purpose: 'any maskable' }] },
    workbox: {
      navigateFallback: base + 'index.html',
      globPatterns: ['**/*.{js,css,html,svg,png}'],
      globIgnores: ['config.js'],   // config must never be stale: fetched network-first
      runtimeCaching: [{ urlPattern: ({ url }: { url: URL }) => url.pathname.endsWith('/config.js'), handler: 'NetworkFirst' }]
    }
  })]
})
