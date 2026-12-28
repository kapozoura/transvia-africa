import type { Metadata } from "next";
import Link from "next/link";
import PinField from "@/components/PinField";
import { getTr } from "@/lib/langue";
import { VTC_CATEGORY_LABELS, VTC_ZONES, dayPlus, routeText } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { createSeries, stopSeries } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "VTC qui se répète — Transvia Africa" };
type Series = { id: string; pickup: string; dropoff: string; stops: string[]; category: string; days: number[]; at_time: string; starts_on: string; ends_on: string; passenger_name: string | null; active: boolean; price_fcfa: number; booked: number; problem: string | null };

export default async function SeriesPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDay, fcfa } = getTr();
  const list = ((await createClient().rpc("vtc_series_list")).data ?? []) as Series[];
  const DAYS = tr("Lun,Mar,Mer,Jeu,Ven,Sam,Dim", "Mon,Tue,Wed,Thu,Fri,Sat,Sun").split(",");
  const field = "mt-1 block w-full rounded border px-2 py-2 font-normal";
  const zone = (n: string, l: string, v: string, none = false) => <label>{l}<select name={n} defaultValue={v} className={field}>{none && <option value="">{tr("Aucun", "None")}</option>}{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select></label>;
  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2"><h1 className="text-2xl font-extrabold">{tr("VTC qui se répète", "Repeating city ride")}</h1><Link href="/vtc" className="text-sm font-semibold underline">{tr("Mes courses", "My rides")}</Link></div>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {list.map((s) => (
        <section key={s.id} className={`space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm ${s.active ? "border-2 border-amber" : "opacity-70"}`}>
          <p className="text-base font-bold">{routeText(s)}</p>
          <p>{s.days.map((d) => DAYS[d - 1]).join(", ")} · <b>{s.at_time.slice(0, 5)}</b> · {tr("du", "from")} {fmtDay(s.starts_on)} {tr("au", "to")} {fmtDay(s.ends_on)}</p>
          <p>{tx(VTC_CATEGORY_LABELS[s.category])} · {fcfa(s.price_fcfa)} {tr("par course", "per ride")} · {s.booked} {tr("course(s) réservée(s) jusqu'ici", "ride(s) booked so far")}{s.passenger_name ? ` · ${tr("pour", "for")} ${s.passenger_name}` : ""}</p>
          {s.active && s.problem && <p className="rounded bg-red-50 p-2 font-semibold text-red-700">{tr("Prochaine course pas encore réservée :", "Next ride not booked yet:")} {tx(s.problem)}</p>}
          {s.active ? <form action={stopSeries} className="flex flex-wrap items-center gap-3"><input type="hidden" name="id" value={s.id} /><label><input type="checkbox" name="cancel" defaultChecked className="me-1" />{tr("Annuler aussi les courses déjà réservées", "Also cancel rides already booked")}</label><button className="rounded border border-red-600 px-3 py-2 font-bold text-red-700" type="submit">{tr("Arrêter", "Stop it")}</button></form> : <p className="font-semibold">{tr("Terminée ou arrêtée", "Ended or stopped")}</p>}
        </section>
      ))}
      <form action={createSeries} className="space-y-3 rounded-xl bg-white p-4 text-sm font-semibold shadow-sm">
        <h2 className="text-base font-bold">{tr("Programmer une course qui se répète", "Schedule a repeating ride")}</h2>
        <div className="grid grid-cols-2 gap-3">
          {zone("pickup", tr("Départ", "From"), "Yopougon")}{zone("dropoff", tr("Arrivée", "To"), "Plateau")}{zone("stop", tr("Arrêt (facultatif)", "Stop (optional)"), "", true)}
          <label>{tr("Catégorie", "Category")}<select name="category" defaultValue="standard" className={field}>{Object.entries(VTC_CATEGORY_LABELS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select></label>
          <label>{tr("Heure de prise en charge", "Pick-up time")}<input name="time" type="time" required defaultValue="07:30" className={field} /></label><span />
          <label>{tr("Du", "First day")}<input name="start" type="date" required min={dayPlus(0)} max={dayPlus(92)} defaultValue={dayPlus(1)} className={field} /></label>
          <label>{tr("Au", "until")}<input name="end" type="date" required min={dayPlus(0)} max={dayPlus(92)} defaultValue={dayPlus(29)} className={field} /></label>
        </div>
        <fieldset><legend>{tr("Jours", "Days")}</legend><div className="mt-1 flex flex-wrap gap-2">{DAYS.map((d, i) => <label key={d} className="cursor-pointer"><input type="checkbox" name="day" value={i + 1} defaultChecked={i < 5} className="peer sr-only" /><span className="block rounded border px-3 py-2 peer-checked:border-navy peer-checked:bg-navy peer-checked:text-white peer-focus-visible:ring-2 peer-focus-visible:ring-amber">{d}</span></label>)}</div></fieldset>
        <details><summary className="cursor-pointer underline">{tr("Pour un proche", "For someone else")}</summary><div className="mt-2 flex flex-wrap gap-2 font-normal"><input name="name" maxLength={60} aria-label={tr("Nom du proche", "Their name")} placeholder={tr("Nom du proche", "Their name")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" /><input name="phone" type="tel" maxLength={22} aria-label={tr("Téléphone du proche", "Their phone")} placeholder={tr("Téléphone du proche", "Their phone")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" /></div></details>
        <PinField />
        <button className="w-full rounded bg-amber px-4 py-3 font-bold text-navy" type="submit">{tr("Programmer", "Schedule")}</button>
        <p className="font-normal text-navy/70">{tr("Chaque course est réservée et payée par votre Wallet 48 heures avant. Gardez un solde suffisant : sinon nous vous prévenons et réessayons jusqu'à 45 minutes avant. Chaque course peut être annulée séparément.", "Each ride is booked and paid from your Wallet 48 hours before. Keep enough money in it: otherwise we notify you and try again until 45 minutes before. Each ride can be cancelled separately.")}</p>
      </form>
    </div>
  );
}
