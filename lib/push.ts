import { createClient } from "@/lib/supabase/client";

// Alertes de cet appareil, côté navigateur. OFF : la personne les a coupées ici ; SENT : déjà enregistrées pendant cette visite.
const OFF = "tv-alertes-non", SENT = "tv-alertes";
const box = (session: boolean) => { try { return session ? window.sessionStorage : window.localStorage; } catch { return null; } };
const read = (k: string, session = false) => { try { return box(session)?.getItem(k) ?? null; } catch { return null; } };
const write = (k: string, v: string | null, session = false) => { try { if (v === null) box(session)?.removeItem(k); else box(session)?.setItem(k, v); } catch { /* stockage refusé */ } };

export const canPush = () => "Notification" in window && "serviceWorker" in navigator && "PushManager" in window;
export const turnedOff = () => read(OFF) === "1";
export const forgetVisit = () => write(SENT, null, true);
const ready = async () => { await navigator.serviceWorker.register("/sw.js"); return navigator.serviceWorker.ready; };
const bytes = (s: string) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(s.length / 4) * 4, "=")), (c) => c.charCodeAt(0));
const text = (b: ArrayBuffer | null) => btoa(String.fromCharCode(...new Uint8Array(b ?? new ArrayBuffer(0)))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

export async function subscribed(): Promise<boolean> {
  if (!canPush() || Notification.permission !== "granted" || turnedOff()) return false;
  return !!(await (await navigator.serviceWorker.getRegistration())?.pushManager.getSubscription());
}

// Enregistre l'appareil. once : une seule fois par visite et par langue. Renvoie un message d'erreur, ou null si tout va bien.
export async function turnOn(lang: string, once = false): Promise<string | null> {
  if (once && (!canPush() || Notification.permission !== "granted" || turnedOff() || read(SENT, true) === lang)) return null;
  try {
    const db = createClient();
    const { data, error } = await db.rpc("push_state");
    const key = (data as { key: string | null } | null)?.key;
    if (error || !key) return "Les alertes ne sont pas encore prêtes : réessayez dans une minute";
    const push = (await ready()).pushManager;
    let sub = await push.getSubscription();
    if (sub && text(sub.options.applicationServerKey) !== key) { await sub.unsubscribe(); sub = null; }
    sub ??= await push.subscribe({ userVisibleOnly: true, applicationServerKey: bytes(key) });
    const { error: refused } = await db.rpc("push_save", { p_endpoint: sub.endpoint, p_p256dh: text(sub.getKey("p256dh")), p_auth: text(sub.getKey("auth")), p_lang: lang });
    if (refused) return refused.message;
    write(OFF, null);
    write(SENT, lang, true);
    return null;
  } catch {
    return "Cet appareil n'a pas pu activer les alertes : réessayez, ou utilisez un autre navigateur";
  }
}

export async function turnOff(): Promise<void> {
  write(OFF, "1");
  forgetVisit();
  const sub = await (await navigator.serviceWorker.getRegistration())?.pushManager.getSubscription();
  if (!sub) return;
  await createClient().rpc("push_drop", { p_endpoint: sub.endpoint });
  await sub.unsubscribe();
}
