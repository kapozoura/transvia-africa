"use client";

import { usePathname } from "next/navigation";
import Icon from "@/components/Icon";
import { serviceOf } from "@/lib/services";

// Bande de couleur en haut des pages d'un service, et avis quand la page n'est pas encore traduite.
const TRANSLATED = /^\/($|recherche|voyages|favoris|idees|wallet|securite$|compte|auth\/(login|signup)|autocar($|\/billets|\/[0-9a-f]{8}-)|vtc($|\/series)|covoiturage($|\/trajet|\/reservations)|colis($|\/envoyer)|fret$|location($|\/mes-locations)|transports($|\/titres))/;
export default function ServiceStripe({ en }: { en: boolean }) {
  const path = usePathname();
  const s = serviceOf(path);
  return (
    <>
      {s && <div className="text-white print:hidden" style={{ background: s.color }}><p className="mx-auto flex max-w-4xl items-center gap-2 px-4 py-2 text-sm font-bold"><Icon name={s.key} size={20} />{en ? s.en : s.fr}</p></div>}
      {en && !TRANSLATED.test(path) && <p lang="en" className="bg-amber/20 px-4 py-2 text-center text-sm print:hidden">This page is only available in French for now.</p>}
    </>
  );
}
