import { getTr } from "@/lib/langue";
import type { Rate, Trust, TrustDetail } from "@/lib/confiance";

// Indice et badges d'un conducteur ou d'un chauffeur, calculés par la base sur ses vrais trajets.
export function TrustBadges({ t }: { t?: Trust }) {
  const { tr } = getTr();
  if (!t) return null;
  const names: Record<string, string> = { nouveau: tr("Nouveau sur Transvia", "New on Transvia"), experimente: tr("Expérimenté", "Experienced"), fiable: tr("Ne se désiste pas", "Never withdraws"), bien_note: tr("Très bien noté", "Top rated") };
  return (
    <span className="flex flex-wrap gap-1 text-xs font-semibold">
      {t.score !== null && <span className="rounded-full bg-navy px-2 py-0.5 text-white">{tr("Confiance", "Trust")} {t.score}/100</span>}
      {t.badges.map((b) => <span key={b} className={`rounded-full px-2 py-0.5 ${b === "nouveau" ? "bg-sand" : "bg-green-50 text-green-800"}`}>{b === "nouveau" ? "" : "✓ "}{names[b] ?? b}</span>)}
    </span>
  );
}

// « Répond à 90 % des messages, en général en 2 h »
export function ReplyRate({ r }: { r?: Rate }) {
  const { tr } = getTr();
  if (!r || r.rate === null) return null;
  return <span className="block">{tr("Répond à", "Replies to")} <b>{r.rate} %</b> {tr("des messages en moins de 24 h", "of messages within 24 h")}{r.hours !== null ? ` · ${r.hours < 1 ? tr("en général en moins d'une heure", "usually within an hour") : `${tr("en général en", "usually in")} ${Math.round(r.hours)} h`}` : ""}</span>;
}

// Le détail, pour la personne elle-même.
export function TrustCard({ t, rate }: { t?: TrustDetail; rate?: Rate }) {
  const { tr } = getTr();
  if (!t) return null;
  const rows: [string, string][] = [
    [tr("Note des clients", "Customer rating"), t.stars ? `${t.stars} ★ (${t.ratings})` : tr("pas encore d'avis", "no review yet")],
    [tr("Trajets terminés en 12 mois", "Trips completed in 12 months"), String(t.done)],
    [tr("Désistements après une réservation", "Withdrawals after a booking"), String(t.dropped)],
    [tr("Signalements confirmés en 6 mois", "Reports upheld in 6 months"), String(t.incidents)],
    [tr("Identité vérifiée", "Identity checked"), t.verified ? tr("Oui", "Yes") : tr("Non", "No")],
  ];
  return (
    <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
      <h2 className="text-base font-bold">{tr("Mon indice de confiance", "My trust score")}</h2>
      <TrustBadges t={t} />
      {t.score === null && <p>{tr("Il s'affiche après trois trajets terminés.", "It appears after three completed trips.")}</p>}
      <dl>{rows.map(([l, v]) => <div key={l} className="flex justify-between gap-3 border-t py-1"><dt>{l}</dt><dd className="font-semibold">{v}</dd></div>)}</dl>
      {rate && <p className="border-t pt-2">{rate.rate === null ? tr("Votre taux de réponse aux messages s'affiche après trois conversations.", "Your message reply rate appears after three conversations.") : <ReplyRate r={rate} />}</p>}
      <details><summary className="cursor-pointer font-semibold underline">{tr("Comment est-il calculé ?", "How is it calculated?")}</summary>
        <p className="mt-1">{tr("Sur 100 : 50 pour la note des clients, 30 pour les trajets faits sans se désister, 10 pour l'identité vérifiée, 10 pour l'expérience (20 trajets). Chaque signalement confirmé par l'équipe retire 15 points pendant 6 mois. Les clients voient l'indice et les badges, pas ce détail.", "Out of 100: 50 for customer ratings, 30 for trips made without withdrawing, 10 for a checked identity, 10 for experience (20 trips). Each report upheld by the team removes 15 points for 6 months. Customers see the score and the badges, not this detail.")}</p>
      </details>
    </section>
  );
}
