// Affiche les alertes de Transvia et ouvre la bonne page au toucher. Aucune page n'est mise en cache.
self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const url = new URL(event.notification.data?.link ?? "/notifications", self.location.origin).href;
  event.waitUntil((async () => {
    const open = (await self.clients.matchAll({ type: "window" }))[0];
    if (open) { await open.focus(); return open.navigate(url); }
    return self.clients.openWindow(url);
  })());
});
