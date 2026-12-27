"use client";

import { usePathname } from "next/navigation";
import { useTr } from "@/components/Langue";
import Icon from "@/components/Icon";
import { SERVICES, serviceOf } from "@/lib/services";

// Bande de couleur en haut des pages d'un service, et avis quand la page n'est pas encore traduite.
const FRENCH_ONLY = /^\/(admin|conditions|confidentialite|mentions-legales|auth\/lien)/;
export type Closed = { service: string; reason: string; until: string | null };
export default function ServiceStripe({ closed }: { closed: Closed[] }) {
  const { lang, tr } = useTr();
  const path = usePathname();
  const s = serviceOf(path);
  const shown = closed.filter((c) => (s ? c.service === s.key : path === "/" || path === "/recherche" || path === "/voyages"));
  return (
    <>
      {s && <div className="text-white print:hidden" style={{ background: s.color }}><p className="mx-auto flex max-w-4xl items-center gap-2 px-4 py-2 text-sm font-bold"><Icon name={s.key} size={20} />{tr(s.fr, s.en)}</p></div>}
      {shown.map((c) => { const x = SERVICES.find((v) => v.key === c.service)!; return <p key={c.service} role="status" className="bg-red-50 px-4 py-3 text-center text-sm font-semibold text-red-700 print:hidden">{tr(x.fr, x.en)} : {tr("service suspendu pour le moment.", "service paused for now.")} {c.reason}{/[.!?]$/.test(c.reason) ? "" : "."} {c.until ? `${tr("Réouverture prévue :", "Planned reopening:")} ${c.until}. ` : ""}{tr("Ce qui est déjà réservé continue.", "What is already booked goes ahead.")}</p>; })}
      {lang !== "fr" && FRENCH_ONLY.test(path) && <p className="bg-amber/20 px-4 py-2 text-center text-sm print:hidden">{tr("", "This page is only available in French for now.")}</p>}
    </>
  );
}
