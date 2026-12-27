import type { Metadata } from "next";
import Link from "next/link";
import AutoRefresh from "@/components/AutoRefresh";
import { LEG_STATUS, VEHICLES } from "@/lib/colis";
import { getTr } from "@/lib/langue";
import { dayPlus } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { assignRound, dropFromRound, moveInRound, releaseLeg, removeStaff, saveStaff, sortRound, staffActive } from "../actions";
import CityOptions from "@/components/CityOptions";
import { cityNames, getPlaces } from "@/lib/pays";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Tournées des coursiers — Transvia Africa" };

type Staff = { id: string; full_name: string; phone: string | null; city: string; vehicle: string; plate: string; active: boolean; problem: string | null; open: number; done: number; failed: number; slotted: number; on_time: number };
type Open = { id: string; ref: string; kind: string; mode: string; city: string; zone: string; address: string; slot_at: string | null; departs_at: string; trip: string; weight_kg: number; fragile: boolean; kept_until: string | null; net_fcfa: number | null };
type Stop = { id: string; courier_id: string; ref: string; kind: string; mode: string; status: string; zone: string; address: string; contact_name: string; contact_phone: string; slot_at: string | null; round_day: string; weight_kg: number; attempts: number; last_failure: string | null; done_at: string | null };

// La gare prépare les tournées de ses coursiers salariés.
export default async function RoundsPage({ searchParams }: { searchParams: { jour?: string; ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fmtDay, fmtSlot, fcfa } = getTr();
  const supabase = createClient();
  const places = await getPlaces();
  const today = dayPlus(0);
  const day = /^\d{4}-\d{2}-\d{2}$/.test(searchParams.jour ?? "") ? searchParams.jour! : today;
  const [{ data: spaces }, { data: staffRows }, { data: openRows }, { data: stopRows }] = await Promise.all([
    supabase.rpc("bus_my_space"), supabase.rpc("colis_staff_list"), supabase.rpc("colis_round_open"), supabase.rpc("colis_round_list", { p_day: day }),
  ]);
  const space = ((spaces ?? []) as { id: string; name: string; my_role: string }[])[0];
  const manager = space && space.my_role !== "gare";
  const staff = (staffRows ?? []) as Staff[], open = (openRows ?? []) as Open[], stops = (stopRows ?? []) as Stop[];
  const ready = staff.filter((s) => s.active && !s.problem);
  const cities = cityNames(places).filter((c) => staff.some((s) => s.city === c));
  const box = "space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm", field = "rounded border px-2 py-2";
  const what = (k: string) => (k === "collecte" ? tr("Collecte", "Collection") : tr("Livraison", "Delivery"));
  const live = (s: Stop) => ["prise", "recupere", "retour"].includes(s.status);
  const hidden = <input type="hidden" name="day" value={day} />;

  return (
    <div className="space-y-5">
      {space && <AutoRefresh seconds={30} />}
      <div className="flex flex-wrap items-center justify-between gap-2"><h1 className="text-2xl font-extrabold">{tr("Tournées des coursiers", "Courier rounds")}</h1><Link href="/colis/gare" className="text-sm font-semibold underline">{tr("Colis en gare", "Parcels at the station")}</Link></div>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {!space && <p className={box}>{tr("Cette page est réservée à l'équipe d'une compagnie d'autocar.", "This page is for the team of a coach company.")}</p>}
      {space && staff.length === 0 && <p className={box}>{manager ? tr("Aucun coursier salarié. Ajoutez le premier ci-dessous : les colis de vos autocars dans sa ville vous seront alors réservés pendant 2 heures, avant d'être proposés aux coursiers indépendants.", "No employed courier. Add the first one below: parcels from your coaches in their city will then be kept for you for 2 hours, before being offered to independent couriers.") : tr("Aucun coursier salarié. Le propriétaire ou un gestionnaire peut en ajouter.", "No employed courier. The owner or a manager can add one.")}</p>}

      {staff.length > 0 && cities.map((city) => {
        const rows = open.filter((o) => o.city === city), able = ready.filter((s) => s.city === city);
        return (
          <section key={city} className={box}>
            <h2 className="text-base font-bold">{tr("À mettre en tournée à", "To put in a round in")} {city} ({rows.length})</h2>
            {rows.length === 0 && <p className="text-navy/70">{tr("Rien à affecter pour le moment.", "Nothing to assign for now.")}</p>}
            {rows.length > 0 && (
              <>
                <form id={`t-${city}`} action={assignRound} className="flex flex-wrap items-end gap-2">
                  <label>{tr("Coursier", "Courier")}<select name="courier" required className={`${field} mt-1 block`}>{able.map((s) => <option key={s.id} value={s.id}>{s.full_name || tr("Sans nom", "No name")} · {tx(VEHICLES[s.vehicle])}</option>)}</select></label>
                  <label>{tr("Jour, sans créneau", "Day, if no time slot")}<input name="day" type="date" min={today} max={dayPlus(7)} defaultValue={day < today ? today : day} className={`${field} mt-1 block`} /></label>
                  <button disabled={able.length === 0} className="rounded bg-amber px-4 py-2 font-bold text-navy disabled:opacity-40" type="submit">{tr("Ajouter à la tournée", "Add to the round")}</button>
                  {able.length === 0 && <span className="text-xs text-red-700">{tr("Aucun coursier prêt dans cette ville.", "No courier ready in this city.")}</span>}
                </form>
                <p className="text-xs text-navy/70">{tr("Cochez les colis, choisissez le coursier. Le créneau choisi par le client décide du jour.", "Tick the parcels, choose the courier. The time slot chosen by the customer decides the day.")}</p>
                <ul className="divide-y">
                  {rows.map((o) => (
                    <li key={o.id} className="space-y-1 py-2">
                      <label className="flex gap-2"><input type="checkbox" name="leg" value={o.id} form={`t-${city}`} className="mt-1 shrink-0 self-start" />
                        <span><b>{what(o.kind)} · {o.ref}</b> · {o.weight_kg} kg{o.fragile ? " · fragile" : ""}{o.net_fcfa !== null ? ` · ${fcfa(o.net_fcfa)}` : ""}<br />{o.zone}, {o.address}<br />
                          <span className="text-navy/70">{o.slot_at ? `${tr("Créneau :", "Time slot:")} ${fmtSlot(o.slot_at)}` : o.kind === "collecte" ? `${tr("avant", "before")} ${fmtDate(o.departs_at)}` : tr("dès que possible", "as soon as possible")} · {o.trip}</span></span></label>
                      {o.kept_until ? <form action={releaseLeg} className="flex flex-wrap gap-x-2 ps-6 text-xs"><input type="hidden" name="leg" value={o.id} />{hidden}{tr("Réservé pour vous jusqu'au", "Kept for you until")} {fmtDate(o.kept_until)}<button className="font-semibold underline" type="submit">{tr("Laisser aux indépendants", "Leave it to independents")}</button></form> : <span className="block ps-6 text-xs text-navy/70">{tr("Aussi proposé aux indépendants", "Also offered to independents")}</span>}
                    </li>
                  ))}
                </ul>
              </>
            )}
          </section>
        );
      })}

      {staff.length > 0 && (
        <section className="space-y-3">
          <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="font-bold">{tr("Tournées du", "Rounds of")} {fmtDay(day)}</h2>
            <form action="/colis/tournees" className="flex gap-2 text-sm"><input name="jour" type="date" defaultValue={day} aria-label={tr("Jour", "Day")} className={field} /><button className="rounded border border-navy px-3 py-2 font-bold" type="submit">{tr("Voir", "Show")}</button></form></div>
          {staff.map((s) => {
            const list = stops.filter((x) => x.courier_id === s.id);
            if (list.length === 0) return null;
            const left = list.filter(live), kg = left.reduce((n, x) => n + Number(x.weight_kg), 0);
            return (
              <div key={s.id} className={box}>
                <div className="flex flex-wrap items-center justify-between gap-2"><p className="text-base font-bold">{s.full_name || tr("Sans nom", "No name")} <span className="text-sm font-normal">· {list.length - left.length}/{list.length} {tr("fait(s)", "done")} · {kg.toLocaleString("fr-FR")} kg</span></p>
                  {left.length > 1 && <form action={sortRound}>{hidden}<input type="hidden" name="courier" value={s.id} /><button className="font-semibold underline" type="submit">{tr("Classer par créneau", "Sort by time slot")}</button></form>}</div>
                <ol className="divide-y">
                  {list.map((x) => (
                    <li key={x.id} className="flex flex-wrap items-start justify-between gap-2 py-2">
                      <span className="min-w-0 flex-1"><b>{what(x.kind)} · {x.ref}</b> · <span className={x.status === "terminee" ? "font-semibold text-green-700" : x.status === "echouee" || x.status === "retour" ? "font-semibold text-red-700" : ""}>{x.status === "prise" ? tr("à faire", "to do") : tx(LEG_STATUS[x.status])}</span>{x.done_at ? ` · ${fmtDate(x.done_at)}` : ""}{x.round_day < day ? <b className="text-red-700"> · {tr("en retard depuis le", "overdue since")} {fmtDay(x.round_day)}</b> : null}<br />
                        {x.mode === "relais" ? tr("Point relais", "Pick-up point") : x.contact_name}, {x.zone}, {x.address} · <a href={`tel:${x.contact_phone}`} className="underline">{x.contact_phone}</a>{x.slot_at ? <><br />{tr("Créneau :", "Time slot:")} {fmtSlot(x.slot_at)}</> : null}{x.last_failure ? <><br />{tr("Passage", "Attempt")} {x.attempts} : {tx(x.last_failure)}</> : null}</span>
                      {live(x) && <form action={moveInRound} className="flex gap-1">{hidden}<input type="hidden" name="leg" value={x.id} /><button name="way" value="haut" aria-label={`${tr("Monter", "Move up")} ${x.ref}`} className="rounded border px-3 py-1 font-bold">↑</button><button name="way" value="bas" aria-label={`${tr("Descendre", "Move down")} ${x.ref}`} className="rounded border px-3 py-1 font-bold">↓</button></form>}
                      {x.status === "prise" && <form action={dropFromRound}>{hidden}<input type="hidden" name="leg" value={x.id} /><button className="py-1 font-semibold underline" type="submit">{tr("Retirer", "Remove")}</button></form>}
                    </li>
                  ))}
                </ol>
              </div>
            );
          })}
          {stops.length === 0 && <p className="text-sm text-navy/70">{tr("Aucune tournée ce jour-là.", "No round that day.")}</p>}
        </section>
      )}

      {space && (staff.length > 0 || manager) && (
        <section className={box}>
          <h2 className="text-base font-bold">{tr("Mes coursiers salariés, sur 30 jours", "My employed couriers, over 30 days")}</h2>
          {staff.map((s) => (
            <div key={s.id} className="space-y-2 border-t pt-2">
              <p><b>{s.full_name || tr("Sans nom", "No name")}</b>{s.phone ? ` · ${s.phone}` : ""} · {s.city} · {tx(VEHICLES[s.vehicle])} · {s.plate}{s.active ? "" : ` · ${tr("en congé", "on leave")}`}<br />
                {s.done} {tr("colis menés à bien", "parcels completed")}{s.failed > 0 ? `, ${s.failed} ${tr("non livré(s)", "not delivered")}` : ""}{s.slotted > 0 ? `, ${Math.round((s.on_time / s.slotted) * 100)} % ${tr("à l'heure", "on time")}` : ""} · {s.open} {tr("en cours", "under way")}</p>
              {s.problem && <p className="font-semibold text-red-700">{tx(s.problem)} : {tr("le rôle Coursier doit être actif pour recevoir une tournée.", "the Courier role must be active to receive a round.")}</p>}
              {manager && (
                <details><summary className="cursor-pointer font-semibold underline">{tr("Modifier", "Change")}</summary>
                  <form action={saveStaff} className="mt-2 flex flex-wrap gap-2">{hidden}<input type="hidden" name="person" value={s.id} />
                    <select name="city" defaultValue={s.city} aria-label={tr("Ville", "City")} className={field}><CityOptions places={places} /></select>
                    <select name="vehicle" defaultValue={s.vehicle} aria-label={tr("Véhicule", "Vehicle")} className={field}>{Object.entries(VEHICLES).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
                    <input name="plate" required minLength={3} maxLength={20} defaultValue={s.plate} aria-label={tr("Plaque", "Number plate")} className={`${field} w-32`} />
                    <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button></form>
                  <div className="mt-2 flex gap-4"><form action={staffActive}>{hidden}<input type="hidden" name="person" value={s.id} /><button name="active" value={s.active ? "non" : "oui"} className="font-semibold underline">{s.active ? tr("Mettre en congé", "Put on leave") : tr("De retour", "Back at work")}</button></form>
                    <form action={removeStaff}>{hidden}<input type="hidden" name="person" value={s.id} /><button className="font-semibold text-red-700 underline" type="submit">{tr("Retirer de l'équipe", "Remove from the team")}</button></form></div>
                </details>
              )}
            </div>
          ))}
          {manager && (
            <form action={saveStaff} className="flex flex-wrap gap-2 border-t pt-3">{hidden}
              <input name="email" type="email" required aria-label={tr("E-mail de la personne", "Person's e-mail")} placeholder={tr("E-mail de son compte Transvia", "E-mail of their Transvia account")} className={`${field} w-full`} />
              <select name="city" aria-label={tr("Ville", "City")} className={field}><CityOptions places={places} /></select>
              <select name="vehicle" aria-label={tr("Véhicule", "Vehicle")} className={field}>{Object.entries(VEHICLES).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
              <input name="plate" required minLength={3} maxLength={20} aria-label={tr("Plaque", "Number plate")} placeholder={tr("Plaque", "Number plate")} className={`${field} w-32`} />
              <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Ajouter un coursier", "Add a courier")}</button>
            </form>
          )}
          <p className="text-xs text-navy/70">{tr("Le prix des collectes et livraisons faites par vos coursiers arrive sur le Wallet de la compagnie, moins 12 % pour Transvia. Vos coursiers ne voient pas ces montants : vous les payez vous-même.", "The price of collections and deliveries made by your couriers goes to the company's Wallet, minus 12% for Transvia. Your couriers do not see these amounts: you pay them yourself.")}</p>
        </section>
      )}
    </div>
  );
}
