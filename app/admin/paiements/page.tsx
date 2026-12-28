import type { Metadata } from "next";
import AdminNav from "@/components/AdminNav";
import AutoRefresh from "@/components/AutoRefresh";
import { num } from "@/lib/fret";
import { OPERATORS, PAY_STATUS, payTone, type PayStatus } from "@/lib/paiements";
import { fcfa, fmtDate } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { decidePayment, setPayMode } from "../equipe-actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Paiements — Transvia Africa" };
type Row = { id: string; ref: string; kind: "recharge" | "retrait"; operator: string; amount_fcfa: number; got_fcfa: number | null; fee_fcfa: number; phone: string; live: boolean; status: PayStatus; reason: string | null; refunded: boolean; provider_ref: string | null; created_at: string; who: string; email: string; mine: boolean; urgent: boolean };
type Board = { mode: "ferme" | "essai" | "reel"; rows: Row[]; totals: { operator: string; kind: string; live: boolean; n: number; amount: number; fee: number }[] };

function Decide({ r }: { r: Row }) {
  if (r.status !== "a_valider" && r.status !== "ecart") return <p>L&apos;opérateur n&apos;a pas répondu depuis plus d&apos;une heure. Le site continue de demander ; regardez dans votre espace chez l&apos;opérateur avec la référence {r.ref}.</p>;
  if (r.mine) return <p className="text-navy/70">C&apos;est votre propre paiement : une autre personne de la Finance doit décider.{r.status === "a_valider" ? " Vous pouvez l'annuler depuis votre Wallet." : ""}</p>;
  const [yes, no] = r.status === "a_valider" ? ["Valider l'envoi", "Refuser et rendre l'argent"] : r.kind === "recharge" ? [`Créditer ${fcfa(r.got_fcfa ?? 0)}`, "Ne rien créditer"] : r.refunded ? ["L'argent est parti : le reprendre", "Il n'est pas parti : ne rien faire"] : ["L'argent est bien parti", "Il n'est pas parti : le rendre"];
  return (
    <form action={decidePayment} className="flex flex-wrap gap-2"><input type="hidden" name="id" value={r.id} />
      <input name="note" maxLength={200} aria-label={`Explication pour ${r.ref}`} placeholder={r.status === "ecart" ? "Ce que dit l'opérateur (obligatoire)" : "Motif, obligatoire pour refuser"} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" />
      <button name="answer" value="oui" className="rounded bg-green-700 px-3 py-2 font-bold text-white">{yes}</button><button name="answer" value="non" className="rounded border border-navy px-3 py-2 font-bold">{no}</button></form>
  );
}

export default async function PaymentsPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const [{ data, error }, { data: role }] = await Promise.all([supabase.rpc("pay_board"), supabase.rpc("pil_role")]);
  const b = data as Board | null;
  const card = "space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm";
  const line = (r: Row) => (
    <li key={r.id} className="space-y-2 border-t py-3">
      <p className="flex flex-wrap justify-between gap-2"><span className="min-w-0 break-words"><b>{r.kind === "recharge" ? "Recharge" : "Retrait"} {OPERATORS[r.operator]}</b> · {r.who || r.email}<span className="block text-navy/70">{r.ref} · {r.phone} · {fmtDate(r.created_at)}{r.live ? "" : " · essai"}</span></span><span className="text-right"><b className="block">{fcfa(r.amount_fcfa)}</b><span className={`font-semibold ${payTone(r.status)}`}>{PAY_STATUS[r.status][0]}</span></span></p>
      {r.reason && <p>{r.reason}</p>}
      {r.urgent && <Decide r={r} />}
    </li>
  );
  const urgent = b?.rows.filter((r) => r.urgent) ?? [], rest = b?.rows.filter((r) => !r.urgent) ?? [];
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/paiements" ok={searchParams.ok} error={searchParams.error ?? error?.message} />
      <h1 className="text-2xl font-extrabold">Paiements</h1>
      {b && (
        <>
          <section className={card}>
            <h2 className="text-base font-bold">{b.mode === "essai" ? "Mode essai : argent fictif" : b.mode === "ferme" ? "Recharges et retraits fermés" : "Vrais paiements ouverts"}</h2>
            <p>{b.mode === "essai" ? "Un faux opérateur répond à la place de Wave, Orange Money et MTN. Le passage aux vrais paiements se fera avec Claude, quand votre compte marchand sera ouvert et les données d'essai effacées." : b.mode === "ferme" ? "Personne ne peut recharger ni retirer. Les achats avec le Wallet continuent, et ce qui est déjà parti est suivi jusqu'au bout." : "L'argent est réel."}</p>
            {role === "fondateur" && b.mode !== "reel" && <form action={setPayMode}><button name="mode" value={b.mode === "ferme" ? "essai" : "ferme"} className="rounded border border-navy px-4 py-2 font-bold">{b.mode === "ferme" ? "Rouvrir en essai" : "Fermer les recharges et retraits"}</button></form>}
          </section>
          <section className={card}><h2 className="text-base font-bold">À décider ou à regarder ({urgent.length})</h2>{urgent.length === 0 ? <p>Rien à faire.</p> : <ul>{urgent.map(line)}</ul>}</section>
          <section className={card}><h2 className="text-base font-bold">Réussis depuis 30 jours</h2>
            {b.totals.length === 0 ? <p>Aucun paiement.</p> : <div className="overflow-x-auto"><table className="w-full text-right tabular-nums"><thead className="text-xs text-navy/70"><tr><th scope="col" className="py-1 text-left">Opérateur</th><th scope="col">Nombre</th><th scope="col">Montant</th><th scope="col">Frais</th></tr></thead>
              <tbody>{b.totals.map((t) => <tr key={t.operator + t.kind + t.live} className="border-t"><th scope="row" className="py-1 text-left font-semibold">{OPERATORS[t.operator]}, {t.kind}s{t.live ? "" : " (essai)"}</th><td>{num(t.n)}</td><td>{fcfa(t.amount)}</td><td>{fcfa(t.fee)}</td></tr>)}</tbody></table></div>}
            <p className="text-navy/70">Les frais de l&apos;opérateur sont payés par Transvia et retirés de son résultat. Le faux opérateur prend 1 % ; le vrai taux sera celui de votre contrat.</p></section>
          <section className={card}><h2 className="text-base font-bold">Les derniers ({rest.length})</h2>{rest.length === 0 ? <p>Aucun paiement.</p> : <ul>{rest.map(line)}</ul>}</section>
          <AutoRefresh seconds={30} />
        </>
      )}
    </div>
  );
}
