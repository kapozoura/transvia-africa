"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";

// Ouvre une pièce privée dans la fiche. L'image n'est chargée qu'au clic : « vue » veut dire vraiment ouverte.
export default function DocView({ id, label, mime, seen }: { id: string; label: string; mime: string; seen: boolean }) {
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const [failed, setFailed] = useState(false);
  const [big, setBig] = useState(false);
  const button = "rounded border border-navy px-3 py-2 font-bold";
  if (!mime.startsWith("image/")) return <a href={`/documents/${id}`} target="_blank" rel="noreferrer" onClick={() => setTimeout(() => router.refresh(), 2500)} className={button}>{seen ? "Revoir le PDF" : "Ouvrir le PDF"}</a>;
  return (
    <>
      <button type="button" aria-expanded={open} onClick={() => { setOpen(!open); setFailed(false); }} className={button}>{open ? "Fermer" : seen ? "Revoir" : "Voir"}</button>
      {open && (failed ? <p role="alert" className="w-full font-semibold text-red-700">Fichier introuvable ou illisible. Refusez la pièce si cela continue.</p>
        : <button type="button" onClick={() => setBig(!big)} aria-label={big ? "Réduire" : "Agrandir"} className="w-full overflow-auto rounded border bg-sand">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={`/documents/${id}`} alt={label} onLoad={() => { if (!seen) router.refresh(); }} onError={() => setFailed(true)} className={big ? "max-w-none" : "mx-auto max-h-[70vh] w-auto max-w-full"} />
        </button>)}
    </>
  );
}
