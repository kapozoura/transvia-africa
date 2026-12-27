import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import PrintButton from "@/components/PrintButton";
import { createClient } from "@/lib/supabase/server";
import { WALLET_KINDS } from "@/lib/roles";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Reçu — Transvia Africa" };

export default async function RecuPage({ params }: { params: { id: string } }) {
  const { note, tr, tx, fmtDate, fcfa } = getTr();
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!/^\d{1,18}$/.test(params.id)) notFound();
  const [{ data: e }, { data: me }] = await Promise.all([
    supabase.from("wallet_entries").select("id, amount_fcfa, kind, label, balance_after, created_at").eq("profile_id", user!.id).eq("id", params.id).maybeSingle(),
    supabase.from("profiles").select("full_name").eq("id", user!.id).maybeSingle(),
  ]);
  if (!e) notFound();
  return (
    <div className="mx-auto max-w-xl space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2 print:hidden"><Link href="/wallet" className="text-sm font-semibold underline">{tr("Mon Wallet", "My Wallet")}</Link><PrintButton label={tr("Imprimer ou enregistrer en PDF", "Print or save as PDF")} /></div>
      <section className="space-y-3 rounded-xl bg-white p-6 shadow-sm">
        <p className="font-extrabold">TRANSVIA AFRICA</p>
        <h1 className="text-2xl font-extrabold">{tr("Reçu n°", "Receipt no.")} {e.id}</h1>
        <dl className="divide-y text-sm">
          {[["Date", `${fmtDate(e.created_at)} ${tr("(heure d'Abidjan)", "(Abidjan time)")}`], [tr("Titulaire du Wallet", "Wallet holder"), me?.full_name || "—"], [tr("Opération", "Operation"), tx(WALLET_KINDS[e.kind]) ?? e.kind], [tr("Détail", "Details"), note(e.label)], [tr("Montant", "Amount"), fcfa(e.amount_fcfa)], [tr("Solde après l'opération", "Balance after"), fcfa(e.balance_after)]].map(([k, v]) => (
            <div key={k} className="flex justify-between gap-4 py-2"><dt className="text-navy/60">{k}</dt><dd className="text-end font-semibold">{v}</dd></div>
          ))}
        </dl>
        <p className="text-xs text-navy/60">{tr("Version de test : aucun paiement réel. Ce reçu n'est pas une facture fiscale.", "Test version: no real payment. This receipt is not a tax invoice.")}</p>
      </section>
    </div>
  );
}
