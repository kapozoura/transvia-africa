import { LOCALES } from "@/lib/langs";
import { getTr } from "@/lib/langue";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import PayForm from "@/components/PayForm";
import PayRows from "@/components/PayRows";
import type { PayOrder } from "@/lib/paiements";
import { startTopUp } from "./actions";

export const dynamic = "force-dynamic";

export default async function WalletPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { lang, note, tr, tx, fcfa } = getTr();
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data: profile }, { data: mode }, { data: mine }] = await Promise.all([supabase.from("profiles").select("phone, id_verified").eq("id", user!.id).maybeSingle(), supabase.rpc("pay_mode"), supabase.rpc("pay_mine")]);
  const rows = (mine ?? []) as PayOrder[];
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
      </section>
      <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
        <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="font-bold">{tr("Recharger", "Top up")}</h2><Link href="/wallet/retrait" className="rounded border border-navy px-4 py-2 text-sm font-bold">{tr("Retirer de l'argent", "Withdraw money")}</Link></div>
        {mode === "ferme" ? <p className="text-sm font-semibold">{tr("Les recharges et retraits sont fermés pour le moment", "Top-ups and withdrawals are closed for now")}.</p>
          : <PayForm action={startTopUp} min={500} amount={5000} phone={profile?.phone ?? null} submit={tr("Recharger", "Top up")} />}
        {mode !== "reel" && <p className="rounded bg-amber/20 p-3 text-sm font-semibold">{tr("Essai : un faux opérateur répond à la place du vrai. Aucun argent réel n'est pris.", "Test: a fake operator answers instead of the real one. No real money is taken.")}</p>}
        {!profile?.id_verified && <p className="text-sm text-navy/70">{tr("200 000 FCFA par mois au plus tant que votre identité n'est pas vérifiée.", "200,000 FCFA per month at most until your identity is verified.")} <Link href="/compte" className="font-semibold underline">{tr("Vérifier mon identité", "Verify my identity")}</Link></p>}
        {rows.length > 0 && <div><h3 className="text-sm font-bold">{tr("Dernières recharges et retraits", "Latest top-ups and withdrawals")}</h3><PayRows rows={rows.slice(0, 5)} /></div>}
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
