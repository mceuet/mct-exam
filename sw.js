// Keeps the exam pages available without internet after the first visit (reload, closed tab, crashed browser).
// Pages: network first (so updates arrive), the saved copy when offline. Google calls are never touched.
const CACHE = 'mct-online-v1';
const FILES = ['exam.html', 'config.js', 'logo.jpg', 'tools/logic.html'];
self.addEventListener('install', e => { e.waitUntil(caches.open(CACHE).then(c => c.addAll(FILES)).then(() => self.skipWaiting())); });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.origin !== location.origin) return;
  e.respondWith(fetch(e.request.url, {cache:'no-cache'}).then(r => {   // no-cache: check for a newer version every time
    if (r.ok) { const copy = r.clone(); caches.open(CACHE).then(c => c.put(u.pathname.endsWith('/') ? new Request(u.origin + u.pathname + 'exam.html') : new Request(u.origin + u.pathname), copy)); }
    return r;
  }).catch(() => caches.match(new Request(u.origin + u.pathname + (u.pathname.endsWith('/') ? 'exam.html' : '')), {ignoreSearch: true})));
});
