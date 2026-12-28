import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import VehicleDocuments from "@/components/VehicleDocuments";
import { monthRange } from "@/lib/csv";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { createClient } from "@/lib/supabase/server";
import { ROLE_STATUS, VTC_CATEGORY_LABELS, VTC_MAINT_LABELS, dayPlus } from "@/lib/roles";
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
  const { tr, tx, fmtDay, fcfa } = getTr();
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
        <h1 className="text-2xl font-extrabold">{fleet ?? tr("Espace flotte VTC", "VTC fleet space")}</h1>
        <Link href="/vtc/chauffeur" className="text-sm font-semibold underline">{tr("Espace chauffeur", "Driver space")}</Link>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <p className="text-sm text-navy/70">{tr("Cet espace est pour le propriétaire de plusieurs véhicules. La personne au volant utilise l'espace chauffeur.", "This space is for the owner of several vehicles. The person at the wheel uses the driver space.")}</p>

      {!active ? (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">
          {tr("Le rôle « Entrepreneur de flotte VTC » n'est pas actif (", "The “VTC fleet owner” role is not active (")}{role ? tx(ROLE_STATUS[role.status]) : tr("non demandé", "not requested")}{tr("). Demandez-le depuis", "). Request it from")} <Link href="/compte" className="underline">{tr("Mon compte", "My account")}</Link> {tr("; l'équipe Transvia le valide après vérification.", "; the Transvia team approves it after checking.")}
        </p>
      ) : (
        <>
          <form action={saveFleet} className="flex flex-wrap items-center gap-2 rounded-xl bg-white p-4 shadow-sm">
            <label className="text-sm font-semibold">{tr("Nom de la flotte", "Fleet name")} <input name="name" required minLength={2} maxLength={60} defaultValue={fleet ?? ""} className="ms-1 rounded border px-2 py-2 font-normal" /></label>
            <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button>
          </form>

          {(late > 0 || soon.length > 0) && (
            <div className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">
              {late > 0 && <p>{late} {tr("entretien(s) en retard.", "maintenance job(s) overdue.")}</p>}
              {soon.map((d) => <p key={d.id}>{d.label} {tr("de", "of")} {cars.find((c) => c.id === d.subject_ref)?.plate ?? tr("un véhicule", "a vehicle")} : {d.expires_on! < today ? tr("expiré", "expired") : "expire"} {tr("le", "on")} {fmtDay(d.expires_on!)}.</p>)}
            </div>
          )}

          <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h2 className="font-bold">{tr("Chiffres du mois", "Figures for the month")}</h2>
              <form className="flex flex-wrap items-center gap-2 text-sm"><input name="mois" type="month" required aria-label={tr("Mois", "Month")} defaultValue={month} pattern="20[0-9]{2}-[0-9]{2}" className="rounded border px-2 py-1" /><button className="rounded border px-3 py-1 font-bold" type="submit">{tr("Voir", "View")}</button><a href={`/vtc/flotte/releve?mois=${month}`} className="rounded bg-navy px-3 py-1 font-bold text-white">{tr("Relevé", "Statement")}</a></form>
            </div>
            <div className="grid grid-cols-2 gap-2 text-sm sm:grid-cols-3">
              {([[tr("Courses terminées", "Rides completed"), sum("rides")], [tr("Encaissé", "Collected"), fcfa(sum("gross_fcfa"))], [tr("Commission Transvia (8 %)", "Transvia commission (8%)"), fcfa(sum("commission_fcfa"))], [tr("Part des chauffeurs", "Drivers' share"), fcfa(sum("drivers_fcfa"))], [tr("Entretien effectué", "Maintenance done"), fcfa(sum("maintenance_fcfa"))], [tr("Votre marge", "Your margin"), fcfa(sum("owner_fcfa") - sum("maintenance_fcfa"))]] as [string, string | number][]).map(([l, v]) => <div key={tx(l)} className="rounded bg-sand p-2"><p className="text-xs">{tx(l)}</p><p className="font-extrabold">{v}</p></div>)}
            </div>
          </section>

          <section className="space-y-3">
            <h2 className="font-bold">{tr("Mes véhicules (", "My vehicles (")}{cars.length})</h2>
            {cars.map((v) => (
              <div key={v.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
                <p className="text-base font-bold">{v.plate} — {v.model} <span className="text-sm font-normal">· {tx(VTC_CATEGORY_LABELS[v.category])} · {!v.approved ? tr("En attente d'approbation Transvia", "Waiting for Transvia's approval") : v.paused ? tr("Immobilisé", "Out of service") : v.online ? tr("En ligne", "Online") : tr("Hors ligne", "Offline")}</span></p>
                <p>{v.rides} {tr("course(s) · encaissé", "ride(s) · collected")} {fcfa(v.gross_fcfa)} {tr("· pour vous", "· for you")} {fcfa(v.owner_fcfa)} {tr("· entretien", "· maintenance")} {fcfa(v.maintenance_fcfa)} {tr("· marge", "· margin")} <b>{fcfa(Number(v.owner_fcfa) - Number(v.maintenance_fcfa))}</b></p>
                {v.assignment_id ? (
                  <form action={endAssignment} className="flex flex-wrap items-center gap-2"><input type="hidden" name="id" value={v.assignment_id} /><span>{v.assignment_status === "proposee" ? tr("Proposé à", "Offered to") : tr("Conduit par", "Driven by")} <b>{v.driver_name}</b>{tr(", part", ", share")} {v.driver_share} %</span><button className="font-semibold underline" type="submit">{v.assignment_status === "proposee" ? tr("Annuler la proposition", "Cancel the offer") : tr("Retirer ce chauffeur", "Remove this driver")}</button></form>
                ) : (
                  <form action={assignVehicle} className="flex flex-wrap items-center gap-2"><input type="hidden" name="vehicle" value={v.id} />
                    <input name="email" type="email" required aria-label={tr("E-mail du chauffeur", "Driver's e-mail")} placeholder={tr("E-mail du chauffeur", "Driver's e-mail")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />
                    <label>{tr("Sa part", "Their share")} <input name="share" type="number" required min={0} max={100} defaultValue={30} className="w-16 rounded border px-2 py-2" /> %</label>
                    <button className="rounded bg-amber px-3 py-2 font-bold text-navy" type="submit">{tr("Proposer", "Offer")}</button>
                  </form>
                )}
                <form action={pauseVehicle}><input type="hidden" name="vehicle" value={v.id} /><button name="paused" value={v.paused ? "non" : "oui"} className="font-semibold underline">{v.paused ? tr("Remettre en service", "Put back in service") : tr("Immobiliser (panne, entretien)", "Take out of service (breakdown, maintenance)")}</button></form>
                <VehicleDocuments vehicleId={v.id} docs={docs} />
              </div>
            ))}
            <form action={addFleetVehicle} className="flex flex-wrap gap-2 rounded-xl bg-white p-4 shadow-sm">
              <input name="plate" required aria-label={tr("Plaque", "Number plate")} placeholder={tr("Plaque", "Number plate")} className="rounded border px-2 py-2" />
              <input name="model" required aria-label={tr("Modèle", "Model")} placeholder={tr("Modèle", "Model")} className="rounded border px-2 py-2" />
              <select name="category" aria-label={tr("Catégorie", "Category")} className="rounded border px-2 py-2">{Object.entries(VTC_CATEGORY_LABELS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
              <input name="seats" type="number" min={2} max={9} defaultValue={4} aria-label={tr("Places", "Seats")} className="w-16 rounded border px-2 py-2" />
              <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Ajouter un véhicule", "Add a vehicle")}</button>
            </form>
            <p className="text-xs text-navy/70">{tr("La part du chauffeur se calcule sur chaque course après la commission Transvia de 8 %. Chacun est payé sur son Wallet à la fin de la course. Le chauffeur doit avoir le rôle Chauffeur VTC et accepter votre proposition.", "The driver's share is calculated on each ride after Transvia's 8% commission. Everyone is paid to their own Wallet at the end of the ride. The driver must have the VTC driver role and accept your offer.")}</p>
          </section>

          <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">{tr("Mes chauffeurs", "My drivers")}</h2>
            {drivers.length === 0 && <p>{tr("Aucun chauffeur affecté.", "No driver assigned.")}</p>}
            {drivers.map((d) => (
              <div key={d.driver_id} className="border-t pt-2">
                <p><b>{d.full_name}</b>{d.phone ? <> · <a href={`tel:${d.phone}`} className="underline">{d.phone}</a></> : ""} · {d.plates ?? tr("plus affecté", "no longer assigned")}</p>
                <p>{d.rides} {tr("course(s) ·", "ride(s) ·")} {d.stars ? `${d.stars} ★ (${d.ratings} ${tr("avis)", "reviews)")}` : tr("pas encore d'avis", "no review yet")} · {d.drops} {tr("désistement(s) · payé", "withdrawal(s) · paid")} {fcfa(d.net_fcfa)}{d.drops > 0 && d.drops * 10 > d.rides + d.drops ? <b className="text-red-700"> {tr("· à surveiller", "· to watch")}</b> : ""}</p>
              </div>
            ))}
          </section>

          {cars.length > 0 && (
            <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
              <h2 className="text-base font-bold">{tr("Entretien", "Maintenance")}</h2>
              {todo.map((m) => (
                <div key={m.id} className="space-y-1 border-t pt-2">
                  <p><b>{m.plate}</b> · {tx(VTC_MAINT_LABELS[m.kind])} · {m.due_on < today ? <b className="text-red-700">{tr("en retard depuis le", "overdue since")} {fmtDay(m.due_on)}</b> : <>{tr("prévu le", "planned on")} {fmtDay(m.due_on)}</>}{m.note ? ` · ${m.note}` : ""}</p>
                  <div className="flex flex-wrap items-center gap-2">
                    <form action={doneMaintenance} className="flex flex-wrap items-center gap-2"><input type="hidden" name="id" value={m.id} /><input name="done" type="date" required max={today} defaultValue={today} aria-label={tr("Fait le", "Done on")} className="rounded border px-2 py-1" /><label>{tr("Coût", "Cost")} <input name="cost" type="number" required min={0} max={50000000} defaultValue={m.cost_fcfa} className="w-28 rounded border px-2 py-1" /> FCFA</label><button className="rounded bg-green-700 px-3 py-1 font-bold text-white" type="submit">{tr("Effectué", "Done")}</button></form>
                    <form action={deleteMaintenance}><input type="hidden" name="id" value={m.id} /><button className="font-semibold underline" type="submit">{tr("Supprimer", "Delete")}</button></form>
                  </div>
                </div>
              ))}
              <form action={addMaintenance} className="flex flex-wrap items-center gap-2 border-t pt-3">
                <select name="vehicle" aria-label={tr("Véhicule", "Vehicle")} className="rounded border px-2 py-2">{cars.map((v) => <option key={v.id} value={v.id}>{v.plate}</option>)}</select>
                <select name="kind" aria-label={tr("Type d'entretien", "Type of maintenance")} className="rounded border px-2 py-2">{Object.entries(VTC_MAINT_LABELS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
                <label>{tr("Prévu le", "Planned on")} <input name="due" type="date" required className="rounded border px-2 py-2" /></label>
                <input name="cost" type="number" min={0} max={50000000} aria-label={tr("Coût estimé en FCFA", "Estimated cost in FCFA")} placeholder={tr("Coût estimé", "Estimated cost")} className="w-32 rounded border px-2 py-2" />
                <input name="note" maxLength={200} aria-label={tr("Garage, note", "Garage, note")} placeholder={tr("Garage, note", "Garage, note")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />
                <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Programmer", "Schedule")}</button>
              </form>
              {done.length > 0 && (
                <details><summary className="cursor-pointer font-semibold">{tr("Entretiens effectués (", "Maintenance done (")}{done.length})</summary>
                  {done.map((m) => <div key={m.id} className="flex flex-wrap items-center justify-between gap-2 border-t py-1"><span>{fmtDay(m.done_on!)} · {m.plate} · {tx(VTC_MAINT_LABELS[m.kind])} · {fcfa(m.cost_fcfa)}{m.note ? ` · ${m.note}` : ""}</span><form action={deleteMaintenance}><input type="hidden" name="id" value={m.id} /><button className="text-xs underline" type="submit">{tr("Supprimer", "Delete")}</button></form></div>)}
                </details>
              )}
            </section>
          )}
        </>
      )}
    </div>
  );
}
