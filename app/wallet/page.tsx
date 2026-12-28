import { LOCALES } from "@/lib/langs";
import { getTr } from "@/lib/langue";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { topUp } from "@/app/compte/actions";

export const dynamic = "force-dynamic";

export default async function WalletPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { lang, note, tr, tx, fcfa } = getTr();
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const { data: wallet } = await supabase.from("wallets").select("balance_fcfa").eq("profile_id", user!.id).maybeSingle();
  const { data: entries } = await supabase
    .from("wallet_entries")
    .select("id, amount_fcfa, kind, label, balance_after, created_at")
    .eq("profile_id", user!.id)
    .order("id", { ascending: false })
    .limit(50);

  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">{tr("Mon Wallet", "My Wallet")}</h1>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <section className="rounded-2xl bg-navy p-5 text-white">
        <p className="text-sm text-white/70">{tr("Solde", "Balance")}</p>
        <p className="text-3xl font-extrabold">{fcfa(wallet?.balance_fcfa)}</p>
        <form action={topUp} className="mt-3 flex gap-2">
          <input name="amount" aria-label={tr("Montant (FCFA)", "Amount (FCFA)")} type="number" min={1000} max={100000} step={500} defaultValue={5000} className="w-32 rounded px-2 py-1 text-navy" />
          <button className="rounded bg-amber px-3 py-1 font-bold text-navy" type="submit">{tr("Recharger (simulation)", "Top up (simulation)")}</button>
        </form>
        <p className="mt-2 text-xs text-white/80">{tr("Recharge de démonstration : aucun paiement réel (Mobile Money à venir).", "Demo top-up: no real payment (Mobile Money coming).")}</p>
      </section>
      <section className="rounded-xl bg-white p-4 shadow-sm">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h2 className="font-bold">{tr("Mouvements", "Transactions")}</h2>
          <form action="/wallet/releve" className="flex flex-wrap items-center gap-2 text-sm"><label>{tr("Relevé du mois", "Statement for")} <input name="mois" type="month" required defaultValue={new Date().toISOString().slice(0, 7)} pattern="20[0-9]{2}-[0-9]{2}" placeholder="2026-12" className="rounded border px-2 py-1" /></label><button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{tr("Télécharger", "Download")}</button></form>
        </div>
        {(entries ?? []).length === 0 && <p className="mt-2 text-sm text-navy/70">{tr("Aucun mouvement.", "No transaction yet.")}</p>}
        <ul className="mt-2 divide-y text-sm">
          {(entries ?? []).map((e) => (
            <li key={e.id} className="flex justify-between gap-3 py-2">
              <span><bdi>{note(e.label)}</bdi> <span className="text-xs text-navy/70">· <bdi>{new Date(e.created_at).toLocaleDateString(LOCALES[lang], { timeZone: "Africa/Abidjan" })}</bdi> · <Link href={`/wallet/recu/${e.id}`} className="underline">{tr("Reçu", "Receipt")}</Link></span></span>
              <span className={`whitespace-nowrap font-bold ${e.amount_fcfa < 0 ? "text-red-700" : "text-green-700"}`}>{fcfa(e.amount_fcfa)}</span>
            </li>
          ))}
        </ul>
      </section>
    </div>
  );
}
