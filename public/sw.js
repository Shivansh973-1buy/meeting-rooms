// Meeting Rooms service worker: makes the app installable and open instantly, even on a weak
// connection. Bookings always come live from Supabase; only the app's own files are cached.
const VERSION = '__BUILD__';
const CACHE = 'meeting-rooms-' + VERSION;
const SHELL = ['/', '/index.html', '/vendor/supabase.js', '/manifest.webmanifest',
  '/icons/icon-192.png', '/icons/icon-512.png', '/icons/apple-touch-icon.png', '/icons/favicon-32.png'];

self.addEventListener('install', (event) => {
  event.waitUntil(caches.open(CACHE).then((c) => c.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k.startsWith('meeting-rooms-') && k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  const url = new URL(req.url);
  if (req.method !== 'GET' || url.origin !== self.location.origin) return; // Supabase and other sites: straight to the network

  // The page itself and its settings: try the network first so updates show up, fall back to the copy.
  if (req.mode === 'navigate' || url.pathname === '/config.js') {
    event.respondWith(
      fetch(req).then((res) => {
        const copy = res.clone();
        caches.open(CACHE).then((c) => c.put(req.mode === 'navigate' ? '/index.html' : req, copy));
        return res;
      }).catch(() => caches.match(req.mode === 'navigate' ? '/index.html' : req))
    );
    return;
  }
  // Everything else (library, icons): use the saved copy, refresh it in the background.
  event.respondWith(
    caches.match(req).then((hit) => {
      const net = fetch(req).then((res) => { if (res.ok) caches.open(CACHE).then((c) => c.put(req, res.clone())); return res; }).catch(() => hit);
      return hit || net;
    })
  );
});
