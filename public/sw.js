// Transvia : alertes, fichiers du site et billets consultables sans réseau. Aucune autre page n'est gardée.
const STATIC = "tv-fichiers-1", TICKETS = "tv-billets", OFFLINE = "/hors-ligne.html";

self.addEventListener("install", (event) => {
  event.waitUntil(caches.open(STATIC).then((c) => c.addAll([OFFLINE, "/icons/icon-192.png"])).then(() => self.skipWaiting()));
});
self.addEventListener("activate", (event) => {
  event.waitUntil(caches.keys().then((keys) => Promise.all(keys.filter((k) => k !== STATIC && k !== TICKETS).map((k) => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener("fetch", (event) => {
  const { request } = event;
  const url = new URL(request.url);
  if (request.method !== "GET" || url.origin !== self.location.origin) return;
  // Fichiers au nom unique : jamais modifiés, on les garde.
  if (url.pathname.startsWith("/_next/static/")) {
    event.respondWith((async () => {
      const cache = await caches.open(STATIC);
      const hit = await cache.match(request, { ignoreVary: true });
      if (hit) return hit;
      const response = await fetch(request);
      if (response.ok) event.waitUntil(cache.put(request, response.clone()).then(async () => { const keys = await cache.keys(); await Promise.all(keys.slice(2, Math.max(keys.length - 150, 2)).map((k) => cache.delete(k))); }));
      return response;
    })());
    return;
  }
  // Pages : toujours le réseau ; sans réseau, la copie du billet ou la page « hors ligne ».
  if (request.mode === "navigate") {
    event.respondWith(fetch(request).catch(async () => (await (await caches.open(TICKETS)).match(url.pathname)) ?? (await caches.match(OFFLINE)) ?? Response.error()));
  }
});
// Alerte reçue, même quand Transvia est fermé. Un téléphone exige qu'elle soit toujours montrée.
self.addEventListener("push", (event) => {
  let n = {};
  try { n = event.data?.json() ?? {}; } catch { /* message illisible : alerte simple */ }
  event.waitUntil((async () => {
    await self.registration.showNotification(n.title || "Transvia Africa", {
      body: n.body || "", tag: n.tag || "transvia", renotify: true, lang: n.lang || "fr", dir: n.dir || "auto",
      icon: "/icons/icon-192.png", badge: "/icons/badge-96.png", data: { link: n.link || "/notifications" },
    });
    if (n.unread && "setAppBadge" in self.navigator) await self.navigator.setAppBadge(n.unread).catch(() => undefined);
    for (const c of await self.clients.matchAll({ type: "window" })) c.postMessage("alerte");
  })());
});
self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const url = new URL(event.notification.data?.link ?? "/notifications", self.location.origin).href;
  event.waitUntil((async () => {
    const open = (await self.clients.matchAll({ type: "window" }))[0];
    if (open) { try { await open.focus(); return await open.navigate(url); } catch { /* page pas encore prise en main : on en ouvre une autre */ } }
    return self.clients.openWindow(url);
  })());
});
