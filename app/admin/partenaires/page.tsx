import type { Metadata } from "next";
import Link from "next/link";
import { headers } from "next/headers";
import AdminNav from "@/components/AdminNav";
import { JOBS, jobOf, nextStep, stepLabel, type StepRow } from "@/lib/partenaires";
import { waLink } from "@/lib/phone";
import { DONNEES_ESSAI, ROLE_LABELS, fmtDate } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Partenaires — Transvia Africa" };
type Row = { profile_id: string; full_name: string; phone: string | null; email: string; city: string | null; role: string; since: string; steps: StepRow[]; reminded_at: string | null };

export default async function PartnersPage() {
  const { data, error } = await createClient().rpc("partner_board");
  const rows = ((data ?? []) as Row[]).filter((r) => jobOf(r.role)).map((r) => ({ ...r, job: jobOf(r.role)!, next: nextStep(r.steps) }));
  const ours = rows.filter((r) => r.steps.some((s) => s.state === "attente")), theirs = rows.filter((r) => !ours.includes(r));
  const site = `https://${headers().get("host")}`;
  const invite = (role: string) => `Bonjour, rejoignez Transvia comme ${ROLE_LABELS[role].toLowerCase()}. L'inscription est gratuite et les étapes sont expliquées ici : ${site}/partenaire/${role}`;
  const card = (r: (typeof rows)[number]) => (
    <div key={r.profile_id + r.role} className="space-y-1 border-t pt-3">
      <p className="flex flex-wrap justify-between gap-2"><b>{r.full_name || r.email}</b><span>{ROLE_LABELS[r.role]} · {r.steps.filter((s) => s.state === "fait").length}/{r.steps.length}</span></p>
      <p className="text-navy/70">{[r.city, r.email].filter(Boolean).join(" · ")} · depuis le {fmtDate(r.since)}{r.reminded_at ? ` · dernier rappel le ${fmtDate(r.reminded_at)}` : ""}</p>
      {r.next && <p>{r.next.state === "attente" ? "À vérifier par vous" : r.next.state === "refuse" ? "À corriger par la personne" : "La personne doit"} : <b>{stepLabel(r.job, r.next.step)[0]}</b>{r.next.note ? ` (${r.next.note})` : ""}</p>}
      <p className="flex flex-wrap items-center gap-4 font-semibold">
        <Link href={`/admin/dossier/${r.profile_id}`} className="rounded bg-navy px-3 py-2 font-bold text-white">Ouvrir la fiche</Link>
        {r.phone && <><a href={`tel:${r.phone}`} className="underline">Appeler {r.phone}</a><a href={waLink(r.phone.replace(/[ .-]/g, ""), `Bonjour ${r.full_name.split(" ")[0]}, votre inscription Transvia (${ROLE_LABELS[r.role]}) est presque finie.${r.next && r.next.state !== "attente" ? ` Il reste : ${stepLabel(r.job, r.next.step)[0].toLowerCase()}.` : ""} Reprenez ici : ${site}/partenaire/${r.role}`)} target="_blank" rel="noreferrer" className="underline">WhatsApp</a></>}
      </p>
    </div>
  );
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/partenaires" error={error?.message} />
      <h1 className="text-2xl font-extrabold">Partenaires en cours d&apos;inscription</h1>
      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm"><h2 className="text-base font-bold">À vérifier par l&apos;équipe ({ours.length})</h2>{ours.length === 0 && <p>Rien à vérifier.</p>}{ours.map(card)}</section>
      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm"><h2 className="text-base font-bold">Personnes à aider ({theirs.length})</h2><p className="text-navy/70">Elles ont commencé et n&apos;ont pas fini. Le site leur envoie deux rappels au plus.</p>{theirs.length === 0 && <p>Personne pour le moment.</p>}{theirs.map(card)}</section>
      <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">Inviter un partenaire</h2>
        <p className="text-navy/70">Le lien ouvre la page du métier, avec les pièces à préparer. WhatsApp vous laisse choisir la personne avant l&apos;envoi.</p>
        {DONNEES_ESSAI && <div className="space-y-2 rounded bg-amber/20 p-3"><p className="font-bold">Montrer son futur espace à une compagnie d&apos;autocar</p><p>Elle crée un compte et ouvre un espace déjà rempli : départs, voyageurs, colis et avis fictifs. Aucun papier.</p><p className="flex flex-wrap items-center gap-3"><a href={`https://wa.me/?text=${encodeURIComponent(`Bonjour, voici votre futur espace compagnie sur Transvia, avec des départs et des voyageurs fictifs. Créez un compte, puis touchez « Essayer ce métier » : ${site}/essai?metier=compagnie`)}`} target="_blank" rel="noreferrer" className="rounded bg-green-700 px-3 py-2 font-bold text-white">WhatsApp</a><span className="select-all break-all">{site}/essai?metier=compagnie</span></p></div>}
        {JOBS.map((j) => <p key={j.role} className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1 border-t py-2"><b>{ROLE_LABELS[j.role]}</b><span className="flex flex-wrap items-center gap-3"><a href={`https://wa.me/?text=${encodeURIComponent(invite(j.role))}`} target="_blank" rel="noreferrer" className="rounded bg-green-700 px-3 py-2 font-bold text-white">WhatsApp</a><span className="select-all break-all">{site}/partenaire/{j.role}</span></span></p>)}
      </section>
    </div>
  );
}
