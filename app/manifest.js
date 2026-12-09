// Web app manifest (served at /manifest.webmanifest).
export default function manifest() {
  return {
    id: '/',
    name: 'PandaTogether',
    short_name: 'Pandas',
    description: 'Little messages between two Pandas.',
    start_url: '/',
    scope: '/',
    display: 'standalone',
    orientation: 'portrait',
    background_color: '#FFFBFC',
    theme_color: '#FFFBFC',
    categories: ['lifestyle', 'social'],
    icons: [
      { src: '/icons/icon-192.png', sizes: '192x192', type: 'image/png', purpose: 'any' },
      { src: '/icons/icon-512.png', sizes: '512x512', type: 'image/png', purpose: 'any' },
      { src: '/icons/maskable-192.png', sizes: '192x192', type: 'image/png', purpose: 'maskable' },
      { src: '/icons/maskable-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
    ],
    shortcuts: [
      { name: 'Messages', url: '/messages', icons: [{ src: '/icons/icon-192.png', sizes: '192x192' }] },
      { name: 'Expressions', url: '/expressions', icons: [{ src: '/icons/icon-192.png', sizes: '192x192' }] },
    ],
  };
}
