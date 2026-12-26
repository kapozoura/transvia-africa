import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import PrintButton from "@/components/PrintButton";
import { createClient } from "@/lib/supabase/server";
import { WALLET_KINDS, fcfa, fmtDate } from "@/lib/roles";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Reçu — Transvia Africa" };

export default async function RecuPage({ params }: { params: { id: string } }) {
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
      <div className="flex flex-wrap items-center justify-between gap-2 print:hidden"><Link href="/wallet" className="text-sm font-semibold underline">Mon Wallet</Link><PrintButton label="Imprimer ou enregistrer en PDF" /></div>
      <section className="space-y-3 rounded-xl bg-white p-6 shadow-sm">
        <p className="font-extrabold">TRANSVIA AFRICA</p>
        <h1 className="text-2xl font-extrabold">Reçu n° {e.id}</h1>
        <dl className="divide-y text-sm">
          {[["Date", `${fmtDate(e.created_at)} (heure d'Abidjan)`], ["Titulaire du Wallet", me?.full_name || "—"], ["Opération", WALLET_KINDS[e.kind] ?? e.kind], ["Détail", e.label], ["Montant", fcfa(e.amount_fcfa)], ["Solde après l'opération", fcfa(e.balance_after)]].map(([k, v]) => (
            <div key={k} className="flex justify-between gap-4 py-2"><dt className="text-navy/60">{k}</dt><dd className="text-right font-semibold">{v}</dd></div>
          ))}
        </dl>
        <p className="text-xs text-navy/60">Version de test : aucun paiement réel. Ce reçu n&apos;est pas une facture fiscale.</p>
      </section>
    </div>
  );
}
