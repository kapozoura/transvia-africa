import { getTr } from "@/lib/langue";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { dayPlus } from "@/lib/roles";

type Alert = { label: string; about: string | null; expires_on: string | null; refused: boolean; reason: string | null };

// Rappel affiché à l'utilisateur connecté : documents refusés, expirés ou à renouveler sous 30 jours.
export default async function DocumentAlerts() {
  const { tx, tr, fmtDay } = getTr();
  const { data } = await createClient().rpc("doc_my_alerts");
  const alerts = (data ?? []) as Alert[];
  if (alerts.length === 0) return null;
  const urgent = alerts.some((a) => a.refused || (a.expires_on ?? "") < dayPlus(0));
  return (
    <section role="status" className={`mb-5 rounded-xl p-4 text-sm ${urgent ? "bg-red-50 text-red-700" : "bg-amber/20"}`}>
      <p className="font-bold">{urgent ? tr("Document à renouveler : votre activité est bloquée", "Document to renew: your activity is blocked") : tr("Document bientôt expiré", "Document expiring soon")}</p>
      <ul className="mt-1 space-y-1">
        {alerts.map((a, i) => (
          <li key={i}>{tx(a.label)}{a.about ? ` (${a.about})` : ""} : {a.refused ? `${tr("refusé,", "declined,")} ${a.reason}` : (a.expires_on ?? "") < dayPlus(0) ? `${tr("expiré le", "expired on")} ${fmtDay(a.expires_on!)}` : `${tr("expire le", "expires on")} ${fmtDay(a.expires_on!)}`}</li>
        ))}
      </ul>
      <p className="mt-1">{tr("Pièces de vos rôles :", "Documents for your roles:")} <Link href="/compte" className="font-semibold underline">{tr("Mon compte", "My account")}</Link>{tr(". Papiers d'un véhicule : dans l'espace où il est enregistré.", ". Vehicle documents: in the space where the vehicle is registered.")}</p>
    </section>
  );
}
