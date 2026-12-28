import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import AutoRefresh from "@/components/AutoRefresh";
import { getTr } from "@/lib/langue";
import { OPERATORS, PAY_STATUS, payOpen, payTone, type PayOrder } from "@/lib/paiements";
import { createClient } from "@/lib/supabase/server";
import { cancelWithdraw } from "../../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Paiement — Transvia Africa" };

export default async function PaymentPage({ params, searchParams }: { params: { id: string }; searchParams: { ok?: string; error?: string } }) {
  if (!/^[0-9a-f-]{36}$/.test(params.id)) notFound();
  const { tr, tx, fcfa, fmtDate } = getTr();
  const supabase = createClient();
  const read = async () => (((await supabase.rpc("pay_mine", { p_id: params.id })).data ?? []) as PayOrder[])[0];
  const o = await read();
  if (!o) notFound();
  // Chaque affichage d'un paiement en cours fait reposer la question à l'opérateur, sans attendre la minute suivante.
  if (payOpen(o.status) || o.status === "expire") await supabase.rpc("pay_refresh", { p_id: o.id });
  const topUp = o.kind === "recharge";
  const say: Partial<Record<PayOrder["status"], string>> = {
    a_creer: tr("Nous ouvrons le paiement chez l'opérateur. La page se met à jour toute seule.", "We are opening the payment with the operator. This page updates by itself."),
    attente: tr("Donnez votre accord chez l'opérateur. Votre Wallet est crédité dès sa confirmation, même si vous fermez cette page.", "Give your approval with the operator. Your Wallet is credited as soon as it confirms, even if you close this page."),
    expire: tr("Vous n'avez pas donné votre accord à temps. Si vous avez payé quand même, l'argent sera ajouté tout seul.", "You did not approve in time. If you paid anyway, the money will be added by itself."),
    a_valider: tr("L'équipe Transvia vérifie les retraits au-dessus de 200 000 FCFA. L'argent est mis de côté.", "The Transvia team checks withdrawals above 200,000 FCFA. The money is set aside."),
    a_envoyer: tr("L'argent part vers votre numéro. Vous recevrez une notification.", "The money is on its way to your number. You will get a notification."), envoi: tr("L'argent part vers votre numéro. Vous recevrez une notification.", "The money is on its way to your number. You will get a notification."),
    reussi: topUp ? tr("L'argent est sur votre Wallet.", "The money is in your Wallet.") : tr("L'argent a été envoyé.", "The money has been sent."),
    echoue: topUp ? tr("Rien n'a été ajouté à votre Wallet.", "Nothing was added to your Wallet.") : tr("L'argent est de retour sur votre Wallet.", "The money is back in your Wallet."), annule: tr("L'argent est de retour sur votre Wallet.", "The money is back in your Wallet."),
    ecart: tr("La réponse de l'opérateur ne correspond pas. Notre équipe vérifie et vous écrira : ne payez pas une deuxième fois.", "The operator's answer does not match. Our team is checking and will write to you: do not pay again."),
  };
  return (
    <div className="mx-auto max-w-xl space-y-5">
      <Link href="/wallet" className="text-sm font-semibold underline">← {tr("Mon Wallet", "My Wallet")}</Link>
      <h1 className="text-2xl font-extrabold">{topUp ? tr("Recharge", "Top-up") : tr("Retrait", "Withdrawal")} {OPERATORS[o.operator]}</h1>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <section className="space-y-3 rounded-xl bg-white p-5 shadow-sm">
        <p className="text-3xl font-extrabold">{fcfa(o.amount_fcfa)}</p>
        <p role="status" className={`text-lg font-bold ${payTone(o.status)}`}>{o.status === "reussi" ? "✓ " : ""}{tr(...PAY_STATUS[o.status])}</p>
        <p>{say[o.status]}</p>
        {o.reason && (o.status === "echoue" || o.status === "annule") && <p className="font-semibold">{tr("Motif :", "Reason:")} {tx(o.reason)}</p>}
        {o.status === "attente" && o.url && <a href={o.url} className="block rounded bg-amber px-4 py-3 text-center font-bold text-navy">{tr("Payer avec", "Pay with")} {OPERATORS[o.operator]}</a>}
        {o.status === "a_valider" && <form action={cancelWithdraw}><input type="hidden" name="id" value={o.id} /><button className="rounded border border-navy px-4 py-2 font-bold" type="submit">{tr("Annuler ce retrait", "Cancel this withdrawal")}</button></form>}
        {(o.status === "echoue" || o.status === "expire") && <Link href={topUp ? "/wallet" : "/wallet/retrait"} className="block rounded bg-amber px-4 py-3 text-center font-bold text-navy">{tr("Recommencer", "Start again")}</Link>}
        <p className="border-t pt-3 text-sm text-navy/70"><bdi>{o.ref}</bdi> · <bdi>{o.phone}</bdi> · <bdi>{fmtDate(o.created_at)}</bdi></p>
        {!o.live && <p className="text-sm font-semibold">{tr("Essai : aucun argent réel.", "Test: no real money.")}</p>}
      </section>
      {(o.status === "ecart" || o.status === "echoue") && <Link href="/aide" className="text-sm font-semibold underline">{tr("Un problème ? Écrire à l'équipe", "A problem? Write to the team")}</Link>}
      {payOpen(o.status) && <AutoRefresh seconds={5} />}
    </div>
  );
}
