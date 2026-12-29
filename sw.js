/* 密语相册 service worker：只管 /miyu/，缓存前缀 miyu-，不碰其他 app。照片在 IndexedDB，不在这里。 */
const VERSION = 'miyu-v8';
const SHELL = ['./', './index.html', './manifest.webmanifest', './icon-192.png', './icon-512.png', './icon-maskable.png'];
self.addEventListener('install', e => { e.waitUntil(caches.open(VERSION).then(c => c.addAll(SHELL)).then(() => self.skipWaiting())); });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k.startsWith('miyu-') && k !== VERSION && k !== 'miyu-share').map(k => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method === 'POST' && u.origin === location.origin && u.pathname === new URL('./share-target', self.registration.scope).pathname) {
    e.respondWith((async () => {
      try { const c = await caches.open('miyu-share'), fs = (await e.request.formData()).getAll('pic').filter(f => f && f.size).slice(0, 9); for (let i = 0; i < fs.length; i++) await c.put('pic-' + i, new Response(fs[i], { headers: { 'Content-Type': fs[i].type || 'image/jpeg' } })); } catch (err) {}
      return Response.redirect(new URL('./?share=1', self.registration.scope).href, 303);
    })());
    return;
  }
  if (e.request.method !== 'GET' || u.origin !== location.origin || !u.pathname.startsWith(new URL(self.registration.scope).pathname)) return;
  e.respondWith((async () => {
    const c = await caches.open(VERSION);
    try { const r = await fetch(e.request, { cache: 'no-store' }); if (r.ok) c.put(e.request, r.clone()); return r; }
    catch (err) { return (await c.match(e.request, { ignoreSearch: true })) || (e.request.mode === 'navigate' && await c.match('./index.html')) || Response.error(); }
  })());
});

// 每日提醒、胶囊到期（Edge Function：miyu）
self.addEventListener('push', e => {
  let d = {}; try { d = e.data ? e.data.json() : {}; } catch (err) {}
  e.waitUntil(self.registration.showNotification(d.title || '密语相册', { body: d.body || '', tag: d.tag || undefined, icon: 'icon-192.png' }));
});
self.addEventListener('notificationclick', e => {
  e.notification.close();
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(cs => {
    const c = cs.find(x => x.url.startsWith(self.registration.scope));
    return c ? c.focus() : self.clients.openWindow('./');
  }));
});
