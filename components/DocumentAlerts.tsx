import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { dayPlus, fmtDay } from "@/lib/roles";

type Alert = { label: string; about: string | null; expires_on: string | null; refused: boolean; reason: string | null };

// Rappel affiché à l'utilisateur connecté : documents refusés, expirés ou à renouveler sous 30 jours.
export default async function DocumentAlerts() {
  const { data } = await createClient().rpc("doc_my_alerts");
  const alerts = (data ?? []) as Alert[];
  if (alerts.length === 0) return null;
  const urgent = alerts.some((a) => a.refused || (a.expires_on ?? "") < dayPlus(0));
  return (
    <section role="status" className={`mb-5 rounded-xl p-4 text-sm ${urgent ? "bg-red-50 text-red-700" : "bg-amber/20"}`}>
      <p className="font-bold">{urgent ? "Document à renouveler : votre activité est bloquée" : "Document bientôt expiré"}</p>
      <ul className="mt-1 space-y-1">
        {alerts.map((a, i) => (
          <li key={i}>{a.label}{a.about ? ` (${a.about})` : ""} : {a.refused ? `refusé, ${a.reason}` : (a.expires_on ?? "") < dayPlus(0) ? `expiré le ${fmtDay(a.expires_on!)}` : `expire le ${fmtDay(a.expires_on!)}`}</li>
        ))}
      </ul>
      <p className="mt-1">Pièces de vos rôles : <Link href="/compte" className="font-semibold underline">Mon compte</Link>. Papiers d&apos;un véhicule : dans l&apos;espace où il est enregistré.</p>
    </section>
  );
}
