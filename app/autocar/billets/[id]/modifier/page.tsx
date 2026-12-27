import { getTr } from "@/lib/langue";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import PinField from "@/components/PinField";
import SeatMap from "@/components/SeatMap";
import type { BusBooking, BusInfo, BusTicket } from "@/lib/bus";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";
import { fcfa } from "@/lib/roles";
import { changeBusBooking } from "../../../actions";

export const dynamic = "force-dynamic";
type Dep = { id: string; company_name: string; departs_at: string; price_fcfa: number; seats_left: number };

export default async function ModifierPage({ params, searchParams }: { params: { id: string }; searchParams: { dep?: string; seat?: string | string[]; error?: string } }) {
  const { tr, tx, fmtDate } = getTr();
  const supabase = createClient();
  const { data } = await supabase.rpc("bus_my_bookings");
  const b = ((data ?? []) as BusBooking[]).find((x) => x.id === params.id);
  if (!b) notFound();
  if (b.change_fee === null) redirect(`/autocar/billets?error=${encodeURIComponent("Ce billet ne peut plus être modifié : la modification s'arrête 6 h avant le départ.")}`);
  const { data: rows } = await supabase.rpc("bus_tickets", { p_booking: b.id });
  const mine = ((rows ?? []) as BusTicket[]).map((t) => t.seat_no);
  const seats = [searchParams.seat ?? []].flat().map(Number).filter(Number.isInteger);
  const path = `/autocar/billets/${b.id}/modifier`;

  let step: React.ReactNode;
  if (!searchParams.dep) {
    const { data: found } = await supabase.rpc("bus_search", { p_origin: b.origin, p_destination: b.destination, p_day: null });
    const others = ((found ?? []) as Dep[]).filter((d) => d.id !== b.departure_id && d.seats_left >= mine.length);
    step = (
      <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{tr("1. Que voulez-vous changer ?", "1. What would you like to change?")}</h2>
        <Link href={`${path}?dep=${b.departure_id}`} className="block rounded border-2 border-amber p-3 font-semibold">{tr("Garder ce départ et changer de siège", "Keep this departure and change seat")}</Link>
        {others.map((d) => (
          <Link key={d.id} href={`${path}?dep=${d.id}`} className="flex flex-wrap justify-between gap-2 rounded border p-3 text-sm hover:bg-sand">
            <span><b>{fmtDate(d.departs_at)}</b> · {d.company_name} · {d.seats_left} {tr("place(s)", "seat(s)")}</span><b>{fcfa(d.price_fcfa)} {tr("par siège", "per seat")}</b>
          </Link>
        ))}
        {others.length === 0 && <p className="text-sm text-navy/60">{tr("Aucun autre départ", "No other departure")} {b.origin} → {b.destination} {tr("avec assez de places.", "with enough seats.")}</p>}
      </section>
    );
  } else {
    const same = searchParams.dep === b.departure_id;
    const [{ data: info }, { data: taken }] = await Promise.all([supabase.rpc("bus_departure_info", { p_departure: searchParams.dep }), supabase.rpc("bus_taken_seats", { p_departure: searchParams.dep })]);
    const d = ((info ?? []) as BusInfo[])[0];
    if (!d) notFound();
    const quote = seats.length > 0 ? await supabase.rpc("bus_change_quote", { p_booking: b.id, p_departure: d.id, p_seats: seats }) : null;
    const q = ((quote?.data ?? []) as { fee: number; diff: number }[])[0];
    const pay = q ? q.fee + q.diff : 0;
    step = (
      <>
        {quote?.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(frError(quote.error))}</p>}
        {q ? (
          <form action={changeBusBooking} className="space-y-3 rounded-xl border-2 border-amber bg-white p-4 shadow-sm">
            <h2 className="font-bold">{tr("3. Vérifier et confirmer", "3. Check and confirm")}</h2>
            <input type="hidden" name="booking" value={b.id} /><input type="hidden" name="dep" value={d.id} /><input type="hidden" name="expected" value={pay} />
            {seats.map((s) => <input key={s} type="hidden" name="seat" value={s} />)}
            <p>{d.origin} → {d.destination}, <b>{fmtDate(d.departs_at)}</b>, {d.company}{tr(". Siège(s)", ". Seat(s)")} <b>{[...seats].sort((x, y) => x - y).join(", ")}</b>.</p>
            <p className="text-sm">{tr("Frais de modification :", "Change fee:")} {fcfa(q.fee)}{tr(". Différence de prix :", ". Price difference:")} {q.diff > 0 ? "+" : ""}{fcfa(q.diff)}.</p>
            <p className="font-bold">{pay > 0 ? `${tr("À payer avec votre Wallet :", "To pay with your Wallet:")} ${fcfa(pay)}` : pay < 0 ? `${tr("Remboursé sur votre Wallet :", "Refunded to your Wallet:")} ${fcfa(-pay)}` : tr("Rien à payer", "Nothing to pay")}</p>
            <p className="text-sm text-navy/70">{tr("Vos anciens QR codes ne marcheront plus : utilisez les nouveaux.", "Your old QR codes will stop working: use the new ones.")}</p>
            {pay > 0 && <PinField />}
            <div className="flex flex-wrap items-center gap-3"><button className="rounded bg-amber px-5 py-2 font-bold text-navy" type="submit">{tr("Confirmer la modification", "Confirm the change")}</button><Link href={`${path}?dep=${d.id}`} className="text-sm font-semibold underline">{tr("Choisir d'autres sièges", "Choose other seats")}</Link></div>
          </form>
        ) : (
          <form className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
            <h2 className="font-bold">{tr("2. Choisir", "2. Choose")} {mine.length} {tr("siège(s) pour le", "seat(s) for")} {fmtDate(d.departs_at)}</h2>
            <input type="hidden" name="dep" value={d.id} />
            <SeatMap seats={d.seats} taken={((taken ?? []) as number[]).filter((n) => !(same && mine.includes(n)))} chosen={seats.length > 0 ? seats : same ? mine : []} />
            <p className="text-xs text-navy/60">{tr("Les voyageurs gardent leur ordre : le premier prend le plus petit numéro.", "Travellers keep their order: the first one takes the lowest number.")}</p>
            <button className="rounded bg-navy px-5 py-2 font-bold text-white" type="submit">{tr("Voir le prix", "See the price")}</button>
          </form>
        )}
        <Link href={path} className="text-sm font-semibold underline">{tr("Choisir un autre départ", "Choose another departure")}</Link>
      </>
    );
  }
  return (
    <div className="space-y-4">
      <Link href="/autocar/billets" className="text-sm font-semibold underline">{tr("Mes billets", "My tickets")}</Link>
      <h1 className="text-2xl font-extrabold">{tr("Modifier le billet", "Change the ticket")} {b.ref}</h1>
      <p className="text-sm">{tr("Actuellement :", "Currently:")} {b.origin} → {b.destination}, {fmtDate(b.departs_at)}{tr(", siège(s)", ", seat(s)")} {mine.join(", ")}.</p>
      <p className="rounded bg-amber/20 p-3 text-sm">{b.change_fee === 0 ? tr("Modification gratuite. Vous payez ou récupérez seulement la différence de prix.", "Free change. You only pay or get back the price difference.") : tr("À moins de 24 h du départ : 1 000 FCFA de frais, et une baisse de prix n'est pas remboursée. Si vous annulez ensuite, le remboursement est limité à 50 %.", "Less than 24 h before departure: 1,000 FCFA fee, and a lower price is not refunded. If you cancel afterwards, the refund is limited to 50%.")}</p>
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {step}
    </div>
  );
}
