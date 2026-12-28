import type { Metadata } from "next";
import Link from "next/link";
import { headers } from "next/headers";
import AdminNav from "@/components/AdminNav";
import PeriodForm from "@/components/PeriodForm";
import { num } from "@/lib/fret";
import { SERVICE_LABELS, period } from "@/lib/pilotage";
import { ROLE_LABELS, fcfa, fmtDate } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { costCampaign, decideCampaign, saveCampaign, stopCampaign, submitCampaign } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Croissance — Transvia Africa" };
type Campaign = { id: string; code: string; name: string; page: string; audience: string; audience_value: string | null; title: string; body: string; cost_fcfa: number; status: string; note: string | null; author: string; created_at: string; started_at: string | null;
  sent: number; read_count: number; buyers: number; volume_fcfa: number; visits: number; signups: number; new_buyers: number; new_volume_fcfa: number };
type Overview = { new_accounts: number; from_campaigns: number; activated: number; buyers: number; first_buyers: number; inactive: number; promo_off: number; cities: { city: string; accounts: number; buyers: number }[] };
type Wanted = { kind: string; origin: string; destination: string | null; waiting: number; asked_30d: number; offers: number };
const STATUS: Record<string, string> = { brouillon: "Brouillon", a_valider: "À valider par le Fondateur", active: "En cours", refusee: "Refusée", terminee: "Terminée" };
const PAGES: Record<string, string> = { accueil: "Accueil", ...SERVICE_LABELS, entreprise: "Compte entreprise" };
const AUDIENCES: Record<string, string> = { lien: "Personne : lien seulement (affiche, radio, WhatsApp…)", sans_achat: "Comptes qui n'ont jamais rien acheté", inactifs: "Clients sans achat depuis 30 jours", clients: "Clients d'un service", role: "Ceux qui ont un rôle", tous: "Tous les utilisateurs" };
const target = (c: Campaign) => (c.audience === "clients" ? `Clients ${SERVICE_LABELS[c.audience_value!]}` : c.audience === "role" ? ROLE_LABELS[c.audience_value!] : c.audience === "lien" ? "Lien seulement" : AUDIENCES[c.audience]);
const field = "mt-1 block w-full rounded border px-3 py-2 font-normal";

export default async function GrowthPage({ searchParams }: { searchParams: { du?: string; au?: string; modifier?: string; ok?: string; error?: string } }) {
  const supabase = createClient();
  const { from, to } = period(searchParams);
  const [role, view, rows, asked] = await Promise.all([supabase.rpc("pil_role"), supabase.rpc("growth_overview", { p_from: from, p_to: to }), supabase.rpc("growth_list"), supabase.rpc("wish_demand")]);
  const wanted = (asked.data ?? []) as Wanted[];
  const o = ((view.data ?? []) as Overview[])[0];
  const list = (rows.data ?? []) as Campaign[];
  const edit = list.find((c) => c.id === searchParams.modifier && ["brouillon", "refusee"].includes(c.status));
  const site = `https://${headers().get("host")}`;
  const failed = view.error ?? rows.error;
  const tiles: [string, string][] = o ? [["Nouveaux comptes", `${num(o.new_accounts)}, dont ${num(o.from_campaigns)} par une campagne`], ["Nouveaux comptes ayant acheté", o.new_accounts ? `${num(o.activated)} (${Math.round((o.activated / o.new_accounts) * 100)} %)` : "—"], ["Clients sur la période", num(o.buyers)],
    ["Premiers achats", num(o.first_buyers)], ["Clients sans achat depuis 30 jours", num(o.inactive)], ["Comptes refusant les offres", num(o.promo_off)]] : [];
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/croissance" ok={searchParams.ok} error={searchParams.error ?? failed?.message} />
      <h1 className="text-2xl font-extrabold">Croissance</h1>
      <PeriodForm path="/admin/croissance" from={from} to={to} />
      <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">{tiles.map(([l, v]) => <div key={l} className="rounded-xl bg-white p-3 shadow-sm"><p className="text-xs text-navy/70">{l}</p><p className="mt-1 text-lg font-extrabold">{v}</p></div>)}</div>
      {o && o.cities.length > 0 && (
        <section className="rounded-xl bg-white p-4 text-sm shadow-sm"><h2 className="text-base font-bold">Villes, depuis le début</h2>
          {o.cities.map((c) => <p key={c.city} className="flex justify-between gap-3 border-t py-1"><span>{c.city}</span><span>{num(c.accounts)} compte(s), {num(c.buyers)} client(s)</span></p>)}</section>
      )}

      <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm"><h2 className="text-base font-bold">Recherches les plus attendues</h2>
        <p className="text-navy/70">Personnes qui ont touché « Prévenez-moi ». Une ligne sans offre montre une compagnie, un conducteur ou un loueur à trouver.</p>
        {wanted.length === 0 && <p>Aucune recherche pour le moment.</p>}
        {wanted.map((w) => <p key={`${w.kind}${w.origin}${w.destination}`} className="flex flex-wrap justify-between gap-x-3 border-t py-1"><b>{w.kind === "location" ? `Location à ${w.origin}` : `${w.origin} → ${w.destination}`}</b><span>{num(w.waiting)} personne(s) en attente · {num(w.asked_30d)} sur 30 jours · {w.offers > 0 ? `${num(w.offers)} offre(s)` : <b className="text-red-700">aucune offre</b>}</span></p>)}
      </section>

      <form key={edit?.id ?? "nouvelle"} action={saveCampaign} className="space-y-3 rounded-xl bg-white p-4 text-sm font-semibold shadow-sm">
        <h2 className="text-base font-bold">{edit ? `Modifier « ${edit.name} »` : "Préparer une campagne"}</h2>
        <input type="hidden" name="id" value={edit?.id ?? ""} />
        <div className="grid gap-3 sm:grid-cols-2">
          <label>Nom, pour l&apos;équipe<input name="name" required minLength={3} maxLength={80} defaultValue={edit?.name} className={field} /></label>
          <label>Code du lien<input name="code" required minLength={3} maxLength={30} pattern="[A-Za-z0-9\-]+" title="Lettres sans accent, chiffres et tirets" defaultValue={edit?.code} placeholder="vtc-noel" className={field} /></label>
          <label>Page mise en avant<select name="page" defaultValue={edit?.page ?? "accueil"} className={field}>{Object.entries(PAGES).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
          <label>Coût hors du site (FCFA)<input name="cost" type="number" min={0} max={1000000000} defaultValue={edit?.cost_fcfa ?? 0} className={field} /></label>
        </div>
        <fieldset className="space-y-2 font-normal"><legend className="font-semibold">Qui reçoit un message sur le site ?</legend>
          {Object.entries(AUDIENCES).map(([k, l]) => (
            <label key={k} className="flex flex-wrap items-center gap-2"><input type="radio" name="audience" value={k} defaultChecked={(edit?.audience ?? "lien") === k} />{l}
              {k === "clients" && <select name="client_service" aria-label="Service" defaultValue={edit?.audience === "clients" ? edit.audience_value! : "vtc"} className="rounded border px-2 py-1">{Object.entries(SERVICE_LABELS).map(([s, n]) => <option key={s} value={s}>{n}</option>)}</select>}
              {k === "role" && <select name="role" aria-label="Rôle" defaultValue={edit?.audience === "role" ? edit.audience_value! : undefined} className="rounded border px-2 py-1">{Object.entries(ROLE_LABELS).map(([r, n]) => <option key={r} value={r}>{n}</option>)}</select>}</label>
          ))}
        </fieldset>
        <label className="block">Titre du message<input name="title" maxLength={80} defaultValue={edit?.title} className={field} /></label>
        <label className="block">Message<textarea name="body" maxLength={300} rows={3} defaultValue={edit?.body} className={field} /></label>
        <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Enregistrer le brouillon</button>
        {edit && <Link href="/admin/croissance" className="ml-3 underline">Abandonner</Link>}
        <p className="text-xs font-normal text-navy/70">Une personne reçoit au plus un message de campagne tous les 3 jours, jamais si elle a refusé les offres dans Mon compte. L&apos;équipe Transvia n&apos;en reçoit pas.</p>
      </form>

      <section className="space-y-3">
        <h2 className="font-bold">Campagnes</h2>
        {list.length === 0 && <p className="text-sm text-navy/70">Aucune campagne pour le moment.</p>}
        {list.map((c) => {
          const live = c.status === "active" || c.status === "terminee";
          return (
            <div key={c.id} className="space-y-2 break-words rounded-xl bg-white p-4 text-sm shadow-sm">
              <div className="flex flex-wrap items-center justify-between gap-2"><p className="text-base font-bold">{c.name}</p><span className="rounded bg-sand px-2 py-1 text-xs font-bold">{STATUS[c.status]}</span></div>
              <p className="text-navy/70">{PAGES[c.page]} · {target(c)} · par {c.author}{c.started_at ? `, lancée le ${fmtDate(c.started_at)}` : ""}</p>
              {c.title && <p className="rounded bg-sand p-2"><b>{c.title}</b><br />{c.body}</p>}
              {c.note && <p className="font-semibold text-red-700">Refusée : {c.note}</p>}
              {live && <p>Lien à partager : <b className="select-all">{site}/c/{c.code}</b></p>}
              {live && (
                <div className="grid gap-3 sm:grid-cols-2">
                  <div className="rounded border p-3"><p className="font-semibold">Par le lien</p><p>{num(c.visits)} ouverture(s) → {num(c.signups)} inscription(s) → {num(c.new_buyers)} client(s)</p><p>Achats : {fcfa(c.new_volume_fcfa)}{c.cost_fcfa > 0 && c.signups > 0 ? ` · ${fcfa(Math.round(c.cost_fcfa / c.signups))} par inscription` : ""}</p></div>
                  {c.audience !== "lien" && <div className="rounded border p-3"><p className="font-semibold">Par le message</p><p>{num(c.sent)} envoyé(s) → {num(c.read_count)} lu(s) → {num(c.buyers)} acheteur(s)</p><p>Achats dans les 14 jours : {fcfa(c.volume_fcfa)}</p></div>}
                </div>
              )}
              <div className="flex flex-wrap items-center gap-3">
                {["brouillon", "refusee"].includes(c.status) && <Link href={`/admin/croissance?modifier=${c.id}`} className="rounded border px-3 py-2 font-bold">Modifier</Link>}
                {c.status === "brouillon" && <form action={submitCampaign}><input type="hidden" name="id" value={c.id} /><button className="rounded bg-amber px-3 py-2 font-bold text-navy" type="submit">Envoyer en validation</button></form>}
                {c.status === "a_valider" && role.data === "fondateur" && <form action={decideCampaign} className="flex w-full flex-wrap gap-2"><input type="hidden" name="id" value={c.id} /><input name="note" maxLength={200} aria-label="Motif du refus" placeholder="Motif (obligatoire pour refuser)" className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" /><button name="answer" value="oui" className="rounded bg-green-700 px-3 py-2 font-bold text-white">Valider et lancer</button><button name="answer" value="non" className="rounded border px-3 py-2 font-bold">Refuser</button></form>}
                {live && <form action={costCampaign} className="flex items-center gap-2"><input type="hidden" name="id" value={c.id} /><label>Coût <input name="cost" type="number" required min={0} max={1000000000} defaultValue={c.cost_fcfa} className="w-32 rounded border px-2 py-1" /></label><button className="rounded border px-3 py-1 font-bold" type="submit">Changer</button></form>}
                {c.status === "active" && <form action={stopCampaign}><input type="hidden" name="id" value={c.id} /><button className="font-semibold underline" type="submit">Terminer</button></form>}
              </div>
            </div>
          );
        })}
        <p className="text-xs text-navy/70">Les achats sont comptés après le message ou l&apos;inscription : ils ne prouvent pas que la campagne en est la seule cause. Un même téléphone peut ouvrir le lien plusieurs fois.</p>
      </section>
    </div>
  );
}
