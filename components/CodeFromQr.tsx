"use client";

import { useEffect, useState } from "react";
import { useTr } from "@/components/Langue";

// Après la lecture du QR code du destinataire : le code arrive après le « # » de l'adresse, qui n'est jamais envoyé au serveur.
// On le place dans le formulaire du bon colis, puis on l'efface de l'adresse.
export default function CodeFromQr({ parcel }: { parcel: string }) {
  const { tr } = useTr();
  const [done, setDone] = useState(false);
  useEffect(() => {
    const code = window.location.hash.match(/^#([0-9]{6})$/)?.[1];
    if (!code) return;
    window.history.replaceState(null, "", window.location.pathname + window.location.search);
    const input = Array.from(document.querySelectorAll<HTMLInputElement>("input[name=otp]")).find((i) => i.form?.querySelector<HTMLInputElement>("input[name=ref]")?.value === parcel);
    if (!input) return;
    input.value = code;
    input.scrollIntoView({ block: "center" });
    setDone(true);
  }, [parcel]);
  return done ? <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tr("Code du destinataire lu pour", "Recipient's code read for")} {parcel}. {tr("Vérifiez le colis, puis confirmez la remise.", "Check the parcel, then confirm the handover.")}</p> : null;
}
