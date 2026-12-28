import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import DocumentUpload from "@/components/DocumentUpload";
import NotificationPermission from "@/components/NotificationPermission";
import { DOC_COLUMNS, ID_BACK, ID_FRONT, findDoc, type Doc } from "@/lib/documents";
import { getTr } from "@/lib/langue";
import { isDone, jobOf, nextStep, stepLabel, type StepRow } from "@/lib/partenaires";
import { DONNEES_ESSAI, ROLE_LABELS } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { askRole, sendIdentity, startJob, stopJob } from "../actions";

const TRY = ["compagnie", "chauffeur_vtc", "coursier", "loueur", "chauffeur_fret", "conducteur_covoiturage"];   // métiers qui ont un espace d'essai
export const dynamic = "force-dynamic";
export function generateMetadata({ params }: { params: { role: string } }): Metadata { const l = ROLE_LABELS[params.role]; return { title: `${l ?? "Devenir partenaire"} — Transvia Africa` }; }
const MARK: Record<string, [string, string]> = { fait: ["✓", "bg-green-700 text-white"], attente: ["…", "bg-amber text-navy"], refuse: ["!", "bg-red-600 text-white"], a_faire: ["", "bg-navy text-white"], plus_tard: ["", "bg-navy/10 text-navy"] };

export default async function JobPage({ params, searchParams }: { params: { role: string }; searchParams: { ok?: string; error?: string } }) {
  const job = jobOf(params.role);
  if (!job) notFound();
  const { tr, tx } = getTr();
  const supabase = createClient();
  const { data: { user } } = await supabase.auth.getUser();
  const [{ data: catalog }, { data: mine }, { data: rows }] = await Promise.all([
    supabase.from("role_catalog").select("required_docs").eq("role", job.role).maybeSingle(),
    user ? supabase.rpc("partner_mine") : { data: [] },
    user ? supabase.from("documents").select(DOC_COLUMNS).eq("owner_id", user.id).is("replaced_at", null) : { data: [] },
  ]);
  const papers = ((catalog as { required_docs: string[] } | null)?.required_docs ?? []);
  const me = ((mine ?? []) as { role: string; started: boolean; steps: StepRow[] }[]).find((m) => m.role === job.role);
  const docs = (rows ?? []) as Doc[];
  const name = tx(ROLE_LABELS[job.role]);
  const amber = "rounded bg-amber px-4 py-2 font-bold text-navy disabled:opacity-40";
  const hidden = <input type="hidden" name="role" value={job.role} />;
  const head = <><Link href="/partenaire" className="text-sm font-semibold underline">← {tr("Tous les métiers", "All lines of work")}</Link><h1 className="text-2xl font-extrabold">{name}</h1></>;

  if (!me) {
    return (
      <div className="mx-auto max-w-2xl space-y-4">
        {head}
        <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm"><p>{tr(...job.text)}</p><p className="font-semibold text-green-700">{tr(...job.earn)}</p></section>
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">{tr("À préparer", "What to prepare")}</h2>
          <ul className="list-disc space-y-1 ps-5"><li>{tr("Votre pièce d'identité : CNI, passeport ou attestation", "Your ID: national card, passport or certificate")}</li>{papers.map((p) => <li key={p}>{tx(p)}</li>)}{job.steps.vehicule && job.role !== "operateur_tp" && <li>{tr("Pour chaque véhicule : carte grise, assurance et visite technique", "For each vehicle: registration, insurance and technical inspection")}</li>}</ul>
          <p className="text-navy/70">{tr("Des photos nettes prises avec le téléphone suffisent.", "Clear photos taken with your phone are enough.")}</p>
        </section>
        {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
        {user ? <form action={startJob}>{hidden}<button className={`${amber} w-full py-3`} type="submit">{tr("Je commence", "Get started")}</button></form>
          : <div className="space-y-2"><Link href={`/auth/signup?next=/partenaire/${job.role}`} className={`${amber} block py-3 text-center`}>{tr("Créer mon compte et commencer", "Create my account and start")}</Link><p className="text-center text-sm">{tr("Déjà inscrit ?", "Already registered?")} <Link href={`/auth/login?next=/partenaire/${job.role}`} className="font-bold underline">{tr("Se connecter", "Sign in")}</Link></p></div>}
        {DONNEES_ESSAI && TRY.includes(job.role) && <Link href={`/essai?metier=${job.role}`} className="block rounded border border-navy py-3 text-center font-bold">{tr("Essayer d'abord cet espace, sans papier", "Try this space first, without paperwork")}</Link>}
        {DONNEES_ESSAI && <p className="text-xs text-navy/70">{tr("Le site est encore en test : aucun paiement n'est réel pour le moment.", "The site is still being tested: no payment is real for now.")}</p>}
      </div>
    );
  }

  const steps = me.steps, now = nextStep(steps), over = isDone(steps), ready = steps.filter((s) => s.state === "fait").length;
  const by = (k: string) => steps.find((s) => s.step === k)!;
  const front = findDoc(docs, "identite", "", ID_FRONT);
  const canAsk = by("pieces").state === "fait" && ["fait", "attente"].includes(by("identite").state);
  const body = (s: StepRow) => {
    const again = s.step === "pieces" && by("validation").state === "refuse";      // demande refusée : on doit pouvoir changer une pièce
    if ((s.state === "fait" && !again) || s.state === "plus_tard") return null;
    if (s.step === "identite") return s.state === "attente" ? <p>{tr("Pièce envoyée. Transvia la vérifie ; vous pouvez continuer.", "ID sent. Transvia is checking it; you can carry on.")}</p> : (
      <div className="space-y-2">
        <DocumentUpload subject="identite" label={ID_FRONT} doc={front} /><DocumentUpload subject="identite" label={ID_BACK} doc={findDoc(docs, "identite", "", ID_BACK)} />
        <form action={sendIdentity} className="flex flex-wrap gap-2">{hidden}
          <select name="doc_type" aria-label={tr("Type de pièce", "Type of ID")} className="max-w-full rounded border px-2 py-2"><option value="CNI">{tr("CNI", "National ID card")}</option><option value="Passeport">{tr("Passeport", "Passport")}</option><option value="Attestation d'identité">{tr("Attestation d'identité", "Identity certificate")}</option></select>
          <input name="doc_number" required minLength={5} aria-label={tr("Numéro de la pièce", "Document number")} placeholder={tr("Numéro de la pièce", "Document number")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" />
          <button disabled={!front} className={amber} type="submit">{tr("Envoyer", "Send")}</button>
        </form>
        {!front && <p className="text-navy/70">{tr("Ajoutez d'abord le recto.", "Add the front side first.")}</p>}
      </div>);
    if (s.step === "pieces") return <div>{papers.map((d) => <DocumentUpload key={d} subject="role" subjectRef={job.role} label={d} doc={findDoc(docs, "role", job.role, d)} />)}</div>;
    if (s.step === "validation") return s.state === "attente" ? <p>{tr("Demande envoyée. Vous recevrez une notification dès la réponse de Transvia.", "Request sent. You will get a notification as soon as Transvia answers.")}</p>
      : <form action={askRole} className="space-y-2">{hidden}<button disabled={!canAsk} className={amber} type="submit">{tr("Envoyer ma demande", "Send my request")}</button>{!canAsk && <p className="text-navy/70">{tr("Terminez d'abord les étapes au-dessus.", "Finish the steps above first.")}</p>}</form>;
    if (s.state === "attente") return <p>{tr("Transvia vérifie. Vous recevrez une notification.", "Transvia is checking. You will get a notification.")}</p>;
    return <div className="space-y-2">{s.step === "controle" && s.state === "a_faire" && <p>{tr("Il manque :", "Missing:")} <b>{(s.note ?? "").split(", ").map((x) => tx(x)).join(", ")}</b></p>}<Link href={job.space} className={`${amber} inline-block`}>{tr("Ouvrir mon espace", "Open my space")}</Link></div>;
  };
  return (
    <div className="mx-auto max-w-2xl space-y-4">
      {head}
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
        <p className="font-bold">{over ? tr("Tout est prêt : vous pouvez travailler avec Transvia.", "All set: you can work with Transvia.") : `${ready} ${tr("étape(s) sur", "step(s) out of")} ${steps.length}`}</p>
        <div className="h-3 overflow-hidden rounded-full bg-navy/10" aria-hidden="true"><div className="h-full rounded-full bg-green-700" style={{ width: `${Math.round((ready / steps.length) * 100)}%` }} /></div>
        {over && <Link href={job.space} className={`${amber} inline-block`}>{tr("Ouvrir mon espace", "Open my space")}</Link>}
      </section>
      {!over && <NotificationPermission compact />}
      <ol className="space-y-3">
        {steps.map((s, i) => (
          <li key={s.step} aria-current={s === now ? "step" : undefined} className={`flex gap-3 rounded-xl bg-white p-4 text-sm shadow-sm ${s === now ? "ring-2 ring-amber" : s.state === "plus_tard" ? "opacity-70" : ""}`}>
            <span aria-hidden="true" className={`flex h-8 w-8 shrink-0 items-center justify-center rounded-full font-bold ${MARK[s.state][1]}`}>{MARK[s.state][0] || i + 1}</span>
            <div className="min-w-0 flex-1 space-y-2">
              <p className="text-base font-bold">{tr(...stepLabel(job, s.step))}</p>
              <p className="font-semibold text-navy/70">{s.state === "fait" ? tr("Fait", "Done") : s.state === "attente" ? tr("Chez Transvia", "With Transvia") : s.state === "refuse" ? tr("À corriger", "To correct") : s.state === "a_faire" ? tr("À faire", "To do") : tr("Après la validation", "After approval")}</p>
              {s.state === "refuse" && s.note && <p className="font-semibold text-red-700">{tr("Motif :", "Reason:")} {s.note}</p>}
              {body(s)}
            </div>
          </li>
        ))}
      </ol>
      <div className="flex flex-wrap gap-4 text-sm font-semibold"><Link href="/aide" className="underline">{tr("Besoin d'aide ?", "Need help?")}</Link>{me.started && !over && by("validation").state !== "fait" && <form action={stopJob}>{hidden}<button className="underline" type="submit">{tr("Retirer de ma liste", "Remove from my list")}</button></form>}</div>
    </div>
  );
}
