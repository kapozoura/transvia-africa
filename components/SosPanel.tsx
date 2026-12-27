"use client";

import { useState } from "react";
import { useTr } from "@/components/Langue";
import { createClient } from "@/lib/supabase/client";

type Contact = { id: string; name: string; phone: string };
export type Help = { country: string; first: boolean; numbers: [string, string][] };

export default function SosPanel({ service, objectId, label, contacts, open, help }: { help: Help[]; service?: string; objectId?: string; label?: string; contacts: Contact[]; open: boolean }) {
  const { tr } = useTr();
  const [step, setStep] = useState<"idle" | "confirm" | "sent">(open ? "sent" : "idle");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [place, setPlace] = useState<string | null>(null);
  const [where, setWhere] = useState("");

  const send = (lat?: number, lng?: number, accuracy?: number) =>
    createClient().rpc("sec_sos_send", { p_service: service ?? null, p_object: objectId ?? null, p_lat: lat ?? null, p_lng: lng ?? null, p_accuracy: accuracy === undefined ? null : Math.round(accuracy) });

  // L'alerte part d'abord ; la position la complète ensuite, si la personne l'autorise.
  async function alertTeam() {
    setBusy(true);
    setError("");
    const { error: failed } = await send();
    setBusy(false);
    if (failed) return setError(tr("L'alerte n'est pas partie. Appelez directement les secours.", "The alert was not sent. Call the emergency services directly."));
    setStep("sent");
    locate();
  }
  function locate() {
    if (!navigator.geolocation) return setWhere(tr("Position indisponible sur cet appareil.", "Location not available on this device."));
    setWhere(tr("Recherche de votre position…", "Finding your location…"));
    navigator.geolocation.getCurrentPosition(
      async ({ coords }) => {
        const { error: failed } = await send(coords.latitude, coords.longitude, coords.accuracy);
        setPlace(`https://www.google.com/maps?q=${coords.latitude.toFixed(6)},${coords.longitude.toFixed(6)}`);
        setWhere(failed ? tr("Position trouvée, mais pas transmise à Transvia.", "Location found, but not sent to Transvia.") : tr("Position transmise à Transvia.", "Location sent to Transvia."));
      },
      () => setWhere(tr("Position non transmise : autorisation refusée ou signal absent.", "Location not sent: permission denied or no signal.")),
      { enableHighAccuracy: true, timeout: 15000 },
    );
  }
  async function cancel() {
    setBusy(true);
    const { error: failed } = await createClient().rpc("sec_sos_cancel");
    setBusy(false);
    if (failed) return setError(tr("L'annulation n'a pas marché : réessayez.", "Cancelling did not work: try again."));
    setPlace(null);
    setWhere("");
    setStep("idle");
  }
  const text = encodeURIComponent(`${tr("J'ai besoin d'aide.", "I need help.")} ${label ? `${label}. ` : ""}${place ? `${tr("Ma position :", "My location:")} ${place}` : tr("Appelle-moi tout de suite.", "Call me right now.")}`);
  const row = (h: Help) => (
    <div key={h.country} className="space-y-2">
          {help.length > 1 && <p className="text-sm font-bold">{h.country}</p>}
          <div className="flex flex-wrap gap-2">{h.numbers.map(([who, n]) => <a key={who} href={`tel:${n}`} className="rounded bg-red-600 px-4 py-3 font-bold text-white">{who} {n}</a>)}</div>
        </div>
  );

  return (
    <section className="space-y-3 rounded-xl border-2 border-red-600 bg-white p-4 shadow-sm">
      <h2 className="font-bold text-red-700">{tr("En cas de danger", "In case of danger")}</h2>
      <p className="text-sm">{tr("Appelez d'abord les secours :", "First call the emergency services:")}</p>
      {help.filter((h) => h.first).map((h) => row(h))}
      {help.some((h) => !h.first) && <details className="space-y-2"><summary className="cursor-pointer text-sm font-semibold underline">{tr("Secours dans les autres pays", "Emergency services in other countries")}</summary>{help.filter((h) => !h.first).map((h) => row(h))}</details>}
      {step === "idle" && <button type="button" onClick={() => setStep("confirm")} className="w-full rounded border-2 border-red-600 px-4 py-3 font-bold text-red-700">{tr("SOS : alerter l'équipe Transvia", "SOS: alert the Transvia team")}</button>}
      {step === "confirm" && (
        <div className="space-y-2 rounded bg-red-50 p-3">
          <p className="text-sm font-semibold">{tr("Envoyer une alerte à Transvia", "Send an alert to Transvia")}{label ? ` ${tr("pour :", "for:")} ${label}` : ""} {tr("? Votre téléphone demandera ensuite l'accès à votre position.", "? Your phone will then ask for access to your location.")}</p>
          <div className="flex flex-wrap gap-2">
            <button type="button" disabled={busy} onClick={alertTeam} className="rounded bg-red-600 px-4 py-2 font-bold text-white disabled:opacity-60">{busy ? tr("Envoi…", "Sending…") : tr("Oui, envoyer l'alerte", "Yes, send the alert")}</button>
            <button type="button" onClick={() => setStep("idle")} className="rounded border px-4 py-2 font-bold">{tr("Non", "No")}</button>
          </div>
        </div>
      )}
      {step === "sent" && (
        <div role="status" className="space-y-2 rounded bg-red-50 p-3 text-sm">
          <p className="font-bold">{tr("Alerte envoyée à Transvia.", "Alert sent to Transvia.")} {where}</p>
          <p>{tr("Transvia n'est pas un service de secours et ne peut pas garantir une réponse immédiate.", "Transvia is not an emergency service and cannot guarantee an immediate answer.")}</p>
          {contacts.map((c) => <a key={c.id} href={`sms:${c.phone}?body=${text}`} className="me-2 inline-block rounded bg-navy px-3 py-2 font-bold text-white">{tr("SMS à", "Text")} {c.name}</a>)}
          <div className="flex flex-wrap gap-3 pt-1">
            {!place && <button type="button" onClick={locate} className="font-semibold underline">{tr("Envoyer ma position", "Send my location")}</button>}
            <button type="button" disabled={busy} onClick={cancel} className="font-semibold underline">{tr("Je suis en sécurité, annuler l'alerte", "I am safe, cancel the alert")}</button>
          </div>
        </div>
      )}
      {error && <p role="alert" className="rounded bg-red-600 p-3 text-sm font-bold text-white">{error}</p>}
    </section>
  );
}
