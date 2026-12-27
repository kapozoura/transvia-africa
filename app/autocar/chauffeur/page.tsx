import { getTr } from "@/lib/langue";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { BUS_DEPARTURE_LABELS } from "@/lib/roles";
import { boardTicket, completeDeparture, reportDelay, startDeparture } from "../actions";

export const dynamic = "force-dynamic";

type Row = { booking_ref: string; seat_no: number; passenger_name: string; passenger_phone: string | null; baggage_extra: number; boarded_at: string | null };
type Dep = { id: string; origin: string; destination: string; departs_at: string; status: string; delay_min: number };

export default async function ChauffeurPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDate } = getTr();
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const { data: space } = await supabase.rpc("bus_my_space");
  const company = ((space ?? []) as { id: string }[])[0]?.id;
  const [{ data: open }, { data: past }] = await Promise.all([
    supabase.from("bus_departures").select("id, origin, destination, departs_at, status, delay_min")
      .or(company ? `driver_id.eq.${user!.id},company_id.eq.${company}` : `driver_id.eq.${user!.id}`).in("status", ["programme", "en_route"]).order("departs_at").limit(10),
    supabase.from("bus_departures").select("id, origin, destination, departs_at, status, delay_min").eq("driver_id", user!.id).eq("status", "termine").order("departs_at", { ascending: false }).limit(10),
  ]);
  const deps = (open ?? []) as Dep[];
  const lists = await Promise.all(deps.map(async (d) => ((await supabase.rpc("bus_manifest", { p_departure: d.id })).data ?? []) as Row[]));
  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{tr("Départs et embarquement", "Departures and boarding")}</h1>
        <Link href="/autocar/controle" className="rounded bg-amber px-4 py-2 font-bold text-navy">{tr("Scanner un billet", "Scan a ticket")}</Link>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {deps.length === 0 && <p className="text-sm text-navy/60">{tr("Aucun départ à venir. Votre compagnie doit vous rattacher (avec l'e-mail de ce compte), puis vous affecter à un départ.", "No upcoming departure. Your company must add you (with this account's e-mail), then assign you to a departure.")}</p>}
      {deps.map((d, i) => {
        const rows = lists[i];
        return (
          <section key={d.id} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
            <p className="font-bold">{d.origin} → {d.destination} <span className="text-xs font-normal">({tx(BUS_DEPARTURE_LABELS[d.status])})</span></p>
            <p className="text-sm text-navy/70">{fmtDate(d.departs_at)}{d.delay_min > 0 ? ` ${tr("· retard +", "· delay +")}${d.delay_min} min` : ""} · {rows.filter((r) => r.boarded_at).length}/{rows.length} {tr("embarqué(s)", "boarded")}</p>
            {rows.length > 0 && (
              <details open={rows.length <= 12}>
                <summary className="cursor-pointer text-sm font-semibold">{tr("Liste des voyageurs", "Passenger list")}</summary>
                <ul className="divide-y text-sm">
                  {rows.map((r) => (
                    <li key={r.seat_no} className="flex justify-between gap-2 py-1">
                      <span>{tr("Siège", "Seat")} {r.seat_no} — {r.passenger_name}{r.passenger_phone ? ` — ${r.passenger_phone}` : ""} <span className="text-xs text-navy/50">{r.booking_ref}{r.baggage_extra > 0 ? `, ${r.baggage_extra} ${tr("bagage(s) en plus", "extra bag(s)")}` : ""}</span></span>
                      <em className={`shrink-0 text-xs ${r.boarded_at ? "font-bold text-green-700" : ""}`}>{r.boarded_at ? tr("Embarqué", "Boarded") : tr("Attendu", "Expected")}</em>
                    </li>
                  ))}
                </ul>
              </details>
            )}
            {d.status === "programme" && (
              <>
                <form action={boardTicket} className="flex flex-wrap gap-2">
                  <input type="hidden" name="departure" value={d.id} />
                  <input name="ref" required aria-label={tr("Référence du billet", "Ticket reference")} placeholder={tr("Référence TVB-…", "Reference TVB-…")} className="min-w-0 flex-1 rounded border px-2 py-2" />
                  <button className="rounded bg-green-600 px-3 py-2 font-bold text-white" type="submit">{tr("Embarquer tout le billet", "Board the whole ticket")}</button>
                </form>
                <form action={reportDelay} className="flex flex-wrap items-center gap-2 text-sm">
                  <input type="hidden" name="departure" value={d.id} />
                  <input name="minutes" type="number" min={0} max={240} defaultValue={15} aria-label={tr("Retard en minutes", "Delay in minutes")} className="w-20 rounded border px-2 py-2" /> min
                  <button className="rounded border px-3 py-2 font-bold" type="submit">{tr("Signaler un retard", "Report a delay")}</button>
                </form>
                <form action={startDeparture}><input type="hidden" name="departure" value={d.id} />
                  <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Démarrer le trajet", "Start the trip")}</button></form>
              </>
            )}
            {d.status === "en_route" && (
              <form action={completeDeparture}><input type="hidden" name="departure" value={d.id} />
                <button className="rounded bg-green-600 px-4 py-2 font-bold text-white" type="submit">{tr("Arrivée à destination", "Arrived at destination")}</button></form>
            )}
          </section>
        );
      })}
      {(past ?? []).length > 0 && (
        <section className="rounded-xl bg-white p-4 text-sm shadow-sm"><h2 className="font-bold">{tr("Mes derniers trajets conduits", "My latest trips driven")}</h2>
          <ul className="divide-y">{(past as Dep[]).map((d) => <li key={d.id} className="py-1">{fmtDate(d.departs_at)} · {d.origin} → {d.destination}{d.delay_min > 0 ? ` ${tr("· retard", "· delay")} ${d.delay_min} min` : ""}</li>)}</ul></section>
      )}
    </div>
  );
}
