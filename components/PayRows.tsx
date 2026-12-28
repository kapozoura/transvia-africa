import Link from "next/link";
import { getTr } from "@/lib/langue";
import { OPERATORS, PAY_STATUS, payTone, type PayOrder } from "@/lib/paiements";

export default function PayRows({ rows }: { rows: PayOrder[] }) {
  const { tr, fcfa, fmtDate } = getTr();
  return (
    <ul className="divide-y text-sm">{rows.map((o) => (
      <li key={o.id}><Link href={`/wallet/paiement/${o.id}`} className="flex flex-wrap justify-between gap-2 py-3">
        <span className="min-w-0"><b>{o.kind === "recharge" ? tr("Recharge", "Top-up") : tr("Retrait", "Withdrawal")} {OPERATORS[o.operator]}</b><span className="block text-navy/70"><bdi>{fmtDate(o.created_at)}</bdi></span></span>
        <span className="ms-auto text-end"><b className="block">{fcfa(o.amount_fcfa)}</b><span className={`font-semibold ${payTone(o.status)}`}>{tr(...PAY_STATUS[o.status])}</span></span>
      </Link></li>))}</ul>
  );
}
