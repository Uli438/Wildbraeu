/* QM-App · Service Worker
   - speichert die App auf dem Handy, damit sie ohne Empfang startet
   - prüft im Hintergrund, ob es eine neue index.html gibt, und meldet das der App
   Diese Datei muss NICHT bei jedem Update geändert werden. */
const CACHE = 'qm-app-shell-3';
const SHELL = new URL('./', self.registration.scope).href;
const DATEIEN = ['./manifest.webmanifest', './logo.png'];
const EXTERN = [
  'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.120.1/dist/umd/supabase.js',
  'https://cdn.jsdelivr.net/npm/html5-qrcode@2.3.8/html5-qrcode.min.js',
  'https://cdn.jsdelivr.net/npm/qrcode-generator@1.4.4/qrcode.js',
  'https://fonts.googleapis.com/css2?family=Barlow:wght@400;500;600&family=Barlow+Condensed:wght@600;700&display=swap',
];
const STATISCH = ['cdn.jsdelivr.net', 'fonts.googleapis.com', 'fonts.gstatic.com'];

self.addEventListener('install', e => {
  e.waitUntil((async () => {
    const c = await caches.open(CACHE);
    const r = await fetch(SHELL, {cache:'no-store'});
    if (r.ok) await c.put(SHELL, r);
    await Promise.all([...DATEIEN, ...EXTERN].map(u =>
      fetch(u, {cache:'no-store', mode:u.startsWith('http') ? 'cors' : 'same-origin'})
        .then(x => (x.ok ? c.put(u, x) : null)).catch(() => null)));
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', e => {
  e.waitUntil((async () => {
    for (const k of await caches.keys()) if (k !== CACHE) await caches.delete(k);
    await self.clients.claim();
  })());
});

let laeuft = null;
function pruefen(){
  return laeuft || (laeuft = (async () => {
    try {
      const c = await caches.open(CACHE);
      const neu = await fetch(SHELL, {cache:'no-store'});
      if (!neu.ok) return;
      const alt = await c.match(SHELL);
      const nt = await neu.clone().text(), at = alt ? await alt.text() : '';
      if (nt !== at){
        await c.put(SHELL, neu);
        if (at) for (const cl of await self.clients.matchAll({type:'window'})) cl.postMessage('update');
      }
    } catch(e){ /* offline: nichts zu tun */ }
    finally { laeuft = null; }
  })());
}
self.addEventListener('message', e => { if (e.data === 'pruefen') e.waitUntil(pruefen()); });

self.addEventListener('fetch', e => {
  const r = e.request;
  if (r.method !== 'GET') return;
  const u = new URL(r.url);

  // App selbst: sofort aus dem Speicher, im Hintergrund auf neue Version prüfen
  if (r.mode === 'navigate' && r.url.startsWith(self.registration.scope)){
    e.respondWith((async () => {
      const c = await caches.open(CACHE), hit = await c.match(SHELL);
      if (hit){ e.waitUntil(pruefen()); return hit; }
      try { const n = await fetch(r); if (n.ok) await c.put(SHELL, n.clone()); return n; }
      catch(err){ return new Response('<h1>Offline</h1><p>Die App wurde auf diesem Gerät noch nie mit Netz geöffnet.</p>', {status:503, headers:{'Content-Type':'text/html; charset=utf-8'}}); }
    })());
    return;
  }

  // Bibliotheken, Schrift, Logo: einmal laden, dann aus dem Speicher
  if (u.origin === location.origin || STATISCH.includes(u.hostname)){
    e.respondWith((async () => {
      const c = await caches.open(CACHE);
      const hit = await c.match(r, {ignoreSearch:u.origin === location.origin});
      if (hit) return hit;
      const n = await fetch(r);
      if (n.ok || n.type === 'opaque') c.put(r, n.clone());
      return n;
    })());
  }
  // Alles andere (Supabase-Daten, Fotos): immer direkt übers Netz
});
