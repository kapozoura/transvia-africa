import type { Metadata } from "next";
import Link from "next/link";
import BorderNote from "@/components/BorderNote";
import SeatMap from "@/components/SeatMap";
import StationNav, { NotStation } from "@/components/StationNav";
import type { BusInfo } from "@/lib/bus";
import { getTr } from "@/lib/langue";
import { dayPlus } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { findDesk, sellDesk } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Vente au guichet — Transvia Africa" };
type Dep = { id: string; origin: string; destination: string; departs_at: string; price_fcfa: number; status: string; delay_min: number; plate: string; seats: number; sold: number };
type Till = { who: string; tickets: number; seats: number; bags: number; cash_fcfa: number; fee_fcfa: number; cancelled: number };

export default async function DeskPage({ searchParams }: { searchParams: { d?: string; seat?: string | string[]; jour?: string; ok?: string; error?: string } }) {
  const { tr, fmtDate, fcfa } = getTr();
  const supabase = createClient();
  const space = (((await supabase.rpc("bus_my_space")).data ?? []) as { id: string }[])[0];
  if (!space) return <NotStation />;
  const day = /^20\d\d-\d\d-\d\d$/.test(searchParams.jour ?? "") && !Number.isNaN(Date.parse(searchParams.jour!)) ? searchParams.jour! : dayPlus(0);
  const card = "space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm", input = "rounded border px-3 py-2";

  let step: React.ReactNode;
  if (searchParams.d) {
    const [{ data: info }, { data: taken }, { data: line }] = await Promise.all([supabase.rpc("bus_departure_info", { p_departure: searchParams.d }), supabase.rpc("bus_taken_seats", { p_departure: searchParams.d }), supabase.from("bus_departures").select("intl").eq("id", searchParams.d).maybeSingle()]);
    const d = ((info ?? []) as BusInfo[])[0];
    const seats = [...new Set([searchParams.seat ?? []].flat().map(Number))].filter((n) => Number.isInteger(n) && n > 0 && d && n <= d.seats).sort((a, b) => a - b).slice(0, 10);
    const price = d ? seats.reduce((t, n) => t + d.price_fcfa + ([0, 3].includes((n - 1) % 4) ? 500 : 0), 0) : 0;
    step = !d ? <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tr("Départ introuvable.", "Departure not found.")}</p> : (
      <section className={card}>
        <h2 className="text-base font-bold">{d.origin} → {d.destination}, {fmtDate(d.departs_at)}{d.delay_min > 0 ? ` (+${d.delay_min} min)` : ""}</h2>
        {seats.length === 0 ? (
          <form className="space-y-3">
            <input type="hidden" name="d" value={d.id} />
            <p>{tr("Choisissez les sièges avec le voyageur (10 au plus).", "Choose the seats with the traveller (10 at most).")} {fcfa(d.price_fcfa)} {tr("par siège", "per seat")}.</p>
            <SeatMap seats={d.seats} taken={(taken ?? []) as number[]} />
            <button className="rounded bg-navy px-5 py-2 font-bold text-white" type="submit">{tr("Continuer", "Continue")}</button>
          </form>
        ) : (
          <form action={sellDesk} className="space-y-3">
            <input type="hidden" name="departure" value={d.id} />
            {seats.map((s, i) => (
              <fieldset key={s} className="flex flex-wrap items-center gap-2"><legend className="mb-1 font-semibold">{tr("Siège", "Seat")} {s}</legend><input type="hidden" name="seat" value={s} />
                <input name={`name_${i + 1}`} required minLength={2} maxLength={80} autoComplete="off" aria-label={`${tr("Nom du voyageur", "Traveller's name")}, ${s}`} placeholder={tr("Nom du voyageur", "Traveller's name")} className={`${input} min-w-0 flex-1 basis-52`} />
                <input name={`phone_${i + 1}`} type="tel" maxLength={20} autoComplete="off" aria-label={`${tr("Téléphone", "Phone")}, ${s}`} placeholder={tr("Téléphone (facultatif)", "Phone (optional)")} className={`${input} w-44`} />
              </fieldset>
            ))}
            <label className="block font-semibold">{tr("Bagages en plus", "Extra bags")}<select name="baggage" className={`${input} mt-1 block font-normal`}>{[0, 1, 2, 3, 4].map((n) => <option key={n} value={n}>{n} · {tr("à encaisser :", "to collect:")} {fcfa(price + n * 2000)}</option>)}</select></label>
            <p className="text-navy/70">{tr("Un bagage en soute est compris par voyageur. Chaque bagage en plus coûte 2 000 FCFA.", "One bag in the hold is included per traveller. Each extra bag costs 2,000 FCFA.")}</p>
            {line?.intl && <BorderNote ask />}
            <div className="flex flex-wrap items-center gap-3"><button className="rounded bg-amber px-5 py-3 font-bold text-navy" type="submit">{tr("Espèces reçues : vendre", "Cash received: sell")}</button><Link href={`/autocar/guichet?d=${d.id}`} className="font-semibold underline">{tr("Choisir d'autres sièges", "Choose other seats")}</Link></div>
          </form>
        )}
        <Link href="/autocar/guichet" className="block font-semibold underline">{tr("Choisir un autre départ", "Choose another departure")}</Link>
      </section>
    );
  } else {
    const [{ data: deps }, { data: till }] = await Promise.all([supabase.rpc("bus_company_departures"), supabase.rpc("bus_desk_report", { p_day: day })]);
    const open = ((deps ?? []) as Dep[]).filter((x) => x.status === "programme" && Date.parse(x.departs_at) + x.delay_min * 60000 > Date.now()).sort((a, b) => a.departs_at.localeCompare(b.departs_at)).slice(0, 30);
    const rows = (till ?? []) as Till[];
    step = (
      <>
        <section className={card}>
          <h2 className="text-base font-bold">{tr("Vendre un billet", "Sell a ticket")}</h2>
          {open.length === 0 && <p className="text-navy/70">{tr("Aucun départ prévu.", "No departure planned.")}</p>}
          {open.map((x) => x.sold < x.seats ? (
            <Link key={x.id} href={`/autocar/guichet?d=${x.id}`} className="flex flex-wrap justify-between gap-2 rounded border p-3 hover:bg-sand"><span><b>{x.origin} → {x.destination}</b> · {fmtDate(x.departs_at)}{x.delay_min > 0 ? ` (+${x.delay_min} min)` : ""} · {x.plate}</span><span><b>{x.seats - x.sold}</b> {tr("place(s)", "seat(s)")} · {fcfa(x.price_fcfa)}</span></Link>
          ) : <p key={x.id} className="flex flex-wrap justify-between gap-2 rounded border bg-sand p-3"><span>{x.origin} → {x.destination} · {fmtDate(x.departs_at)}</span><b>{tr("Complet", "Full")}</b></p>)}
        </section>
        <form action={findDesk} className={card}>
          <h2 className="text-base font-bold">{tr("Retrouver un billet", "Find a ticket")}</h2>
          <p>{tr("Pour l'imprimer, enregistrer les bagages ou l'annuler.", "To print it, check in bags or cancel it.")}</p>
          <div className="flex flex-wrap gap-2"><input name="ref" required maxLength={20} autoComplete="off" autoCapitalize="characters" aria-label={tr("Référence du billet", "Ticket reference")} placeholder="TVB-…" className={`${input} min-w-0 flex-1 basis-52 uppercase`} /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Chercher", "Search")}</button></div>
        </form>
        <section className={card}>
          <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-base font-bold">{tr("Caisse du jour", "Today's till")}</h2><form className="flex gap-2"><input name="jour" type="date" required defaultValue={day} aria-label={tr("Jour", "Day")} className="rounded border px-2 py-1" /><button className="rounded border px-3 py-1 font-bold" type="submit">{tr("Voir", "View")}</button></form></div>
          {rows.length === 0 && <p className="text-navy/70">{tr("Aucune vente au guichet ce jour-là.", "No desk sale that day.")}</p>}
          {rows.map((r) => <div key={r.who} className="flex flex-wrap justify-between gap-2 border-t pt-2"><p><b>{r.who}</b><span className="block text-navy/70">{r.tickets} {tr("vente(s)", "sale(s)")} · {r.seats} {tr("siège(s)", "seat(s)")}{r.bags > 0 ? ` · ${r.bags} ${tr("bagage(s) en plus", "extra bag(s)")}` : ""}{r.cancelled > 0 ? ` · ${r.cancelled} ${tr("annulée(s)", "cancelled")}` : ""}</span></p><p className="ms-auto text-end"><b className="text-base tabular-nums">{fcfa(r.cash_fcfa)}</b><span className="block text-navy/70">{tr("commission", "commission")} {fcfa(r.fee_fcfa)}</span></p></div>)}
          {rows.length > 1 && <p className="flex justify-between border-t-2 border-navy pt-2 font-bold"><span>{tr("Total", "Total")}</span><span className="tabular-nums">{fcfa(rows.reduce((t, r) => t + Number(r.cash_fcfa), 0))}</span></p>}
          <p className="text-xs text-navy/70">{tr("Les espèces restent à la compagnie. La commission de 8 % est prise sur son Wallet au moment de la vente, et rendue si le billet est annulé.", "The cash stays with the company. The 8% commission is taken from its Wallet at the time of sale, and returned if the ticket is cancelled.")}</p>
        </section>
      </>
    );
  }
  return <div className="space-y-5"><StationNav title={tr("Vente au guichet", "Ticket desk sales")} current="/autocar/guichet" ok={searchParams.ok} error={searchParams.error} />{step}</div>;
}
