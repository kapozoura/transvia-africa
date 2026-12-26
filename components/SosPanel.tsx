"use client";

import { useState } from "react";
import { createClient } from "@/lib/supabase/client";

type Contact = { id: string; name: string; phone: string };
const NUMBERS = [["Police", "110"], ["Pompiers", "180"], ["SAMU", "185"]];

export default function SosPanel({ service, objectId, label, contacts, open }: { service?: string; objectId?: string; label?: string; contacts: Contact[]; open: boolean }) {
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
    if (failed) return setError("L'alerte n'est pas partie. Appelez directement les secours.");
    setStep("sent");
    locate();
  }
  function locate() {
    if (!navigator.geolocation) return setWhere("Position indisponible sur cet appareil.");
    setWhere("Recherche de votre position…");
    navigator.geolocation.getCurrentPosition(
      async ({ coords }) => {
        const { error: failed } = await send(coords.latitude, coords.longitude, coords.accuracy);
        setPlace(`https://www.google.com/maps?q=${coords.latitude.toFixed(6)},${coords.longitude.toFixed(6)}`);
        setWhere(failed ? "Position trouvée, mais pas transmise à Transvia." : "Position transmise à Transvia.");
      },
      () => setWhere("Position non transmise : autorisation refusée ou signal absent."),
      { enableHighAccuracy: true, timeout: 15000 },
    );
  }
  async function cancel() {
    setBusy(true);
    const { error: failed } = await createClient().rpc("sec_sos_cancel");
    setBusy(false);
    if (failed) return setError("L'annulation n'a pas marché : réessayez.");
    setPlace(null);
    setWhere("");
    setStep("idle");
  }
  const text = encodeURIComponent(`J'ai besoin d'aide. ${label ? `${label}. ` : ""}${place ? `Ma position : ${place}` : "Appelle-moi tout de suite."}`);

  return (
    <section className="space-y-3 rounded-xl border-2 border-red-600 bg-white p-4 shadow-sm">
      <h2 className="font-bold text-red-700">En cas de danger</h2>
      <p className="text-sm">Appelez d&apos;abord les secours (Côte d&apos;Ivoire) :</p>
      <div className="flex flex-wrap gap-2">
        {NUMBERS.map(([who, n]) => <a key={n} href={`tel:${n}`} className="rounded bg-red-600 px-4 py-3 font-bold text-white">{who} {n}</a>)}
      </div>
      {step === "idle" && <button type="button" onClick={() => setStep("confirm")} className="w-full rounded border-2 border-red-600 px-4 py-3 font-bold text-red-700">SOS : alerter l&apos;équipe Transvia</button>}
      {step === "confirm" && (
        <div className="space-y-2 rounded bg-red-50 p-3">
          <p className="text-sm font-semibold">Envoyer une alerte à Transvia{label ? ` pour : ${label}` : ""} ? Votre téléphone demandera ensuite l&apos;accès à votre position.</p>
          <div className="flex flex-wrap gap-2">
            <button type="button" disabled={busy} onClick={alertTeam} className="rounded bg-red-600 px-4 py-2 font-bold text-white disabled:opacity-60">{busy ? "Envoi…" : "Oui, envoyer l'alerte"}</button>
            <button type="button" onClick={() => setStep("idle")} className="rounded border px-4 py-2 font-bold">Non</button>
          </div>
        </div>
      )}
      {step === "sent" && (
        <div role="status" className="space-y-2 rounded bg-red-50 p-3 text-sm">
          <p className="font-bold">Alerte envoyée à Transvia. {where}</p>
          <p>Transvia n&apos;est pas un service de secours et ne peut pas garantir une réponse immédiate.</p>
          {contacts.map((c) => <a key={c.id} href={`sms:${c.phone}?body=${text}`} className="mr-2 inline-block rounded bg-navy px-3 py-2 font-bold text-white">SMS à {c.name}</a>)}
          <div className="flex flex-wrap gap-3 pt-1">
            {!place && <button type="button" onClick={locate} className="font-semibold underline">Envoyer ma position</button>}
            <button type="button" disabled={busy} onClick={cancel} className="font-semibold underline">Je suis en sécurité, annuler l&apos;alerte</button>
          </div>
        </div>
      )}
      {error && <p role="alert" className="rounded bg-red-600 p-3 text-sm font-bold text-white">{error}</p>}
    </section>
  );
}
