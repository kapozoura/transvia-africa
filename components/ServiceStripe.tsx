"use client";

import { usePathname } from "next/navigation";
import { useTr } from "@/components/Langue";
import Icon from "@/components/Icon";
import { serviceOf } from "@/lib/services";

// Bande de couleur en haut des pages d'un service, et avis quand la page n'est pas encore traduite.
const FRENCH_ONLY = /^\/(admin|conditions|confidentialite|mentions-legales|auth\/lien)/;
export default function ServiceStripe() {
  const { lang, tr } = useTr();
  const path = usePathname();
  const s = serviceOf(path);
  return (
    <>
      {s && <div className="text-white print:hidden" style={{ background: s.color }}><p className="mx-auto flex max-w-4xl items-center gap-2 px-4 py-2 text-sm font-bold"><Icon name={s.key} size={20} />{tr(s.fr, s.en)}</p></div>}
      {lang !== "fr" && FRENCH_ONLY.test(path) && <p className="bg-amber/20 px-4 py-2 text-center text-sm print:hidden">{tr("", "This page is only available in French for now.")}</p>}
    </>
  );
}
