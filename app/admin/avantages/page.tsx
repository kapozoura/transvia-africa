import type { Metadata } from "next";
import Link from "next/link";
import AdminNav from "@/components/AdminNav";
import { offerText } from "@/lib/avantages";
import { num } from "@/lib/fret";
import { SERVICE_LABELS } from "@/lib/pilotage";
import { dayPlus, fcfa, fmtDay } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { decideCode, saveCode, saveSettings, stopCode, submitCode } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Avantages — Transvia Africa" };
type Code = { id: string; code: string; name: string; percent: number | null; amount_fcfa: number | null; max_fcfa: number; min_fcfa: number; services: string[]; first_only: boolean; per_person: number; budget_fcfa: number; starts_on: string; ends_on: string; listed: boolean; status: string; note: string | null; author: string; uses: number; people: number; spent_fcfa: number; volume_fcfa: number };
type Team = { points_on: boolean; ref_on: boolean; ref_sponsor_fcfa: number; ref_friend_fcfa: number; ref_min_fcfa: number; ref_month_max: number; monthly_budget_fcfa: number; month: Record<string, number>; total: number; referrals: number; referrals_paid: number };
const STATUS: Record<string, string> = { brouillon: "Brouillon", a_valider: "À valider par le Fondateur", active: "Lancé", refusee: "Refusé", terminee: "Terminé" };
const field = "mt-1 block w-full rounded border px-3 py-2 font-normal", card = "rounded-xl bg-white p-4 text-sm shadow-sm";

export default async function AdvantagesAdminPage({ searchParams }: { searchParams: { modifier?: string; ok?: string; error?: string } }) {
  const supabase = createClient();
  const [role, team, rows] = await Promise.all([supabase.rpc("pil_role"), supabase.rpc("adv_team"), supabase.rpc("adv_code_list")]);
  const t = team.data as Team | null;
  const list = (rows.data ?? []) as Code[];
  const edit = list.find((c) => c.id === searchParams.modifier && ["brouillon", "refusee"].includes(c.status));
  const founder = role.data === "fondateur";
  const used = Number(t?.month.points ?? 0) + Number(t?.month.parrainage ?? 0);
  const tiles: [string, string][] = t ? [["Codes promo, ce mois", fcfa(t.month.promo ?? 0)], ["Points convertis, ce mois", fcfa(t.month.points ?? 0)], ["Parrainage, ce mois", fcfa(t.month.parrainage ?? 0)], ["Budget points et parrainage", `${fcfa(used)} sur ${fcfa(t.monthly_budget_fcfa)}`], ["Proches inscrits", `${num(t.referrals)}, dont ${num(t.referrals_paid)} avec bonus`], ["Offert depuis le début", fcfa(t.total)]] : [];
  const numbers: [string, string, number, number, number][] = t ? [["sponsor", "Bonus du parrain (FCFA)", t.ref_sponsor_fcfa, 0, 10000], ["friend", "Bonus du proche (FCFA)", t.ref_friend_fcfa, 0, 10000], ["min", "Achats demandés au proche (FCFA)", t.ref_min_fcfa, 1000, 1000000], ["max", "Bonus par mois et par parrain, au plus", t.ref_month_max, 1, 1000], ["budget", "Budget par mois, points et parrainage (FCFA)", t.monthly_budget_fcfa, 0, 1000000000]] : [];
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/avantages" ok={searchParams.ok} error={searchParams.error ?? (team.error ?? rows.error)?.message} />
      <h1 className="text-2xl font-extrabold">Avantages</h1>
      <p className="text-sm text-navy/70">Transvia paie chaque avantage : le chauffeur, la compagnie ou le loueur reçoit toujours son prix entier.</p>
      <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">{tiles.map(([l, v]) => <div key={l} className="rounded-xl bg-white p-3 shadow-sm"><p className="text-xs text-navy/70">{l}</p><p className="mt-1 text-lg font-extrabold">{v}</p></div>)}</div>

      {t && founder && (
        <form action={saveSettings} className={`${card} space-y-3`}>
          <h2 className="text-base font-bold">Réglages des points et du parrainage</h2>
          <div className="flex flex-wrap gap-4"><label><input type="checkbox" name="points" defaultChecked={t.points_on} className="mr-2" />Conversion des points ouverte</label><label><input type="checkbox" name="ref" defaultChecked={t.ref_on} className="mr-2" />Parrainage ouvert</label></div>
          <div className="grid gap-3 font-semibold sm:grid-cols-2">{numbers.map(([k, l, v, min, max]) => <label key={k}>{l}<input name={k} type="number" required min={min} max={max} defaultValue={v} className={field} /></label>)}</div>
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Enregistrer les réglages</button>
          <p className="text-xs text-navy/70">Repère : sur {fcfa(t.ref_min_fcfa)} d&apos;achats, Transvia gagne environ {fcfa(Math.round(t.ref_min_fcfa * 0.08))} de commission et donne {fcfa(t.ref_sponsor_fcfa + t.ref_friend_fcfa)} de bonus.</p>
        </form>
      )}

      <form key={edit?.id ?? "nouveau"} action={saveCode} className={`${card} space-y-3 font-semibold`}>
        <h2 className="text-base font-bold">{edit ? `Modifier ${edit.code}` : "Préparer un code promo"}</h2>
        <input type="hidden" name="id" value={edit?.id ?? ""} />
        <div className="grid gap-3 sm:grid-cols-2">
          <label>Code<input name="code" required minLength={4} maxLength={20} pattern="[A-Za-z0-9]+" title="Lettres sans accent et chiffres" defaultValue={edit?.code} placeholder="NOEL20" className={`${field} uppercase`} /></label>
          <label>Nom, visible par le client<input name="name" required minLength={3} maxLength={80} defaultValue={edit?.name} placeholder="Offre de Noël" className={field} /></label>
          <label>Type<select name="kind" defaultValue={edit && !edit.percent ? "amount" : "percent"} className={field}><option value="percent">Pourcentage (50 % au plus)</option><option value="amount">Montant fixe en FCFA</option></select></label>
          <label>Réduction (% ou FCFA)<input name="value" type="number" required min={1} max={100000} defaultValue={edit ? edit.percent ?? edit.amount_fcfa ?? undefined : undefined} className={field} /></label>
          <label>Réduction maximum par achat (FCFA)<input name="max" type="number" min={100} max={100000} defaultValue={edit?.max_fcfa ?? 1000} className={field} /></label>
          <label>Achat minimum (FCFA)<input name="min" type="number" min={0} max={10000000} defaultValue={edit?.min_fcfa ?? 0} className={field} /></label>
          <label>Budget total du code (FCFA)<input name="budget" type="number" required min={100} max={1000000000} defaultValue={edit?.budget_fcfa ?? 50000} className={field} /></label>
          <label>Utilisations par personne<input name="person" type="number" required min={1} max={100} defaultValue={edit?.per_person ?? 1} className={field} /></label>
          <label>Du<input name="from" type="date" required defaultValue={edit?.starts_on ?? dayPlus(0)} className={field} /></label>
          <label>Au (inclus)<input name="to" type="date" required min={dayPlus(0)} defaultValue={edit?.ends_on ?? dayPlus(30)} className={field} /></label>
        </div>
        <fieldset><legend>Services</legend><div className="mt-1 flex flex-wrap gap-x-4 gap-y-2 font-normal">{Object.entries(SERVICE_LABELS).map(([k, l]) => <label key={k}><input type="checkbox" name="service" value={k} defaultChecked={edit ? edit.services.includes(k) : true} className="mr-1" />{l}</label>)}</div></fieldset>
        <div className="flex flex-wrap gap-4 font-normal"><label><input type="checkbox" name="first" defaultChecked={edit?.first_only} className="mr-2" />Premier achat seulement</label><label><input type="checkbox" name="listed" defaultChecked={edit?.listed} className="mr-2" />Afficher à tous dans « Mes avantages »</label></div>
        <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Enregistrer le brouillon</button>
        {edit && <Link href="/admin/avantages" className="ml-3 underline">Abandonner</Link>}
      </form>

      <section className="space-y-3">
        <h2 className="font-bold">Codes promo</h2>
        {list.length === 0 && <p className="text-sm text-navy/70">Aucun code pour le moment.</p>}
        {list.map((c) => (
          <div key={c.id} className={`${card} space-y-2 break-words`}>
            <div className="flex flex-wrap items-center justify-between gap-2"><p className="text-base font-bold"><span className="tracking-wider">{c.code}</span> · {c.name}</p><span className="rounded bg-sand px-2 py-1 text-xs font-bold">{STATUS[c.status]}</span></div>
            <p>{offerText({ ...c, amount: c.amount_fcfa, max: c.max_fcfa, min: c.min_fcfa })} (dès le {fmtDay(c.starts_on)})</p>
            <p className="text-navy/70">{c.per_person} fois par personne · {c.listed ? "affiché à tous" : "non affiché"} · par {c.author}</p>
            {c.note && <p className="font-semibold text-red-700">Refusé : {c.note}</p>}
            <p>Budget : <b>{fcfa(c.spent_fcfa)}</b> donnés sur {fcfa(c.budget_fcfa)}{["active", "terminee"].includes(c.status) ? ` · ${num(c.uses)} achat(s) par ${num(c.people)} personne(s), ${fcfa(c.volume_fcfa)} d'achats` : ""}</p>
            <div className="flex flex-wrap items-center gap-3">
              {["brouillon", "refusee"].includes(c.status) && <Link href={`/admin/avantages?modifier=${c.id}`} className="rounded border px-3 py-2 font-bold">Modifier</Link>}
              {c.status === "brouillon" && <form action={submitCode}><input type="hidden" name="id" value={c.id} /><button className="rounded bg-amber px-3 py-2 font-bold text-navy" type="submit">Envoyer en validation</button></form>}
              {c.status === "a_valider" && founder && <form action={decideCode} className="flex w-full flex-wrap gap-2"><input type="hidden" name="id" value={c.id} /><input name="note" maxLength={200} aria-label="Motif du refus" placeholder="Motif (obligatoire pour refuser)" className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" /><button name="answer" value="oui" className="rounded bg-green-700 px-3 py-2 font-bold text-white">Valider et lancer</button><button name="answer" value="non" className="rounded border px-3 py-2 font-bold">Refuser</button></form>}
              {c.status === "active" && <form action={stopCode}><input type="hidden" name="id" value={c.id} /><button className="font-semibold underline" type="submit">Arrêter</button></form>}
            </div>
          </div>
        ))}
      </section>
    </div>
  );
}
