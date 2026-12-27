"use client";

import { useEffect, useState } from "react";

// Garde une copie de cette page sur l'appareil, pour la montrer sans réseau (contrôle à bord, gare).
export default function KeepOffline({ title, en = false }: { title: string; en?: boolean }) {
  const [saved, setSaved] = useState<string | null>(null);
  const [offline, setOffline] = useState(false);
  useEffect(() => {
    if (!("caches" in window)) return;
    const key = `tv-copie:${location.pathname}`;
    const read = () => { try { return localStorage.getItem(key); } catch { return null; } };
    if (!navigator.onLine) { setOffline(true); setSaved(read()); return; }
    let stop = false;
    void (async () => {
      const response = await fetch(location.pathname, { cache: "no-store" });
      if (stop || !response.ok || response.redirected) return;
      const cache = await caches.open("tv-billets");
      await cache.put(location.pathname, new Response(await response.blob(), { headers: { "Content-Type": "text/html; charset=utf-8", "X-Titre": encodeURIComponent(title) } }));
      const keys = await cache.keys();
      await Promise.all(keys.slice(0, Math.max(keys.length - 12, 0)).map((k) => cache.delete(k)));
      const at = new Date().toLocaleString(en ? "en-GB" : "fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
      try { localStorage.setItem(key, at); } catch { /* stockage refusé : la copie marche quand même */ }
      if (!stop) setSaved(at);
    })().catch(() => undefined);
    return () => { stop = true; };
  }, [title, en]);
  if (offline) return <p role="status" className="rounded bg-amber/20 p-3 text-sm font-semibold print:hidden">{en ? `You are offline. Copy saved ${saved ?? "earlier"}: a recent change may be missing.` : `Vous êtes hors ligne. Copie enregistrée ${saved ? `le ${saved}` : "auparavant"} : un changement récent peut manquer.`}</p>;
  return saved ? <p className="text-xs text-navy/60 print:hidden">{en ? "✓ Available offline on this device. The copy is deleted when you sign out." : "✓ Disponible sans réseau sur cet appareil. La copie est effacée à la déconnexion."}</p> : null;
}
