import type { Metadata } from "next";
import Link from "next/link";
import { headers } from "next/headers";
import { notFound } from "next/navigation";
import AdminNav from "@/components/AdminNav";
import DocView from "@/components/DocView";
import { ID_BACK, ID_FRONT, VEHICLE_DOCS } from "@/lib/documents";
import { jobOf, nextStep, stepLabel, type StepRow } from "@/lib/partenaires";
import { waLink } from "@/lib/phone";
import { SERVICE_LABELS } from "@/lib/pilotage";
import { ROLE_LABELS, ROLE_STATUS, fmtDate, fmtDay } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { acceptAll, acceptDoc, addNote, decideIdentity, decideRole, decideVehicle, refuseDoc } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Fiche partenaire — Transvia Africa" };
type Paper = { id: string; subject: string; ref: string; label: string; mime: string; at: string; expires_on: string | null; review: string; reason: string | null; seen_at: string | null; late: boolean | null };
type File = {
  id: string; name: string; phone: string | null; email: string; city: string | null; status: string; blocked_reason: string | null; since: string; verified: boolean; staff: boolean; mine: boolean; reports: number; tickets: number;
  identity: { type: string; number: string; status: string; reason: string | null; at: string } | null;
  roles: { role: string; status: string | null; reason: string | null; at: string | null; required: string[]; steps: StepRow[] }[];
  docs: Paper[]; vehicles: { id: string; kind: string; plate: string; what: string; ok: boolean; state: string | null; reason: string | null; missing: string[] | null }[];
  spaces: string[]; alerts: { kind: string; other_id: string; other_name: string; blocked: boolean; what: string }[]; history: { action: string; detail: string | null; created_at: string; who: string | null }[];
};
const ALERTS: Record<string, string> = { piece: "Même pièce d'identité que", telephone: "Même téléphone que", plaque: "Même plaque que" };
const GREEN = "rounded bg-green-700 px-4 py-2 font-bold text-white", RED = "rounded bg-red-600 px-4 py-2 font-bold text-white";

export default async function FilePage({ params, searchParams }: { params: { id: string }; searchParams: { ok?: string; error?: string } }) {
  if (!/^[0-9a-f-]{36}$/.test(params.id)) notFound();
  const { data, error } = await createClient().rpc("dossier", { p_id: params.id });
  if (error?.message.includes("introuvable")) notFound();
  const d = data as File | null;
  if (!d) return <AdminNav current="/admin/partenaires" error={error?.message} />;
  const who = <input type="hidden" name="profile" value={d.id} />;
  const why = (label: string) => <input name="reason" maxLength={300} aria-label={label} placeholder="Motif (obligatoire pour refuser)" className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" />;
  const card = "space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm";
  const find = (subject: string, ref: string, label: string) => d.docs.find((x) => x.subject === subject && x.ref === ref && x.label === label);
  const paper = (subject: string, ref: string, label: string, optional = false) => {
    const p = find(subject, ref, label);
    if (!p) return optional ? null : <li key={label} className="border-t py-2"><b>{label}</b> · <span className="font-semibold text-red-700">pas encore envoyée</span></li>;
    const locked = p.review === "refuse" || (subject === "identite" && d.identity?.status === "verifie");
    return (
      <li key={p.id} className="space-y-2 border-t py-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <p className="min-w-0"><b>{p.label}</b>{p.seen_at ? <span className="font-semibold text-green-700"> · ouverte</span> : <span className="font-semibold"> · pas encore ouverte</span>}
            <span className="block text-navy/70">Envoyée le {fmtDate(p.at)}{p.expires_on && <span className={p.late ? "font-semibold text-red-700" : ""}> · {p.late ? "expirée le" : "valable jusqu'au"} {fmtDay(p.expires_on)}</span>}{p.review === "a_verifier" ? " · document renouvelé, à vérifier" : ""}</span>
            {p.review === "refuse" && <span className="block font-semibold text-red-700">Refusée : {p.reason}</span>}</p>
          <DocView id={p.id} label={p.label} mime={p.mime} seen={Boolean(p.seen_at)} />
        </div>
        {p.review === "a_verifier" && <form action={acceptDoc}>{who}<input type="hidden" name="doc" value={p.id} /><button className={GREEN} type="submit">Accepter ce document</button></form>}
        {!locked && <details><summary className="cursor-pointer font-semibold underline">Refuser cette pièce</summary>
          <form action={refuseDoc} className="mt-2 flex flex-wrap gap-2">{who}<input type="hidden" name="doc" value={p.id} /><input name="reason" required minLength={5} maxLength={300} list="motifs" aria-label={`Motif du refus : ${p.label}`} placeholder="Ce qui ne va pas, vu par la personne" className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" /><button className={RED} type="submit">Refuser</button></form></details>}
      </li>
    );
  };
  const idWaiting = d.identity?.status === "en_attente";
  const waiting = idWaiting || d.roles.some((r) => r.status === "en_attente") || d.docs.some((x) => x.review === "a_verifier") || d.vehicles.some((v) => !v.ok && v.state !== "refusee" && !v.missing);
  const suspect = d.alerts.some((a) => a.blocked || a.kind !== "telephone");
  // Message prêt à envoyer : ce qu'il reste à faire, avec le motif des refus.
  const todo = [...d.docs.filter((x) => x.review === "refuse").map((x) => `${x.label} : ${x.reason}`), ...d.roles.flatMap((r) => { const j = jobOf(r.role), n = nextStep(r.steps); return j && n && n.state !== "attente" ? [`${ROLE_LABELS[r.role]} : ${stepLabel(j, n.step)[0].toLowerCase()}`] : []; })];
  const message = `Bonjour ${d.name.split(" ")[0]}, c'est l'équipe Transvia au sujet de votre dossier.${todo.length ? ` Il reste à faire :\n${todo.map((t) => `- ${t}`).join("\n")}\n` : " "}Votre page : https://${headers().get("host")}/partenaire${d.roles[0] ? `/${d.roles[0].role}` : ""}`;
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/partenaires" ok={searchParams.ok} error={searchParams.error} />
      <Link href="/admin/partenaires" className="text-sm font-semibold underline">← Partenaires</Link>
      <datalist id="motifs"><option value="Photo floue ou illisible" /><option value="Document coupé : on doit voir les quatre coins" /><option value="Ce n'est pas le bon document" /><option value="Document expiré" /><option value="Le nom ne correspond pas à votre pièce d'identité" /><option value="La plaque ne correspond pas au véhicule" /></datalist>

      <section className={card}>
        <div className="flex flex-wrap items-start justify-between gap-2"><h1 className="text-2xl font-extrabold">{d.name || "Sans nom"}</h1><span className={`rounded px-2 py-1 font-bold ${d.status === "bloque" ? "bg-red-600 text-white" : d.verified ? "bg-green-50 text-green-700" : "bg-amber/30"}`}>{d.status === "bloque" ? "Compte bloqué" : d.verified ? "Identité vérifiée" : "Identité non vérifiée"}</span></div>
        <p className="break-words">{[d.phone, d.email, d.city].filter(Boolean).join(" · ")}<span className="block text-navy/70">Inscrit le {fmtDate(d.since)} · {d.reports} signalement(s) confirmé(s) · {d.tickets} message(s) sans réponse</span></p>
        {d.blocked_reason && <p className="font-semibold text-red-700">Motif du blocage : {d.blocked_reason}</p>}
        {d.mine && <p className="font-semibold">C&apos;est votre propre dossier.</p>}
        {d.spaces.length > 0 && <ul className="list-disc ps-5">{d.spaces.map((s) => <li key={s}>{s}</li>)}</ul>}
        <div className="flex flex-wrap gap-2">
          {d.phone && <><a href={`tel:${d.phone}`} className="rounded border border-navy px-4 py-2 font-bold">Appeler</a><a href={waLink(d.phone.replace(/[ .-]/g, ""), message)} target="_blank" rel="noreferrer" className="rounded border border-navy px-4 py-2 font-bold">WhatsApp, message prêt</a></>}
          <Link href={`/admin/utilisateurs?q=${encodeURIComponent(d.email)}`} className="rounded border border-navy px-4 py-2 font-bold">Bloquer, renommer, suspendre</Link>
        </div>
      </section>

      {d.alerts.length > 0 && <section role="alert" className="space-y-1 rounded-xl bg-red-50 p-4 text-sm font-semibold text-red-700"><h2 className="text-base font-bold">À regarder avant de valider</h2>{d.alerts.map((a) => <p key={a.kind + a.other_id + a.what}>{ALERTS[a.kind]} <Link href={`/admin/dossier/${a.other_id}`} className="underline">{a.other_name || "un autre compte"}</Link> ({a.what}){a.blocked ? " : ce compte est bloqué" : ""}</p>)}</section>}

      {waiting && d.status !== "bloque" && (
        <section className="space-y-2 rounded-xl border-2 border-green-700 bg-white p-4 text-sm">
          <h2 className="text-base font-bold">Tout est bon ?</h2>
          {suspect ? <p>Ce dossier ressemble à un autre compte : décidez point par point ci-dessous.</p> : <><p>Accepte en une fois l&apos;identité, les rôles demandés et les véhicules dont les papiers sont complets. Il faut avoir ouvert chaque pièce.</p><form action={acceptAll}>{who}<button className={GREEN} type="submit">Tout accepter</button></form></>}
        </section>
      )}

      <section className={card}>
        <h2 className="text-base font-bold">Identité</h2>
        {d.identity ? <p>{d.identity.type} n° <b>{d.identity.number}</b> · {({ en_attente: "à vérifier", verifie: "vérifiée", refuse: "refusée" } as Record<string, string>)[d.identity.status]}{d.identity.reason ? ` : ${d.identity.reason}` : ""}</p> : <p>Pas encore envoyée.</p>}
        <ul>{paper("identite", "", ID_FRONT)}{paper("identite", "", ID_BACK, true)}</ul>
        {idWaiting && <form action={decideIdentity} className="flex flex-wrap gap-2">{who}{why("Motif du refus de l'identité")}<button name="decision" value="verifie" className={GREEN}>Valider l&apos;identité</button><button name="decision" value="refuse" className={RED}>Refuser</button></form>}
      </section>

      {d.roles.map((r) => {
        const job = jobOf(r.role);
        return (
          <section key={r.role} className={card}>
            <h2 className="text-base font-bold">{ROLE_LABELS[r.role]} · {r.status ? ROLE_STATUS[r.status] : "pas encore demandé"}</h2>
            {r.reason && <p className="font-semibold text-red-700">Motif : {r.reason}</p>}
            {job && <p>{r.steps.filter((s) => s.state === "fait").length} étape(s) sur {r.steps.length}. {(() => { const n = nextStep(r.steps); return n ? `${n.state === "attente" ? "Chez Transvia" : "À la personne"} : ${stepLabel(job, n.step)[0].toLowerCase()}${n.note ? ` (${n.note})` : ""}` : "Tout est prêt."; })()}</p>}
            <ul>{r.required.map((l) => paper("role", r.role, l))}</ul>
            {r.status === "en_attente" && <form action={decideRole} className="flex flex-wrap gap-2">{who}<input type="hidden" name="role" value={r.role} />{why("Motif du refus du rôle")}<button name="decision" value="actif" className={GREEN}>Activer ce rôle</button><button name="decision" value="refuse" className={RED}>Refuser</button></form>}
          </section>
        );
      })}
      {d.roles.length === 0 && <section className={card}><p>Aucun métier commencé.</p></section>}

      {d.vehicles.length > 0 && <h2 className="text-xl font-extrabold">Véhicules ({d.vehicles.length})</h2>}
      {d.vehicles.map((v) => (
        <details key={v.id} open={!v.ok} className={card}>
          <summary className="cursor-pointer text-base font-bold">{v.plate} · {SERVICE_LABELS[v.kind]} · {v.ok ? "approuvé" : v.state === "refusee" ? "refusé" : v.missing ? "papiers incomplets" : "à approuver"}</summary>
          <p>{v.what}{v.reason ? <span className="block font-semibold text-red-700">Motif : {v.reason}</span> : null}</p>
          <ul>{VEHICLE_DOCS.map((l) => paper("vehicule", v.id, l))}</ul>
          <form action={decideVehicle} className="flex flex-wrap gap-2">{who}<input type="hidden" name="vehicle" value={v.id} /><input type="hidden" name="kind" value={v.kind} />
            {!v.ok && !v.missing && <button name="decision" value="oui" className={GREEN}>Approuver</button>}
            {v.kind === "location" && <>{why(`Motif du refus : ${v.plate}`)}<button name="decision" value="non" className={RED}>Refuser l&apos;annonce</button></>}
            {v.kind !== "location" && v.ok && <button name="decision" value="non" className="rounded border border-red-600 px-4 py-2 font-bold text-red-700">Retirer l&apos;approbation</button>}
          </form>
        </details>
      ))}

      <section className={card}>
        <h2 className="text-base font-bold">Notes et historique</h2>
        <form action={addNote} className="flex flex-wrap gap-2">{who}<input name="text" required minLength={3} maxLength={500} aria-label="Nouvelle note" placeholder="Note pour l'équipe, jamais montrée à la personne" className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" /><button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">Ajouter</button></form>
        {d.history.length === 0 ? <p>Rien pour le moment.</p> : <ul>{d.history.map((h, i) => <li key={i} className={`border-t py-2 ${h.action === "note" ? "font-semibold" : ""}`}>{h.action === "note" ? "Note" : h.action.charAt(0).toUpperCase() + h.action.slice(1)}{h.detail ? ` : ${h.detail}` : ""}<span className="block font-normal text-navy/70">{fmtDate(h.created_at)}{h.who ? ` · ${h.who}` : ""}</span></li>)}</ul>}
      </section>
    </div>
  );
}
