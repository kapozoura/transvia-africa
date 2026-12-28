"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { useTr } from "@/components/Langue";
import { canPush, subscribed, turnOff, turnOn } from "@/lib/push";
import { createClient } from "@/lib/supabase/client";

type State = "on" | "off" | "denied" | "iphone" | "none";
const card = "space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm";

async function look(): Promise<State> {
  if (!canPush()) return /iPhone|iPad/.test(navigator.userAgent) || (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1) ? "iphone" : "none";
  if (Notification.permission === "denied") return "denied";
  return (await subscribed()) ? "on" : "off";
}

// Alertes de l'appareil. compact : simple rappel sur les pages où une alerte manquée coûte une course.
export default function NotificationPermission({ quiet = true, compact = false }: { quiet?: boolean; compact?: boolean }) {
  const { lang, tr, tx } = useTr();
  const [state, setState] = useState<State | null>(null);
  const [night, setNight] = useState(quiet);
  const [busy, setBusy] = useState(false);
  const [say, setSay] = useState<{ ok: boolean; text: string } | null>(null);
  useEffect(() => { look().then(setState, () => setState("none")); }, []);
  // Certains navigateurs (Edge) cachent la demande derrière une cloche : l'accord peut venir plus tard, ou des réglages.
  useEffect(() => {
    let status: PermissionStatus | null = null, gone = false;
    const change = () => { setBusy(false); setSay(null); look().then(setState, () => setState("none")); };
    navigator.permissions?.query({ name: "notifications" }).then((s) => { if (gone) return; status = s; s.addEventListener("change", change); }, () => undefined);
    return () => { gone = true; status?.removeEventListener("change", change); };
  }, []);
  if (!state || (compact && (state === "on" || state === "none"))) return null;
  if (compact) {
    return <p className={card}><b>{tr("Alertes coupées sur cet appareil.", "Alerts are off on this device.")}</b> {tr("Vous ne serez pas prévenu quand Transvia est fermé.", "You will not be told anything while Transvia is closed.")} <Link href="/notifications" className="font-semibold underline">{tr("Activer les alertes", "Turn on alerts")}</Link></p>;
  }
  const run = (work: () => Promise<{ ok: boolean; text: string } | null>) => async () => {
    setBusy(true); setSay(null);
    try { setSay(await work()); } catch { setSay({ ok: false, text: tr("Un problème est survenu : réessayez.", "Something went wrong: try again.") }); }
    setState(await look().catch(() => "none" as const)); setBusy(false);
  };
  const activate = run(async () => {
    // Le navigateur attend l'accord de la personne, parfois derrière une simple icône : on lui dit où regarder.
    setSay({ ok: true, text: tr("Votre navigateur vous demande votre accord : touchez « Autoriser ». Rien ne s'affiche ? Touchez la cloche ou l'icône de réglages dans la barre d'adresse, puis « Autoriser ».", "Your browser is asking for your permission: tap Allow. Nothing showing? Tap the bell or settings icon in the address bar, then Allow.") });
    const answer = await Notification.requestPermission();
    setSay(null);
    if (answer === "default") return { ok: false, text: tr("L'accord n'a pas été donné : touchez encore « Activer les alertes », puis « Autoriser ».", "Permission was not given: tap Turn on alerts again, then Allow.") };
    if (answer !== "granted") return null;
    const failed = await turnOn(lang);
    return failed ? { ok: false, text: tx(failed) } : { ok: true, text: tr("C'est fait. Appuyez sur « Envoyer un essai » pour vérifier.", "Done. Tap Send a test to check.") };
  });
  const test = run(async () => {
    const { error } = await createClient().rpc("push_test");
    return error ? { ok: false, text: tx(error.message) } : { ok: true, text: tr("Essai envoyé : fermez Transvia, l'alerte arrive en quelques secondes.", "Test sent: close Transvia, the alert arrives within seconds.") };
  });
  const button = "rounded bg-amber px-4 py-2 font-bold text-navy disabled:opacity-60";
  return (
    <div className={card}>
      <h2 className="text-base font-bold">{tr("Alertes sur cet appareil", "Alerts on this device")}{state === "on" ? <span className="ms-2 rounded bg-green-50 px-2 py-0.5 text-sm text-green-700">{tr("activées", "turned on")}</span> : null}</h2>
      {state === "on" && <p>{tr("Vous êtes prévenu ici même quand Transvia est fermé, tant que vous restez connecté.", "You are told here even when Transvia is closed, as long as you stay signed in.")}</p>}
      {state === "off" && <p>{tr("Soyez prévenu d'une course, d'un colis ou d'un retard même quand Transvia est fermé.", "Hear about a ride, a parcel or a delay even when Transvia is closed.")}</p>}
      {state === "denied" && <p>{tr("Alertes bloquées sur cet appareil : autorisez les notifications de ce site dans les réglages du navigateur.", "Alerts are blocked on this device: allow notifications for this site in your browser settings.")}</p>}
      {state === "iphone" && <p>{tr("Sur iPhone et iPad : dans Safari, touchez Partager, puis « Sur l'écran d'accueil ». Ouvrez ensuite Transvia depuis cette icône et revenez ici.", "On iPhone and iPad: in Safari, tap Share, then Add to Home Screen. Then open Transvia from that icon and come back here.")}</p>}
      {state === "none" && <p>{tr("Ce navigateur ne permet pas les alertes. Vos notifications restent visibles ici.", "This browser does not support alerts. Your notifications stay visible here.")}</p>}
      {state === "off" && <button type="button" disabled={busy} className={button} onClick={activate}>{tr("Activer les alertes", "Turn on alerts")}</button>}
      {state === "on" && (
        <div className="flex flex-wrap items-center gap-3">
          <button type="button" disabled={busy} className={button} onClick={test}>{tr("Envoyer un essai", "Send a test")}</button>
          <button type="button" disabled={busy} className="rounded border border-navy/30 px-4 py-2 font-semibold disabled:opacity-60" onClick={run(async () => { await turnOff(); return null; })}>{tr("Couper sur cet appareil", "Turn off on this device")}</button>
        </div>
      )}
      {say && <p role="status" className={`rounded p-3 font-semibold ${say.ok ? "bg-green-50 text-green-700" : "bg-red-50 text-red-700"}`}>{say.text}</p>}
      {(state === "on" || state === "off") && (
        <label className="flex items-start gap-2 border-t pt-2">
          <input type="checkbox" className="mt-1" checked={night} disabled={busy} onChange={(e) => { const v = e.target.checked; setNight(v); void run(async () => { const { error } = await createClient().rpc("push_night", { p_quiet: v }); if (error) setNight(!v); return error ? { ok: false, text: tx(error.message) } : null; })(); }} />
          <span><b>{tr("Calme la nuit, de 22 h à 7 h", "Quiet at night, 10 pm to 7 am")}</b><br />{tr("Documents, factures, offres, fret et location attendent 7 h. Courses, billets, colis, messages et sécurité arrivent toujours tout de suite.", "Documents, invoices, offers, freight and rental wait until 7 am. Rides, tickets, parcels, messages and safety always arrive at once.")}</span>
        </label>
      )}
    </div>
  );
}
