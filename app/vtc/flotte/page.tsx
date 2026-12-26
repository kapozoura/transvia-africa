import type { Metadata } from "next";
import Link from "next/link";
import VehicleDocuments from "@/components/VehicleDocuments";
import { monthRange } from "@/lib/csv";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { createClient } from "@/lib/supabase/server";
import { ROLE_STATUS, VTC_CATEGORY_LABELS, VTC_MAINT_LABELS, dayPlus, fcfa, fmtDay } from "@/lib/roles";
import { addFleetVehicle, addMaintenance, assignVehicle, deleteMaintenance, doneMaintenance, endAssignment, pauseVehicle, saveFleet } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Espace flotte VTC — Transvia Africa" };

type Car = {
  id: string; plate: string; model: string; category: string; approved: boolean; paused: boolean; online: boolean; assignment_id: string | null; assignment_status: string | null; driver_name: string | null; driver_share: number | null;
  rides: number; gross_fcfa: number; commission_fcfa: number; drivers_fcfa: number; owner_fcfa: number; maintenance_fcfa: number;
};
type Driver = { driver_id: string; full_name: string; phone: string | null; plates: string | null; rides: number; stars: number | null; ratings: number; drops: number; net_fcfa: number };
type Maint = { id: string; vehicle_id: string; plate: string; kind: string; due_on: string; done_on: string | null; cost_fcfa: number; note: string | null };

export default async function FleetPage({ searchParams }: { searchParams: { mois?: string; ok?: string; error?: string } }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const today = dayPlus(0);
  const month = monthRange(searchParams.mois ?? "") ? searchParams.mois! : today.slice(0, 7);
  const range = monthRange(month)!;
  const period = { p_from: range.from, p_to: range.to };
  const { data: role } = await supabase.from("profile_roles").select("status").eq("profile_id", user!.id).eq("role", "flotte_vtc").maybeSingle();
  const active = role?.status === "actif";
  const [fleet, cars, drivers, maint, docs] = active
    ? await Promise.all([
        supabase.rpc("vtc_fleet_name").then((r) => r.data as string | null),
        supabase.rpc("vtc_fleet_vehicles", period).then((r) => (r.data ?? []) as Car[]),
        supabase.rpc("vtc_fleet_drivers", period).then((r) => (r.data ?? []) as Driver[]),
        supabase.rpc("vtc_maint_list").then((r) => (r.data ?? []) as Maint[]),
        supabase.from("documents").select(DOC_COLUMNS).eq("owner_id", user!.id).eq("subject", "vehicule").is("replaced_at", null).then((r) => (r.data ?? []) as Doc[]),
      ])
    : [null, [] as Car[], [] as Driver[], [] as Maint[], [] as Doc[]];
  const sum = (k: "rides" | "gross_fcfa" | "commission_fcfa" | "drivers_fcfa" | "owner_fcfa" | "maintenance_fcfa") => cars.reduce((t, c) => t + Number(c[k]), 0);
  const todo = maint.filter((m) => !m.done_on);
  const done = maint.filter((m) => m.done_on);
  const late = todo.filter((m) => m.due_on < today).length;
  const soon = docs.filter((d) => d.expires_on && d.expires_on <= dayPlus(60));

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{fleet ?? "Espace flotte VTC"}</h1>
        <Link href="/vtc/chauffeur" className="text-sm font-semibold underline">Espace chauffeur</Link>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      <p className="text-sm text-navy/70">Cet espace est pour le propriétaire de plusieurs véhicules. La personne au volant utilise l&apos;espace chauffeur.</p>

      {!active ? (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">
          Le rôle « Entrepreneur de flotte VTC » n&apos;est pas actif ({role ? ROLE_STATUS[role.status] : "non demandé"}). Demandez-le depuis <Link href="/compte" className="underline">Mon compte</Link> ; l&apos;équipe Transvia le valide après vérification.
        </p>
      ) : (
        <>
          <form action={saveFleet} className="flex flex-wrap items-center gap-2 rounded-xl bg-white p-4 shadow-sm">
            <label className="text-sm font-semibold">Nom de la flotte <input name="name" required minLength={2} maxLength={60} defaultValue={fleet ?? ""} className="ml-1 rounded border px-2 py-2 font-normal" /></label>
            <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">Enregistrer</button>
          </form>

          {(late > 0 || soon.length > 0) && (
            <div className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">
              {late > 0 && <p>{late} entretien(s) en retard.</p>}
              {soon.map((d) => <p key={d.id}>{d.label} de {cars.find((c) => c.id === d.subject_ref)?.plate ?? "un véhicule"} : {d.expires_on! < today ? "expiré" : "expire"} le {fmtDay(d.expires_on!)}.</p>)}
            </div>
          )}

          <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h2 className="font-bold">Chiffres du mois</h2>
              <form className="flex flex-wrap items-center gap-2 text-sm"><input name="mois" type="month" required aria-label="Mois" defaultValue={month} pattern="20[0-9]{2}-[0-9]{2}" className="rounded border px-2 py-1" /><button className="rounded border px-3 py-1 font-bold" type="submit">Voir</button><a href={`/vtc/flotte/releve?mois=${month}`} className="rounded bg-navy px-3 py-1 font-bold text-white">Relevé</a></form>
            </div>
            <div className="grid grid-cols-2 gap-2 text-sm sm:grid-cols-3">
              {([["Courses terminées", sum("rides")], ["Encaissé", fcfa(sum("gross_fcfa"))], ["Commission Transvia (8 %)", fcfa(sum("commission_fcfa"))], ["Part des chauffeurs", fcfa(sum("drivers_fcfa"))], ["Entretien effectué", fcfa(sum("maintenance_fcfa"))], ["Votre marge", fcfa(sum("owner_fcfa") - sum("maintenance_fcfa"))]] as [string, string | number][]).map(([l, v]) => <div key={l} className="rounded bg-sand p-2"><p className="text-xs">{l}</p><p className="font-extrabold">{v}</p></div>)}
            </div>
          </section>

          <section className="space-y-3">
            <h2 className="font-bold">Mes véhicules ({cars.length})</h2>
            {cars.map((v) => (
              <div key={v.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
                <p className="text-base font-bold">{v.plate} — {v.model} <span className="text-sm font-normal">· {VTC_CATEGORY_LABELS[v.category]} · {!v.approved ? "En attente d'approbation Transvia" : v.paused ? "Immobilisé" : v.online ? "En ligne" : "Hors ligne"}</span></p>
                <p>{v.rides} course(s) · encaissé {fcfa(v.gross_fcfa)} · pour vous {fcfa(v.owner_fcfa)} · entretien {fcfa(v.maintenance_fcfa)} · marge <b>{fcfa(Number(v.owner_fcfa) - Number(v.maintenance_fcfa))}</b></p>
                {v.assignment_id ? (
                  <form action={endAssignment} className="flex flex-wrap items-center gap-2"><input type="hidden" name="id" value={v.assignment_id} /><span>{v.assignment_status === "proposee" ? "Proposé à" : "Conduit par"} <b>{v.driver_name}</b>, part {v.driver_share} %</span><button className="font-semibold underline" type="submit">{v.assignment_status === "proposee" ? "Annuler la proposition" : "Retirer ce chauffeur"}</button></form>
                ) : (
                  <form action={assignVehicle} className="flex flex-wrap items-center gap-2"><input type="hidden" name="vehicle" value={v.id} />
                    <input name="email" type="email" required aria-label="E-mail du chauffeur" placeholder="E-mail du chauffeur" className="min-w-0 flex-1 rounded border px-2 py-2" />
                    <label>Sa part <input name="share" type="number" required min={0} max={100} defaultValue={30} className="w-16 rounded border px-2 py-2" /> %</label>
                    <button className="rounded bg-amber px-3 py-2 font-bold text-navy" type="submit">Proposer</button>
                  </form>
                )}
                <form action={pauseVehicle}><input type="hidden" name="vehicle" value={v.id} /><button name="paused" value={v.paused ? "non" : "oui"} className="font-semibold underline">{v.paused ? "Remettre en service" : "Immobiliser (panne, entretien)"}</button></form>
                <VehicleDocuments vehicleId={v.id} docs={docs} />
              </div>
            ))}
            <form action={addFleetVehicle} className="flex flex-wrap gap-2 rounded-xl bg-white p-4 shadow-sm">
              <input name="plate" required aria-label="Plaque" placeholder="Plaque" className="rounded border px-2 py-2" />
              <input name="model" required aria-label="Modèle" placeholder="Modèle" className="rounded border px-2 py-2" />
              <select name="category" aria-label="Catégorie" className="rounded border px-2 py-2">{Object.entries(VTC_CATEGORY_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
              <input name="seats" type="number" min={2} max={9} defaultValue={4} aria-label="Places" className="w-16 rounded border px-2 py-2" />
              <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">Ajouter un véhicule</button>
            </form>
            <p className="text-xs text-navy/60">La part du chauffeur se calcule sur chaque course après la commission Transvia de 8 %. Chacun est payé sur son Wallet à la fin de la course. Le chauffeur doit avoir le rôle Chauffeur VTC et accepter votre proposition.</p>
          </section>

          <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">Mes chauffeurs</h2>
            {drivers.length === 0 && <p>Aucun chauffeur affecté.</p>}
            {drivers.map((d) => (
              <div key={d.driver_id} className="border-t pt-2">
                <p><b>{d.full_name}</b>{d.phone ? <> · <a href={`tel:${d.phone}`} className="underline">{d.phone}</a></> : ""} · {d.plates ?? "plus affecté"}</p>
                <p>{d.rides} course(s) · {d.stars ? `${d.stars} ★ (${d.ratings} avis)` : "pas encore d'avis"} · {d.drops} désistement(s) · payé {fcfa(d.net_fcfa)}{d.drops > 0 && d.drops * 10 > d.rides + d.drops ? <b className="text-red-700"> · à surveiller</b> : ""}</p>
              </div>
            ))}
          </section>

          {cars.length > 0 && (
            <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
              <h2 className="text-base font-bold">Entretien</h2>
              {todo.map((m) => (
                <div key={m.id} className="space-y-1 border-t pt-2">
                  <p><b>{m.plate}</b> · {VTC_MAINT_LABELS[m.kind]} · {m.due_on < today ? <b className="text-red-700">en retard depuis le {fmtDay(m.due_on)}</b> : <>prévu le {fmtDay(m.due_on)}</>}{m.note ? ` · ${m.note}` : ""}</p>
                  <div className="flex flex-wrap items-center gap-2">
                    <form action={doneMaintenance} className="flex flex-wrap items-center gap-2"><input type="hidden" name="id" value={m.id} /><input name="done" type="date" required max={today} defaultValue={today} aria-label="Fait le" className="rounded border px-2 py-1" /><label>Coût <input name="cost" type="number" required min={0} max={50000000} defaultValue={m.cost_fcfa} className="w-28 rounded border px-2 py-1" /> FCFA</label><button className="rounded bg-green-600 px-3 py-1 font-bold text-white" type="submit">Effectué</button></form>
                    <form action={deleteMaintenance}><input type="hidden" name="id" value={m.id} /><button className="font-semibold underline" type="submit">Supprimer</button></form>
                  </div>
                </div>
              ))}
              <form action={addMaintenance} className="flex flex-wrap items-center gap-2 border-t pt-3">
                <select name="vehicle" aria-label="Véhicule" className="rounded border px-2 py-2">{cars.map((v) => <option key={v.id} value={v.id}>{v.plate}</option>)}</select>
                <select name="kind" aria-label="Type d'entretien" className="rounded border px-2 py-2">{Object.entries(VTC_MAINT_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
                <label>Prévu le <input name="due" type="date" required className="rounded border px-2 py-2" /></label>
                <input name="cost" type="number" min={0} max={50000000} aria-label="Coût estimé en FCFA" placeholder="Coût estimé" className="w-32 rounded border px-2 py-2" />
                <input name="note" maxLength={200} aria-label="Note" placeholder="Garage, note" className="min-w-0 flex-1 rounded border px-2 py-2" />
                <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">Programmer</button>
              </form>
              {done.length > 0 && (
                <details><summary className="cursor-pointer font-semibold">Entretiens effectués ({done.length})</summary>
                  {done.map((m) => <div key={m.id} className="flex flex-wrap items-center justify-between gap-2 border-t py-1"><span>{fmtDay(m.done_on!)} · {m.plate} · {VTC_MAINT_LABELS[m.kind]} · {fcfa(m.cost_fcfa)}{m.note ? ` · ${m.note}` : ""}</span><form action={deleteMaintenance}><input type="hidden" name="id" value={m.id} /><button className="text-xs underline" type="submit">Supprimer</button></form></div>)}
                </details>
              )}
            </section>
          )}
        </>
      )}
    </div>
  );
}
