import type { Metadata } from "next";
import Link from "next/link";
import DayChart from "@/components/DayChart";
import PeriodForm from "@/components/PeriodForm";
import { getTr } from "@/lib/langue";
import { LOCALES } from "@/lib/langs";
import { dayPlus } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { blockDates, unblockDates } from "../../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Tableau de bord du loueur — Transvia Africa" };

type Car = { id: string; model: string; plate: string; status: string; days_rented: number; days_open: number; net: number; kept: number; trips: number; stars: number | null; ratings: number };
type Slot = { vehicle_id: string; start_date: string; end_date: string; state: string; label: string; block: string | null };
type Board = { net: number; kept: number; commission: number; before: number; coming: number; asked: number; accepted: number; refused: number; expired: number; months: { month: string; value: number }[]; cars: Car[]; calendar: Slot[] };

const isDay = (d?: string) => /^\d{4}-\d{2}-\d{2}$/.test(d ?? "") && !Number.isNaN(Date.parse(d!));
const DAYS = 35;
// Une lettre en plus de la couleur : le calendrier reste lisible sans distinguer les couleurs.
const STATES: Record<string, { mark: string; tone: string; fr: string; en: string }> = {
  loue: { mark: "L", tone: "bg-navy text-white", fr: "Loué ou réservé", en: "Rented or booked" },
  demandee: { mark: "?", tone: "bg-amber text-navy", fr: "Demande à traiter", en: "Request to answer" },
  bloque: { mark: "×", tone: "bg-navy/20 text-navy", fr: "Bloqué par vous", en: "Blocked by you" },
};
const stateOf = (s: string) => (s === "demandee" || s === "bloque" ? s : "loue");

export default async function RentalBoardPage({ searchParams }: { searchParams: { du?: string; au?: string; ok?: string; error?: string } }) {
  const { lang, tr, tx, fmtDay, fcfa } = getTr();
  const today = dayPlus(0);
  const from = isDay(searchParams.du) ? searchParams.du! : dayPlus(-29), to = isDay(searchParams.au) ? searchParams.au! : today;
  const { data, error } = await createClient().rpc("rental_dashboard", { p_from: from, p_to: to });
  const b = data as Board | null;
  const box = "rounded-xl bg-white p-4 text-sm shadow-sm", field = "rounded border px-2 py-2";
  const keep = <><input type="hidden" name="du" value={from} /><input type="hidden" name="au" value={to} /></>;
  const cars = b?.cars ?? [], live = cars.filter((c) => c.status !== "retiree");
  const total = (b?.net ?? 0) + (b?.kept ?? 0), answered = (b?.accepted ?? 0) + (b?.refused ?? 0) + (b?.expired ?? 0);
  const rented = cars.reduce((n, c) => n + c.days_rented, 0), open = cars.reduce((n, c) => n + c.days_open, 0);
  const rate = (a: number, of: number) => (of > 0 ? `${Math.min(100, Math.round((a / of) * 100))} %` : "—");
  const days = Array.from({ length: DAYS }, (_, i) => dayPlus(i));
  const blocks = (b?.calendar ?? []).filter((s) => s.block);
  const car = (id: string) => cars.find((c) => c.id === id);
  const at = (d: string, o: Intl.DateTimeFormatOptions) => new Date(`${d}T00:00:00Z`).toLocaleDateString(LOCALES[lang], { timeZone: "UTC", ...o });
  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{tr("Tableau de bord du loueur", "Owner dashboard")}</h1>
        <Link href="/location/loueur" className="text-sm font-semibold underline">{tr("Espace loueur", "Owner space")}</Link>
      </div>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <PeriodForm path="/location/loueur/tableau" from={from} to={to} />
      {(error || !b) && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{error?.code === "P0001" ? tx(error.message) : tr("Le tableau n'a pas pu être chargé : réessayez.", "The dashboard could not be loaded: try again.")}</p>}
      {b && cars.length === 0 && <p className={box}>{tr("Aucun véhicule pour le moment. Publiez votre première annonce depuis l'espace loueur.", "No vehicle yet. Publish your first listing from the owner space.")}</p>}
      {b && cars.length > 0 && (
        <>
          <section className={`${box} space-y-3`}>
            <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
              {[
                [tr("Reçu sur la période", "Received over the period"), fcfa(total), b.before > 0 ? `${tr("période d'avant :", "period before:")} ${fcfa(b.before)}` : ""],
                [tr("Dont dédommagements", "Of which compensation"), fcfa(b.kept), ""],
                [tr("Commission Transvia", "Transvia commission"), fcfa(b.commission), ""],
                [tr("À venir", "To come"), fcfa(b.coming), tr("locations acceptées ou en cours", "accepted or current rentals")],
                [tr("Occupation", "Days in use"), rate(rented, open), `${rented} ${tr("jour(s) loué(s) sur", "day(s) rented out of")} ${open}`],
                [tr("Demandes acceptées", "Requests accepted"), rate(b.accepted, answered), `${b.refused} ${tr("refusée(s),", "declined,")} ${b.expired} ${tr("sans réponse", "unanswered")}`],
              ].map(([l, v, n]) => <div key={l} className="rounded bg-sand p-2"><p className="text-xs">{l}</p><p className="text-lg font-extrabold">{v}</p>{n && <p className="text-xs text-navy/70">{n}</p>}</div>)}
            </div>
            <p className="text-xs text-navy/70">{tr("L'argent compte le jour où la location se termine. L'occupation compte les jours jusqu'à aujourd'hui, sans ceux que vous avez bloqués.", "Money counts on the day the rental ends. Days in use are counted up to today, without the ones you blocked.")}</p>
          </section>

          <DayChart title={tr("Reçu par mois, 12 derniers mois", "Received per month, last 12 months")} unit="FCFA" points={b.months.map((m) => ({ label: at(`${m.month}-01`, { month: "short" }), value: m.value, note: m.month.slice(0, 4) }))} />

          <section className={`${box} space-y-2`}>
            <h2 className="text-base font-bold">{tr("Par véhicule", "By vehicle")}</h2>
            {cars.map((c) => (
              <div key={c.id} className="flex flex-wrap items-baseline justify-between gap-x-3 border-t pt-2">
                <p className="min-w-0"><b>{c.model}</b> · {c.plate}{c.status === "retiree" ? ` · ${tr("annonce retirée", "listing removed")}` : ""}<span className="block text-navy/70">{c.trips} {tr("location(s) terminée(s)", "rental(s) completed")} · {tr("occupé", "in use")} {rate(c.days_rented, c.days_open)} ({c.days_rented} / {c.days_open} {tr("j", "d.")}) · {c.stars ? `${c.stars} ★ (${c.ratings})` : tr("pas encore d'avis", "no review yet")}</span></p>
                <b className="tabular-nums">{fcfa(c.net + c.kept)}</b>
              </div>
            ))}
          </section>

          {live.length > 0 && (
            <section id="calendrier" className={`${box} space-y-3`}>
              <h2 className="text-base font-bold">{tr("Calendrier des 5 prochaines semaines", "Calendar for the next 5 weeks")}</h2>
              <p className="flex flex-wrap gap-x-4 gap-y-1">{Object.entries(STATES).map(([k, s]) => <span key={k} className="flex items-center gap-1"><span className={`grid h-5 w-5 place-items-center rounded text-xs font-bold ${s.tone}`}>{s.mark}</span>{tr(s.fr, s.en)}</span>)}</p>
              {live.map((c) => {
                const mine = b.calendar.filter((s) => s.vehicle_id === c.id);
                const slot = (d: string) => mine.find((s) => s.start_date <= d && s.end_date >= d);
                const busy = mine.filter((s) => s.start_date <= days[DAYS - 1]);
                return (
                  <div key={c.id} className="space-y-1 border-t pt-2">
                    <p className="font-semibold">{c.model} · {c.plate}</p>
                    <div className="grid grid-cols-7 gap-1 sm:max-w-md" aria-hidden="true">
                      {days.slice(0, 7).map((d) => <span key={d} className="text-center text-xs text-navy/70">{at(d, { weekday: lang === "ar" ? "narrow" : "short" })}</span>)}
                      {days.map((d, i) => { const s = slot(d), k = s && STATES[stateOf(s.state)]; return <span key={d} className={`rounded py-1 text-center text-xs tabular-nums ${k ? `font-bold ${k.tone}` : "bg-sand"}`}>{Number(d.slice(8))}{i === 0 || d.endsWith("-01") ? ` ${at(d, { month: "short" })}` : ""}{k ? ` ${k.mark}` : ""}</span>; })}
                    </div>
                    {busy.length === 0 ? <p className="text-navy/70">{tr("Libre sur toute la période.", "Free for the whole period.")}</p> : <ul>{busy.map((s, i) => { const k = STATES[stateOf(s.state)]; return <li key={i}>{fmtDay(s.start_date)}{s.end_date !== s.start_date ? ` → ${fmtDay(s.end_date)}` : ""} : {tr(k.fr, k.en)}{s.label ? ` · ${s.label}` : ""}</li>; })}</ul>}
                  </div>
                );
              })}
            </section>
          )}

          {live.length > 0 && (
            <section className={`${box} space-y-3`}>
              <h2 className="text-base font-bold">{tr("Bloquer des dates", "Block dates")}</h2>
              <p>{tr("Vous gardez le véhicule pour vous, ou il est en réparation ? Il disparaît de la recherche pour ces dates.", "Keeping the vehicle for yourself, or having it repaired? It disappears from the search for these dates.")}</p>
              <form action={blockDates} className="flex flex-wrap items-end gap-2">{keep}
                <label>{tr("Véhicule", "Vehicle")}<select name="vehicle" className={`${field} mt-1 block`}>{live.map((c) => <option key={c.id} value={c.id}>{c.model} · {c.plate}</option>)}</select></label>
                <label>{tr("Du", "First day")}<input name="start" type="date" required min={today} max={dayPlus(365)} className={`${field} mt-1 block`} /></label>
                <label>{tr("au (inclus)", "to (included)")}<input name="end" type="date" min={today} max={dayPlus(365)} className={`${field} mt-1 block`} /></label>
                <label>{tr("Raison (facultatif)", "Reason (optional)")}<input name="note" maxLength={80} className={`${field} mt-1 block`} /></label>
                <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Bloquer", "Block")}</button>
              </form>
              {blocks.map((s) => (
                <form key={s.block} action={unblockDates} className="flex flex-wrap items-center justify-between gap-2 border-t pt-2">{keep}<input type="hidden" name="block" value={s.block!} />
                  <span><b>{car(s.vehicle_id)?.model}</b> · {car(s.vehicle_id)?.plate} · {fmtDay(s.start_date)} {tr("au", "to")} {fmtDay(s.end_date)}{s.label ? ` · ${s.label}` : ""}</span>
                  <button className="font-semibold underline" type="submit">{tr("Libérer ces dates", "Free these dates")}</button>
                </form>
              ))}
            </section>
          )}
        </>
      )}
    </div>
  );
}
