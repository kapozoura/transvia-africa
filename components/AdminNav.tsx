import Link from "next/link";
import { createClient } from "@/lib/supabase/server";

const ADMIN = ["admin", "fondateur"];
const PAGES: [string, string, string[]][] = [
  ["/admin", "Validations", ADMIN], ["/admin/partenaires", "Partenaires", ADMIN], ["/admin/services", "Services", ADMIN], ["/admin/securite", "Sécurité", ADMIN], ["/admin/fret", "Litiges Fret", ADMIN], ["/admin/utilisateurs", "Utilisateurs", ADMIN], ["/admin/messages", "Messages reçus", ADMIN], ["/admin/retours", "Retours et pannes", ADMIN], ["/admin/ecrire", "Écrire", ADMIN], ["/admin/idees", "Idées", ADMIN],
  ["/admin/versements", "Versements", ADMIN], ["/admin/journal", "Journal", ADMIN], ["/admin/pilotage", "Tableaux de bord", [...ADMIN, "finance", "croissance"]], ["/admin/finance", "Finance", ["finance", "fondateur"]], ["/admin/paiements", "Paiements", ["finance", "fondateur"]], ["/admin/croissance", "Croissance", ["croissance", "fondateur"]], ["/admin/avantages", "Avantages", ["croissance", "fondateur"]], ["/admin/pays", "Pays", ["fondateur"]], ["/admin/fondateur", "Fondateur", ["fondateur"]], ["/admin/sauvegarde", "Sauvegarde", ["fondateur"]], ["/admin/ouverture", "Prêt à ouvrir", ["fondateur"]],
];

export default async function AdminNav({ current, ok, error }: { current: string; ok?: string; error?: string }) {
  const role = ((await createClient().rpc("pil_role")).data as string | null) ?? "";
  return (
    <>
      <nav aria-label="Administration" className="flex flex-wrap gap-2 text-sm font-semibold">
        {PAGES.filter(([, , roles]) => roles.includes(role)).map(([href, label]) => <Link key={href} href={href} aria-current={href === current ? "page" : undefined} className={`rounded px-3 py-2 ${href === current ? "bg-navy text-white" : "bg-white shadow-sm"}`}>{label}</Link>)}
      </nav>
      {ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{ok}</p>}
      {error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
    </>
  );
}
