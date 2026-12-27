import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import { sendReport } from "@/app/securite/actions";
import { createClient } from "@/lib/supabase/server";
import { INCIDENT_KINDS, INCIDENT_STATUS } from "@/lib/roles";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Signalements — Transvia Africa" };

export default async function SignalementsPage({ searchParams }: { searchParams: { service?: string; id?: string; ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fcfa } = getTr();
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const { data } = await supabase.from("sec_incidents").select("id, ref, object_id, trip_label, kind, description, status, refund_fcfa, decision_note, created_at").eq("reporter_id", user!.id).order("created_at", { ascending: false }).limit(30);
  const list = data ?? [];
  const { service, id } = searchParams;
  const already = list.some((i) => i.object_id === id);
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2"><h1 className="text-2xl font-extrabold">{tr("Signalements", "Reports")}</h1><Link href="/securite" className="text-sm font-semibold underline">{tr("Sécurité", "Safety")}</Link></div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {id && service && !already && (
        <form action={sendReport} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
          <h2 className="font-bold">{tr("Signaler un problème sur ce trajet", "Report a problem on this trip")}</h2>
          <p className="text-sm text-navy/70">{tr("En cas de danger immédiat, utilisez plutôt la page", "In immediate danger, use this page instead:")} <Link href="/securite" className="underline">{tr("Sécurité", "Safety")}</Link>{tr(". L'autre personne n'est pas prévenue de votre signalement, seulement de la décision s'il est confirmé.", ". The other person is not told about your report, only about the decision if it is confirmed.")}</p>
          <input type="hidden" name="service" value={service} /><input type="hidden" name="object" value={id} />
          <label className="block text-sm font-semibold">{tr("Motif", "Reason")}
            <select name="kind" className="mt-1 block w-full rounded border px-3 py-2 font-normal">{Object.entries(INCIDENT_KINDS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
          </label>
          <label className="block text-sm font-semibold">{tr("Que s'est-il passé ?", "What happened?")}
            <textarea name="description" required minLength={10} maxLength={1000} rows={4} className="mt-1 block w-full rounded border px-3 py-2 font-normal" />
          </label>
          <button className="rounded bg-red-600 px-4 py-2 font-bold text-white" type="submit">{tr("Envoyer le signalement", "Send the report")}</button>
        </form>
      )}
      {list.length === 0 && !id && <p className="rounded-xl bg-white p-4 text-sm shadow-sm">{tr("Aucun signalement. Pour en faire un, ouvrez le trajet concerné dans", "No report. To make one, open the trip concerned in")} <Link href="/covoiturage/reservations" className="underline">{tr("vos covoiturages", "your carpools")}</Link> {tr("ou", "or")} <Link href="/vtc" className="underline">{tr("vos courses VTC", "your VTC rides")}</Link>.</p>}
      {list.map((i) => (
        <section key={i.id} className="space-y-1 rounded-xl bg-white p-4 text-sm shadow-sm">
          <div className="flex flex-wrap justify-between gap-2"><p className="font-bold">{i.trip_label}</p><p className="font-semibold">{tx(INCIDENT_STATUS[i.status])}</p></div>
          <p className="text-navy/60">{tx(INCIDENT_KINDS[i.kind])} · {i.ref} · {fmtDate(i.created_at)}</p>
          <p className="whitespace-pre-wrap break-words">{i.description}</p>
          {i.decision_note && <p className="rounded bg-sand p-2"><b>{tr("Réponse de Transvia :", "Transvia's reply:")}</b> {i.decision_note}{i.refund_fcfa > 0 ? ` ${tr("Remboursé :", "Refunded:")} ${fcfa(i.refund_fcfa)}.` : ""}</p>}
        </section>
      ))}
    </div>
  );
}
