import type { Metadata } from "next";
import Link from "next/link";
import PayForm from "@/components/PayForm";
import PayRows from "@/components/PayRows";
import PinField from "@/components/PinField";
import { getTr } from "@/lib/langue";
import type { PayOrder } from "@/lib/paiements";
import { DONNEES_ESSAI } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { withdraw } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Retirer — Transvia Africa" };

export default async function WithdrawPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fcfa } = getTr();
  const supabase = createClient();
  const { data: { user } } = await supabase.auth.getUser();
  const [{ data: wallet }, { data: profile }, { data: mode }, { data: mine }, guide] = await Promise.all([
    supabase.from("wallets").select("balance_fcfa").eq("profile_id", user!.id).maybeSingle(), supabase.from("profiles").select("phone, id_verified").eq("id", user!.id).maybeSingle(), supabase.rpc("pay_mode"), supabase.rpc("pay_mine"), DONNEES_ESSAI ? supabase.rpc("guide_mine") : { data: null },
  ]);
  const verified = Boolean(profile?.id_verified) || (DONNEES_ESSAI && (guide.data as { identity?: string } | null)?.identity === "essai");
  const rows = ((mine ?? []) as PayOrder[]).filter((o) => o.kind === "retrait");
  return (
    <div className="mx-auto max-w-2xl space-y-5">
      <Link href="/wallet" className="text-sm font-semibold underline">← {tr("Mon Wallet", "My Wallet")}</Link>
      <h1 className="text-2xl font-extrabold">{tr("Retirer de l'argent", "Withdraw money")}</h1>
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
        <p>{tr("Solde", "Balance")} : <b>{fcfa(wallet?.balance_fcfa)}</b></p>
        {mode === "ferme" ? <p className="font-semibold">{tr("Les recharges et retraits sont fermés pour le moment", "Top-ups and withdrawals are closed for now")}.</p>
          : !verified ? <p className="text-sm">{tr("Faites vérifier votre identité avant de retirer de l'argent", "Get your identity verified before withdrawing money")}. <Link href="/compte" className="font-semibold underline">{tr("Vérifier mon identité", "Verify my identity")}</Link>{DONNEES_ESSAI && <> · <Link href="/essai" className="font-semibold underline">{tr("Guide du testeur", "Tester's guide")}</Link></>}</p>
            : <PayForm action={withdraw} min={1000} phone={profile?.phone ?? null} submit={tr("Retirer", "Withdraw")}><PinField /></PayForm>}
        {mode !== "reel" && <p className="rounded bg-amber/20 p-3 text-sm font-semibold">{tr("Essai : cet argent est fictif, rien n'arrive sur votre téléphone. Un numéro qui finit par 0000 joue un retrait refusé.", "Test: this money is fictitious, nothing reaches your phone. A number ending in 0000 plays a refused withdrawal.")}</p>}
        <p className="text-sm text-navy/70">{tr("De 1 000 à 500 000 FCFA par retrait, un million par jour au plus. Au-dessus de 200 000 FCFA, l'équipe Transvia valide d'abord.", "From 1,000 to 500,000 FCFA per withdrawal, one million per day at most. Above 200,000 FCFA, the Transvia team approves first.")}</p>
      </section>
      {rows.length > 0 && <section className="rounded-xl bg-white p-4 shadow-sm"><h2 className="font-bold">{tr("Mes retraits", "My withdrawals")}</h2><PayRows rows={rows} /></section>}
    </div>
  );
}
