"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { useTr } from "@/components/Langue";
import { crowKm, type Point } from "@/lib/carte";
import { createClient } from "@/lib/supabase/client";

export type LiveKind = "vtc" | "colis" | "autocar" | "covoiturage" | "fret";
// VTC : l'accord vaut pour les courses suivantes. Les autres : pour cette mission seulement.
const SWITCH = "tv-direct";
const saved = (key: string, value: string) => { try { return localStorage.getItem(key) === value; } catch { return false; } };
const keep = (key: string, value: string | null) => { try { if (value) localStorage.setItem(key, value); else localStorage.removeItem(key); } catch { /* stockage refusé */ } };
type Lock = { release: () => Promise<void> };

// road : longue route. hold : ce qui garde l'accord d'une mission à l'autre, comme le camion.
// Le chauffeur ou le coursier montre sa position au client, s'il le veut, tant que cette page est ouverte. Rien n'est lu sans son accord.
export default function DriverLive({ ride, kind = "vtc", road = kind === "autocar" || kind === "fret", hold = ride }: { ride: string; kind?: LiveKind; road?: boolean; hold?: string }) {
  const key = kind === "vtc" ? "tv-position" : `tv-position-${kind}`, value = kind === "vtc" ? "oui" : hold;
  // Sur la route, on envoie moins souvent : moins de forfait et de batterie.
  const [often, rarely, far] = road ? [30000, 120000, 0.3] : [9000, 30000, 0.03];
  const { tr } = useTr();
  const [on, setOn] = useState(false);
  const [state, setState] = useState<"wait" | "ok" | "denied" | "lost">("wait");
  const last = useRef<{ p: Point; t: number } | null>(null);
  const busy = useRef(false);
  useEffect(() => { setOn(saved(key, value)); }, [key, value]);
  const stop = useCallback(() => { setOn(false); last.current = null; }, []);
  // Une seule mission suivie à la fois : en montrer une arrête les autres.
  useEffect(() => {
    const other = (e: Event) => { if ((e as CustomEvent<string>).detail !== ride) stop(); };
    window.addEventListener(SWITCH, other);
    return () => window.removeEventListener(SWITCH, other);
  }, [ride, stop]);

  useEffect(() => {
    if (!on) return;
    if (!navigator.geolocation) { setState("denied"); return; }
    setState("wait");
    last.current = null;
    let dead = false, down = false, lock: Lock | null = null, here: GeolocationPosition | null = null;
    const db = createClient();
    // Toutes les 10 secondes si le véhicule bouge, toutes les 30 secondes à l'arrêt : le client voit que la position est fraîche.
    const send = async () => {
      if (!here || busy.current || dead) return;
      const p = { lat: here.coords.latitude, lon: here.coords.longitude }, before = last.current, now = Date.now();
      if (now - here.timestamp > 60000) { setState("lost"); return; }
      if (before && (now - before.t < often || (now - before.t < rarely && crowKm(before.p, p) < far))) return;
      busy.current = true;
      const { data, error } = kind === "vtc" ? await db.rpc("vtc_here", { p_ride: ride, p_lat: p.lat, p_lon: p.lon, p_accuracy: here.coords.accuracy })
        : await db.rpc("live_here", { p_kind: kind, p_id: ride, p_lat: p.lat, p_lon: p.lon, p_accuracy: here.coords.accuracy });
      busy.current = false;
      if (dead) return;
      down = !!error;
      if (error) { setState("lost"); return; }
      if (data === false) { if (kind !== "vtc") keep(key, null); stop(); return; }
      last.current = { p, t: now };
      setState("ok");
    };
    const watch = navigator.geolocation.watchPosition((g) => {
      here = g;
      // Le GPS est revenu et le dernier envoi est encore bon : on le dit sans attendre le suivant.
      if (!down && last.current && Date.now() - last.current.t < rarely) setState("ok");
      void send();
    }, (e) => setState(e.code === 1 ? "denied" : "lost"), { enableHighAccuracy: true, maximumAge: 5000, timeout: 30000 });
    const timer = setInterval(() => void send(), 5000);
    // Écran gardé allumé pendant la course, si le téléphone le permet.
    const awake = async () => { if (document.hidden) return; try { const w = await (navigator as Navigator & { wakeLock?: { request: (t: "screen") => Promise<Lock> } }).wakeLock?.request("screen"); if (dead) void w?.release(); else lock = w ?? null; } catch { /* refusé : sans gravité */ } };
    void awake();
    document.addEventListener("visibilitychange", awake);
    return () => { dead = true; navigator.geolocation.clearWatch(watch); clearInterval(timer); document.removeEventListener("visibilitychange", awake); void lock?.release().catch(() => undefined); };
  }, [on, ride, stop, kind, key, often, rarely, far]);

  async function turnOff() { keep(key, null); stop(); const db = createClient(); await (kind === "vtc" ? db.rpc("vtc_here_stop", { p_ride: ride }) : db.rpc("live_stop", { p_id: ride })); }
  const turnOn = () => { keep(key, value); window.dispatchEvent(new CustomEvent(SWITCH, { detail: ride })); setOn(true); };
  if (!on) {
    return (
      <div className="space-y-1 rounded border p-3 text-sm">
        <button type="button" className="rounded bg-green-700 px-4 py-2 font-bold text-white" onClick={turnOn}>{kind === "autocar" ? tr("Montrer l'autocar aux voyageurs", "Show the coach to passengers") : kind === "covoiturage" ? tr("Montrer ma position aux passagers", "Show my position to passengers") : kind === "fret" ? tr("Montrer le camion au client", "Show the truck to the customer") : tr("Montrer ma position au client", "Show my position to the customer")}</button>
        <p className="text-xs text-navy/70">{kind === "colis" ? tr("À toucher quand vous partez vers ce client. Seul ce client la voit, tant que Transvia reste ouvert à l'écran. Rien n'est gardé après.", "Tap when you set off to this customer. Only this customer sees it, while Transvia stays open on screen. Nothing is kept afterwards.") : kind === "autocar" ? tr("Seuls les voyageurs montés à bord et les proches avec qui ils partagent leur trajet la voient, tant que Transvia reste ouvert à l'écran. Rien n'est gardé après l'arrivée. Ne touchez pas au téléphone en conduisant.", "Only passengers on board and the relatives they share their trip with see it, while Transvia stays open on screen. Nothing is kept after arrival. Do not touch the phone while driving.") : kind === "covoiturage" ? tr("Seuls vos passagers confirmés la voient, et leurs proches une fois qu'ils sont à bord, tant que Transvia reste ouvert à l'écran. Rien n'est gardé après le trajet. Ne touchez pas au téléphone en conduisant.", "Only your confirmed passengers see it, and their relatives once they are on board, while Transvia stays open on screen. Nothing is kept after the trip. Do not touch the phone while driving.") : kind === "fret" ? tr("Seuls les clients dont la marchandise est dans le camion la voient, tant que Transvia reste ouvert à l'écran. Le suivi public ne la montre jamais. Rien n'est gardé après la livraison. Ne touchez pas au téléphone en conduisant.", "Only customers whose goods are in the truck see it, while Transvia stays open on screen. Public tracking never shows it. Nothing is kept after delivery. Do not touch the phone while driving.") : tr("Pendant les courses seulement, et tant que Transvia reste ouvert à l'écran. Un proche du client peut aussi la voir quand il est à bord, s'il a partagé son trajet. Rien n'est gardé après la course.", "During rides only, and while Transvia stays open on screen. A relative of the customer can also see it once they are on board, if they shared their trip. Nothing is kept after the ride.")}</p>
      </div>
    );
  }
  return (
    <div className="flex flex-wrap items-center justify-between gap-2 rounded border p-3 text-sm">
      <p role="status" className={`font-semibold ${state === "ok" ? "text-green-700" : state === "wait" ? "" : "text-red-700"}`}>
        {state === "ok" ? kind === "autocar" ? tr("● Les voyageurs voient l'autocar. Gardez Transvia à l'écran.", "● Passengers see the coach. Keep Transvia on screen.") : kind === "covoiturage" ? tr("● Vos passagers voient votre position. Gardez Transvia à l'écran.", "● Your passengers see your position. Keep Transvia on screen.") : tr("● Le client voit votre position. Gardez Transvia à l'écran.", "● The customer sees your position. Keep Transvia on screen.") : state === "wait" ? tr("Recherche de votre position…", "Finding your location…") : state === "denied" ? tr("Position refusée : autorisez-la pour ce site dans les réglages du navigateur.", "Location blocked: allow it for this site in your browser settings.") : tr("Position ou réseau perdu : nouvel essai automatique.", "Location or network lost: trying again automatically.")}
      </p>
      <button type="button" className="font-semibold underline" onClick={() => void turnOff()}>{tr("Ne plus montrer", "Stop showing")}</button>
    </div>
  );
}
