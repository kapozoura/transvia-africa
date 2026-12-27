import { fcfa, fmtDate } from "@/lib/roles";

export type Move = { id: number; kind: string; amount_fcfa: number; who: string | null; email: string | null; reason: string; author: string | null; created_at: string; budget_after: number };
export default function MoveList({ moves }: { moves: Move[] }) {
  if (moves.length === 0) return <p className="text-sm text-navy/60">Aucune écriture pour le moment.</p>;
  return (
    <ul className="text-sm">
      {moves.map((m) => (
        <li key={m.id} className="flex flex-wrap justify-between gap-2 border-t py-2">
          <span className="min-w-0 break-words"><b>{m.kind === "dotation" ? (m.amount_fcfa > 0 ? "Dotation du budget" : "Budget repris") : `${m.amount_fcfa < 0 ? "Versé à" : "Repris à"} ${m.who || m.email}`}</b> · {m.reason}<span className="block text-navy/60">{m.author ?? "Reprise automatique"}, {fmtDate(m.created_at)}</span></span>
          <span className="text-right tabular-nums"><b>{fcfa(Math.abs(m.amount_fcfa))}</b><span className="block text-navy/60">reste {fcfa(m.budget_after)}</span></span>
        </li>
      ))}
    </ul>
  );
}
