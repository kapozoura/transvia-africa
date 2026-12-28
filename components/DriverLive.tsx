"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { useTr } from "@/components/Langue";
import { crowKm, type Point } from "@/lib/carte";
import { createClient } from "@/lib/supabase/client";

const KEY = "tv-position";
const saved = () => { try { return localStorage.getItem(KEY) === "oui"; } catch { return false; } };
const keep = (yes: boolean) => { try { if (yes) localStorage.setItem(KEY, "oui"); else localStorage.removeItem(KEY); } catch { /* stockage refusé */ } };
type Lock = { release: () => Promise<void> };

// Le chauffeur montre sa position au client, s'il le veut, tant que cette page est ouverte. Rien n'est lu sans son accord.
export default function DriverLive({ ride }: { ride: string }) {
  const { tr } = useTr();
  const [on, setOn] = useState(false);
  const [state, setState] = useState<"wait" | "ok" | "denied" | "lost">("wait");
  const last = useRef<{ p: Point; t: number } | null>(null);
  const busy = useRef(false);
  useEffect(() => { setOn(saved()); }, []);
  const stop = useCallback(() => { setOn(false); last.current = null; }, []);

  useEffect(() => {
    if (!on) return;
    if (!navigator.geolocation) { setState("denied"); return; }
    setState("wait");
    last.current = null;
    let dead = false, lock: Lock | null = null, here: GeolocationPosition | null = null;
    const db = createClient();
    // Toutes les 10 secondes si la voiture bouge, toutes les 30 secondes à l'arrêt : le client voit que la position est fraîche.
    const send = async () => {
      if (!here || busy.current || dead) return;
      const p = { lat: here.coords.latitude, lon: here.coords.longitude }, before = last.current, now = Date.now();
      if (now - here.timestamp > 60000) { setState("lost"); return; }
      if (before && (now - before.t < 9000 || (now - before.t < 30000 && crowKm(before.p, p) < 0.03))) return;
      busy.current = true;
      const { data, error } = await db.rpc("vtc_here", { p_ride: ride, p_lat: p.lat, p_lon: p.lon, p_accuracy: here.coords.accuracy });
      busy.current = false;
      if (dead) return;
      if (error) { setState("lost"); return; }
      if (data === false) { stop(); return; }
      last.current = { p, t: now };
      setState("ok");
    };
    const watch = navigator.geolocation.watchPosition((g) => { here = g; void send(); }, (e) => setState(e.code === 1 ? "denied" : "lost"), { enableHighAccuracy: true, maximumAge: 5000, timeout: 30000 });
    const timer = setInterval(() => void send(), 5000);
    // Écran gardé allumé pendant la course, si le téléphone le permet.
    const awake = async () => { if (document.hidden) return; try { const w = await (navigator as Navigator & { wakeLock?: { request: (t: "screen") => Promise<Lock> } }).wakeLock?.request("screen"); if (dead) void w?.release(); else lock = w ?? null; } catch { /* refusé : sans gravité */ } };
    void awake();
    document.addEventListener("visibilitychange", awake);
    return () => { dead = true; navigator.geolocation.clearWatch(watch); clearInterval(timer); document.removeEventListener("visibilitychange", awake); void lock?.release().catch(() => undefined); };
  }, [on, ride, stop]);

  async function turnOff() { keep(false); stop(); await createClient().rpc("vtc_here_stop", { p_ride: ride }); }
  if (!on) {
    return (
      <div className="space-y-1 rounded border p-3 text-sm">
        <button type="button" className="rounded bg-green-700 px-4 py-2 font-bold text-white" onClick={() => { keep(true); setOn(true); }}>{tr("Montrer ma position au client", "Show my position to the customer")}</button>
        <p className="text-xs text-navy/70">{tr("Pendant les courses seulement, et tant que Transvia reste ouvert à l'écran. Un proche du client peut aussi la voir quand il est à bord, s'il a partagé son trajet. Rien n'est gardé après la course.", "During rides only, and while Transvia stays open on screen. A relative of the customer can also see it once they are on board, if they shared their trip. Nothing is kept after the ride.")}</p>
      </div>
    );
  }
  return (
    <div className="flex flex-wrap items-center justify-between gap-2 rounded border p-3 text-sm">
      <p role="status" className={`font-semibold ${state === "ok" ? "text-green-700" : state === "wait" ? "" : "text-red-700"}`}>
        {state === "ok" ? tr("● Le client voit votre position. Gardez Transvia à l'écran.", "● The customer sees your position. Keep Transvia on screen.") : state === "wait" ? tr("Recherche de votre position…", "Finding your location…") : state === "denied" ? tr("Position refusée : autorisez-la pour ce site dans les réglages du navigateur.", "Location blocked: allow it for this site in your browser settings.") : tr("Position ou réseau perdu : nouvel essai automatique.", "Location or network lost: trying again automatically.")}
      </p>
      <button type="button" className="font-semibold underline" onClick={() => void turnOff()}>{tr("Ne plus montrer", "Stop showing")}</button>
    </div>
  );
}
