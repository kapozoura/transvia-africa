import { getTr } from "@/lib/langue";
import Link from "next/link";
import PayBy from "@/components/PayBy";
import { notFound } from "next/navigation";
import BorderNote from "@/components/BorderNote";
import FavPick from "@/components/FavPick";
import HoldTimer from "@/components/HoldTimer";
import SeatMap from "@/components/SeatMap";
import type { BusInfo } from "@/lib/bus";
import { getFavorites } from "@/lib/favoris";
import { createClient } from "@/lib/supabase/server";
import { bookBus, hideComment, holdSeats, releaseSeats } from "../actions";

export const dynamic = "force-dynamic";
type Comment = { id: string | null; stars: number; comment: string; reply: string | null };

export default async function SeatPage({ params, searchParams }: { params: { id: string }; searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fcfa } = getTr();
  const supabase = createClient();
  const { data: info } = await supabase.rpc("bus_departure_info", { p_departure: params.id });
  const dep = ((info ?? []) as BusInfo[])[0];
  if (!dep) notFound();
  const { data: taken } = await supabase.rpc("bus_taken_seats", { p_departure: params.id });

  const [{ data: held }, { data: notes }, { data: line }] = await Promise.all([supabase.rpc("bus_my_hold", { p_departure: params.id }), supabase.rpc("bus_ratings_public", { p_departure: params.id }), supabase.from("bus_departures").select("intl").eq("id", params.id).maybeSingle()]);
  const hold = ((held ?? []) as { seats: number[]; expires_at: string }[])[0];
  const rating = ((notes ?? []) as { average: number; ratings: number; comments: Comment[] }[])[0];
  const people = (hold ? await getFavorites() : []).filter((f) => f.kind === "personne");
  const seatPrice = hold ? hold.seats.reduce((s, n) => s + dep.price_fcfa + ([1, 0].includes(n % 4) ? 500 : 0), 0) : 0;

  return (
    <div className="space-y-4">
      <Link href="/autocar" className="text-sm font-semibold underline">{tr("← Retour aux départs", "← Back to departures")}</Link>
      <h1 className="text-2xl font-extrabold">{dep.origin} → {dep.destination}</h1>
      <p className="text-sm text-navy/70">{fmtDate(dep.departs_at)} · {fcfa(dep.price_fcfa)} {tr("par siège ·", "per seat ·")} {dep.company}, {dep.vehicle}</p>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {!dep.on_sale ? (
        <p className="rounded bg-amber/20 p-3 text-sm font-semibold">{tr("Ce départ n'est plus réservable.", "This departure can no longer be booked.")}</p>
      ) : (
        <>
          {!hold ? (
            <>{line?.intl && <BorderNote />}
            <form action={holdSeats} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
              <input type="hidden" name="departure" value={dep.id} />
              <h2 className="font-bold">{tr("1. Choisissez vos sièges (4 maximum)", "1. Choose your seats (4 maximum)")}</h2>
              <SeatMap seats={dep.seats} taken={(taken ?? []) as number[]} />
              <button className="w-full rounded bg-amber px-5 py-3 font-bold text-navy" type="submit">{tr("Garder ces sièges", "Hold these seats")}</button>
              <p className="text-xs text-navy/70">{tr("Vos sièges sont gardés 10 minutes, le temps de payer. Rien n'est débité avant.", "Your seats are held for 10 minutes while you pay. Nothing is charged before that.")}</p>
            </form></>
          ) : (
            <>
              <section className="flex flex-wrap items-center justify-between gap-2 rounded-xl border-2 border-amber bg-white p-4 shadow-sm">
                <div><p className="font-bold">{`${tr(hold.seats.length > 1 ? "Sièges" : "Siège", hold.seats.length > 1 ? "Seats" : "Seat")} ${hold.seats.join(", ")} ${tr("pour vous", "for you")}`}</p><HoldTimer until={hold.expires_at} /></div>
                <form action={releaseSeats}><input type="hidden" name="departure" value={dep.id} /><button className="text-sm font-semibold underline" type="submit">{tr("Changer de sièges", "Change seats")}</button></form>
              </section>
              <form action={bookBus} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
                <input type="hidden" name="departure" value={dep.id} />
                <h2 className="font-bold">{tr("2. Voyageurs et paiement", "2. Travellers and payment")}</h2>
                {hold.seats.map((n, i) => (
                  <fieldset key={n} className="flex flex-wrap gap-2">
                    <legend className="text-sm font-semibold">{`${tr("Siège", "Seat")} ${n}${[1, 0].includes(n % 4) ? tr(", fenêtre", ", window") : ""}`}</legend>
                    <input type="hidden" name="seat" value={n} />
                    <input name={`name_${i + 1}`} required aria-label={tr("Nom du voyageur", "Traveller's name")} placeholder={tr("Nom du voyageur", "Traveller's name")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" />
                    <FavPick label={tr("Mes favoris", "My favourites")} items={people.map((p) => ({ id: p.id, label: p.name, values: { [`name_${i + 1}`]: p.name, [`phone_${i + 1}`]: p.phone ?? "" } }))} />
                    <input name={`phone_${i + 1}`} type="tel" aria-label={tr("Téléphone", "Phone")} placeholder={tr("Téléphone", "Phone")} className="w-40 rounded border px-3 py-2" />
                  </fieldset>
                ))}
                <label className="block text-sm">{tr("Bagages supplémentaires (2 000 FCFA chacun) :", "Extra bags (2,000 FCFA each):")}{" "}
                  <select name="baggage" className="rounded border px-2 py-1">{[0, 1, 2, 3, 4].map((n) => <option key={n}>{n}</option>)}</select>
                </label>
                {line?.intl && <BorderNote ask />}
                <p className="text-sm">{tr("Prix des sièges :", "Seat price:")} <b>{fcfa(seatPrice)}</b></p>
                <PayBy service="autocar" />
                <button className="w-full rounded bg-amber px-5 py-3 font-bold text-navy" type="submit">{tr("Payer et réserver", "Pay and book")}</button>
              </form>
            </>
          )}
        </>
      )}
      {rating && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">{`${tr("Avis sur", "Reviews of")} ${dep.company} : ${rating.average} ★ (${rating.ratings})`}</h2>
          {rating.comments.map((c, i) => (
            <div key={i} className="border-t pt-2">
              <p><b>{c.stars} ★</b> · {c.comment}</p>
              {c.reply && <p className="text-navy/70">{tr("Réponse de la compagnie :", "Company's reply:")} {c.reply}</p>}
              {c.id && <form action={hideComment}><input type="hidden" name="departure" value={dep.id} /><input type="hidden" name="booking" value={c.id} /><button className="text-xs font-semibold underline" type="submit">{tr("Masquer ce commentaire", "Hide this comment")}</button></form>}
            </div>
          ))}
        </section>
      )}
    </div>
  );
}
