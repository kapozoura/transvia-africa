import type { Metadata } from "next";
import { notFound, redirect } from "next/navigation";
import { getTr } from "@/lib/langue";
import { OPERATORS, type PayOrder } from "@/lib/paiements";
import { createClient } from "@/lib/supabase/server";
import { fakeAnswer } from "../../../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Opérateur de test — Transvia Africa" };

// Tient la place de la page de l'opérateur pendant les essais. Volontairement sans logo ni couleurs d'un vrai opérateur, et sans code secret à saisir.
export default async function FakeOperatorPage({ params }: { params: { id: string } }) {
  if (!/^[0-9a-f-]{36}$/.test(params.id)) notFound();
  const { tr, fcfa } = getTr();
  const o = (((await createClient().rpc("pay_mine", { p_id: params.id })).data ?? []) as PayOrder[])[0];
  if (!o || o.live || o.kind !== "recharge") notFound();
  if (o.status !== "attente") redirect(`/wallet/paiement/${o.id}`);
  return (
    <div className="mx-auto max-w-md space-y-4 rounded-xl border-4 border-dashed border-navy/40 bg-white p-5">
      <p className="rounded bg-navy p-2 text-center text-sm font-bold text-white">{tr("FAUX OPÉRATEUR DE TEST", "FAKE TEST OPERATOR")}</p>
      <h1 className="text-xl font-extrabold">{tr("Accepter ce paiement ?", "Approve this payment?")}</h1>
      <p>{tr("Montant", "Amount")} : <b>{fcfa(o.amount_fcfa)}</b><br />{tr("Numéro", "Number")} : <bdi>{o.phone}</bdi></p>
      <p className="text-sm">{tr("Plus tard, cette page sera remplacée par celle de l'opérateur, ou par une demande sur le téléphone. Ici aucun argent n'est pris : ne tapez jamais votre code secret.", "Later, this page will be replaced by the operator's own, or by a prompt on the phone. No money is taken here: never type your secret code.")} ({OPERATORS[o.operator]})</p>
      <form action={fakeAnswer} className="flex flex-wrap gap-3"><input type="hidden" name="id" value={o.id} />
        <button name="answer" value="oui" className="rounded bg-green-700 px-4 py-3 font-bold text-white">{tr("J'accepte", "I approve")}</button>
        <button name="answer" value="non" className="rounded border border-navy px-4 py-3 font-bold">{tr("Je refuse", "I refuse")}</button>
      </form>
    </div>
  );
}
