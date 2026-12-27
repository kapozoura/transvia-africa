"use client";

import { useEffect, useState } from "react";
import { useTr } from "@/components/Langue";
import QrCode from "@/components/QrCode";

// Le destinataire n'a pas besoin de compte : tout est dans son lien, après le « # ».
export default function PickupPass() {
  const { tr } = useTr();
  const [pass, setPass] = useState<{ parcel: string; code: string } | null | undefined>();
  useEffect(() => {
    const read = () => { const m = window.location.hash.toUpperCase().match(/^#(TVC-[0-9A-Z]{6})\.([0-9]{6})$/); setPass(m ? { parcel: m[1], code: m[2] } : null); };
    read();
    window.addEventListener("hashchange", read);
    return () => window.removeEventListener("hashchange", read);
  }, []);
  if (pass === undefined) return null;
  if (!pass) return <p role="alert" className="rounded-xl bg-white p-4 text-sm shadow-sm">{tr("Ce lien est incomplet. Demandez à l'expéditeur de vous l'envoyer de nouveau, ou donnez le code à 6 chiffres qu'il vous a transmis.", "This link is incomplete. Ask the sender to send it again, or give the 6-digit code they sent you.")}</p>;
  return (
    <section className="flex flex-col items-center gap-3 rounded-xl bg-white p-4 text-center shadow-sm">
      <p className="font-bold">{pass.parcel}</p>
      <QrCode text={`${window.location.origin}/colis/scan?c=${pass.parcel}#${pass.code}`} label={tr("QR code de retrait", "Parcel QR code")} />
      <p>{tr("Code de retrait :", "Parcel release code:")} <b className="text-2xl tracking-widest">{pass.code}</b></p>
      <p className="text-sm">{tr("Montrez ce QR code, ou donnez le code, seulement au moment où on vous remet le colis. Ne le partagez avec personne d'autre.", "Show this QR code, or give the code, only when the parcel is handed to you. Do not share it with anyone else.")}</p>
      <a href={`/suivi?ref=${pass.parcel}`} className="rounded bg-navy px-4 py-2 font-bold text-white">{tr("Suivre le colis", "Track the parcel")}</a>
    </section>
  );
}
