import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import PrintButton from "@/components/PrintButton";
import type { Account } from "@/lib/corp";
import { corpRows } from "@/lib/corpRows";
import { monthRange } from "@/lib/csv";
import { num } from "@/lib/fret";
import { sum } from "@/lib/pilotage";
import { fcfa } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Relevé entreprise — Transvia Africa" };

export default async function StatementPage({ searchParams }: { searchParams: { c?: string; mois?: string } }) {
  const { tr, fmtDate } = getTr();
  const range = monthRange(searchParams.mois ?? "");
  const [accounts, rows] = await Promise.all([createClient().rpc("corp_accounts").then((r) => (r.data ?? []) as Account[]), range ? corpRows(searchParams.c ?? "", range.from, range.to) : null]);
  const company = accounts.find((a) => a.id === searchParams.c);
  if (!rows || !company) redirect(`/entreprise?error=${encodeURIComponent("Relevé indisponible, réessayez")}`);
  const cells = "py-1 pl-3 text-right tabular-nums";
  return (
    <div className="space-y-4 text-sm">
      <div className="flex flex-wrap items-center justify-between gap-2 print:hidden"><Link href="/entreprise" className="font-semibold underline">{tr("← Compte entreprise", "← Company account")}</Link><PrintButton label={tr("Imprimer ou enregistrer en PDF", "Print or save as PDF")} /></div>
      <section className="space-y-3 rounded-xl bg-white p-5 shadow-sm print:p-0 print:shadow-none">
        <h1 className="text-xl font-extrabold">{tr("Relevé des dépenses —", "Spending statement:")} {company.name}</h1>
        <p>{tr("Mois :", "Month:")} {searchParams.mois!.split("-").reverse().join("/")}{company.rccm ? ` · RCCM ${company.rccm}` : ""}{company.my_role === "collaborateur" ? tr(" · vos dépenses seulement", " · your spending only") : ""}</p>
        <div className="overflow-x-auto">
          <table className="w-full min-w-[600px]">
            <thead className="text-xs text-navy/70"><tr>{["Date", tr("Collaborateur", "Staff member"), tr("Achat", "Purchase")].map((h) => <th key={h} scope="col" className="py-1 text-left">{h}</th>)}{[tr("Payé", "Paid"), tr("Remboursé", "Refunded"), tr("Coût", "Cost")].map((h) => <th key={h} scope="col" className={cells}>{h}</th>)}</tr></thead>
            <tbody>
              {rows.map((r, i) => <tr key={i} className="break-inside-avoid border-t align-top"><td className="py-1 pr-2">{fmtDate(r.paid_at)}</td><td className="py-1 pr-2">{r.who}</td><td className="py-1">{r.label}{r.reason ? <><br /><span className="text-navy/60">{r.reason}</span></> : ""}</td><td className={cells}>{num(r.paid_fcfa)}</td><td className={cells}>{num(r.returned_fcfa)}</td><td className={cells}>{num(r.cost_fcfa)}</td></tr>)}
              {rows.length === 0 && <tr><td colSpan={6} className="border-t py-2 text-navy/60">{tr("Aucune dépense ce mois-ci.", "No spending this month.")}</td></tr>}
            </tbody>
            <tfoot><tr className="border-t-2 font-bold"><th scope="row" colSpan={3} className="py-1 text-left">Total, {rows.length} {tr("achat(s)", "purchase(s)")}</th><td className={cells}>{num(sum(rows, (r) => r.paid_fcfa))}</td><td className={cells}>{num(sum(rows, (r) => r.returned_fcfa))}</td><td className={cells}>{fcfa(sum(rows, (r) => r.cost_fcfa))}</td></tr></tfoot>
          </table>
        </div>
        <p className="text-xs text-navy/60">{tr("Montants en FCFA. Ce relevé n'est pas une facture. Version de test : aucun paiement réel.", "Amounts in FCFA. This statement is not an invoice. Test version: no real payment.")}</p>
      </section>
    </div>
  );
}
