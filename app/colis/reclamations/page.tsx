import type { Metadata } from "next";
import Link from "next/link";
import { CLAIM_PARTIES } from "@/lib/colis";
import { getTr } from "@/lib/langue";
import { COLIS_CLAIM_LABELS } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { replyClaim } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Réclamations sur mes colis — Transvia Africa" };
type Row = { id: string; ref: string; route: string; kind: string; description: string; status: string; created_at: string; party: string; my_reply: string | null; replied_at: string | null; decision_note: string | null; at_fault: boolean; charged_fcfa: number };

// Pour la compagnie, le coursier ou le point relais qui a eu le colis entre les mains.
export default async function ClaimsPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fcfa } = getTr();
  const rows = ((await createClient().rpc("colis_claims_for_me")).data ?? []) as Row[];
  return (
    <div className="space-y-4">
      <Link href="/colis" className="text-sm font-semibold underline">{tr("← Retour", "← Back")}</Link>
      <h1 className="text-2xl font-extrabold">{tr("Réclamations sur mes colis", "Claims about my parcels")}</h1>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <p className="text-sm text-navy/70">{tr("Vous avez eu ces colis entre les mains. Donnez votre version : l'équipe Transvia la lit avant de décider qui est responsable, et le client la lit aussi.", "You handled these parcels. Give your side: the Transvia team reads it before deciding who is responsible, and the customer reads it too.")}</p>
      {rows.length === 0 && <p className="text-sm">{tr("Aucune réclamation.", "No claim.")}</p>}
      {rows.map((r) => (
        <section key={r.id + r.party} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <p className="text-base font-bold">{r.ref} · {tx(COLIS_CLAIM_LABELS[r.kind])}</p>
          <p className="text-navy/70">{r.route} · {fmtDate(r.created_at)} · {tx(CLAIM_PARTIES[r.party])}</p>
          <p className="rounded bg-sand p-2">{r.description}</p>
          {r.status === "ouverte" ? (
            <form action={replyClaim} className="space-y-2">
              <input type="hidden" name="claim" value={r.id} />
              <textarea name="body" required minLength={5} maxLength={500} rows={3} defaultValue={r.my_reply ?? ""} aria-label={tr("Votre version", "Your side")} placeholder={tr("État du colis quand vous l'avez reçu, puis remis", "Condition of the parcel when you received it, then handed it over")} className="w-full rounded border px-3 py-2" />
              <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{r.my_reply ? tr("Modifier ma réponse", "Change my reply") : tr("Envoyer", "Send")}</button>
            </form>
          ) : (
            <>
              {r.my_reply && <p>{tr("Votre version", "Your side")} : {r.my_reply}</p>}
              <p className={`font-semibold ${r.at_fault ? "text-red-700" : "text-green-700"}`}>{r.at_fault ? tr("Vous êtes jugé responsable.", "You were found responsible.") : tr("Vous n'êtes pas responsable.", "You are not responsible.")}{r.charged_fcfa > 0 ? ` ${fcfa(r.charged_fcfa)} ${tr("repris sur votre Wallet.", "taken back from your Wallet.")}` : ""}</p>
              {r.decision_note && <p>{r.decision_note}</p>}
            </>
          )}
        </section>
      ))}
    </div>
  );
}
