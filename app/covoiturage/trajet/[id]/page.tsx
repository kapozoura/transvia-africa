import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import PayBy from "@/components/PayBy";
import Link from "next/link";
import { notFound } from "next/navigation";
import CarpoolNav from "@/components/CarpoolNav";
import { CIRCLE_KINDS, LUGGAGE, TRIP_NEEDS, TRIP_OPTIONS, type Trip } from "@/lib/carpool";
import { co2Saved } from "@/lib/co2";
import { createClient } from "@/lib/supabase/server";
import { ReplyRate, TrustBadges } from "@/components/Trust";
import type { Rate, Trust } from "@/lib/confiance";
import { bookTrip } from "../../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Trajet en covoiturage — Transvia Africa" };

export default async function TripPage({ params, searchParams }: { params: { id: string }; searchParams: { from?: string; to?: string; ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fmtDay, driverLevel, fcfa } = getTr();
  if (!/^[0-9a-f-]{36}$/.test(params.id)) notFound();
  const supabase = createClient();
  const [{ data }, { data: ratingRows }, { data: trustRows }, { data: rateRows }] = await Promise.all([
    supabase.rpc("carpool_search", { p_trip: params.id, p_origin: searchParams.from || null, p_destination: searchParams.to || null }),
    supabase.rpc("sec_driver_ratings", { p_trips: [params.id] }), supabase.rpc("trust_trips", { p_trips: [params.id] }), supabase.rpc("carpool_reply_rates", { p_trips: [params.id] }),
  ]);
  const t = ((data ?? []) as Trip[])[0];
  if (!t) notFound();
  const rating = ((ratingRows ?? []) as { stars: number; ratings: number }[])[0];
  const path = [t.trip_origin, ...t.stops, t.trip_destination];
  const field = "mt-1 block w-full rounded border px-2 py-2 font-normal";
  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-extrabold">{t.origin} → {t.destination}</h1>
      <CarpoolNav current="" ok={searchParams.ok} error={searchParams.error} />
      <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        <p className="text-base font-bold">{fmtDate(t.departs_at)} · {t.km} km · {fcfa(t.price_fcfa)} {tr("par place", "per seat")}</p>
        {t.stops.length > 0 && <p>{tr("Trajet complet :", "Full trip:")} {path.map((c, i) => <span key={c}>{i > 0 ? " → " : ""}{c === t.origin || c === t.destination ? <b>{c}</b> : c}</span>)}{tr(". L'heure de passage à une étape est estimée.", ". The time at a stop is an estimate.")}</p>}
        <p className="text-green-700">{tr("Environ", "About")} {co2Saved(t.km)} kg {tr("de CO2 évités par passager, par rapport à un trajet seul dans sa voiture.", "of CO2 avoided per passenger, compared with driving alone.")}</p>
        <p>{tr("Rendez-vous :", "Meeting point:")} <b>{t.meeting_point ?? tr("à convenir avec le conducteur", "to agree with the driver")}</b></p>
        <p>{t.driver_name}{t.driver_verified ? tr(" ✓ identité vérifiée", " ✓ identity checked") : ""} · {rating ? `${rating.stars} ★ (${rating.ratings} ${tr("avis) ·", "reviews) ·")} ` : ""}{driverLevel(t)} {tr("· sur Transvia depuis le", "· on Transvia since")} {fmtDay(t.driver_since)}</p>
        <ReplyRate r={((rateRows ?? []) as Rate[])[0]} />
        <TrustBadges t={((trustRows ?? []) as Trust[])[0]} />
        {t.vehicle && <p>{tr("Véhicule vérifié par Transvia :", "Vehicle checked by Transvia:")} {t.vehicle}, {t.vehicle_year}{tr(". La plaque s'affiche après confirmation.", ". The plate is shown after confirmation.")}</p>}
        <p>{tr("Bagage par personne :", "Luggage per person:")} {tx(LUGGAGE[t.luggage])}{t.options.length > 0 ? ` · ${t.options.map((o) => tx(TRIP_OPTIONS[o])).join(" · ")}` : ""}</p>
        {t.women_only && <p className="font-semibold">{tr("Trajet entre femmes.", "Women-only trip.")}</p>}
        {t.circle && <p className="font-semibold">{tr("Réservé au groupe", "Only for the group")} {t.circle} ({tx(CIRCLE_KINDS[t.circle_kind!])}).</p>}
        {t.note && <p className="whitespace-pre-wrap break-words rounded bg-sand p-2">{t.note}</p>}
        {!t.mine && <p><Link href={`/covoiturage/messages/${t.id}`} className="font-semibold underline">{tr("Poser une question au conducteur", "Ask the driver a question")}</Link></p>}
      </section>
      {t.mine ? <p className="rounded-xl bg-white p-4 text-sm shadow-sm">{tr("C'est votre trajet : gérez-le depuis", "This is your trip: manage it from")} <Link href="/covoiturage/conducteur" className="font-semibold underline">{tr("Conducteur", "Driver")}</Link>.</p>
        : t.booked ? <p className="rounded-xl bg-white p-4 text-sm font-semibold shadow-sm">{tr("Vous avez réservé ce trajet : voir", "You have booked this trip: see")} <Link href="/covoiturage/reservations" className="underline">{tr("Mes réservations", "My bookings")}</Link>.</p>
        : t.seats_left < 1 ? <p className="rounded-xl bg-white p-4 text-sm font-semibold shadow-sm">{tr("Ce trajet est complet.", "This trip is full.")}</p> : (
        <form action={bookTrip} className="space-y-3 rounded-xl bg-white p-4 text-sm font-semibold shadow-sm">
          <h2 className="text-base font-bold">{tr("Réserver", "Book")}</h2>
          <input type="hidden" name="trip" value={t.id} /><input type="hidden" name="from" value={t.origin} /><input type="hidden" name="to" value={t.destination} />
          <div className="grid grid-cols-2 gap-2">
            <label>{tr("Places (reste", "Seats (")} {t.seats_left})<input name="seats" type="number" required min={1} max={t.seats_left} defaultValue={1} className={field} /></label>
            <label>{tr("Bagage par personne", "Luggage per person")}<select name="luggage" className={field}>{Object.entries(LUGGAGE).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select></label>
          </div>
          <fieldset><legend>{tr("Besoin particulier", "Special need")}</legend><div className="mt-1 flex flex-wrap gap-3 font-normal">{Object.entries(TRIP_NEEDS).map(([k, l]) => <label key={k}><input type="checkbox" name="need" value={k} className="me-1" />{tx(l)}</label>)}</div></fieldset>
          <p className="font-normal">{t.instant_booking ? tr("Confirmation immédiate. Si votre bagage ou votre besoin dépasse ce que le trajet prévoit, le conducteur doit d'abord accepter.", "Instant confirmation. If your luggage or need goes beyond what the trip offers, the driver must accept first.") : tr("Le conducteur doit accepter votre demande. S'il refuse, vous êtes remboursé.", "The driver must accept your request. If they refuse, you are refunded.")}</p>
<PayBy service="covoiturage" />
          <button name="series" value="non" className="w-full rounded bg-amber px-4 py-3 font-bold text-navy">{tr("Réserver et payer", "Book and pay")}</button>
          {(t.series_left ?? 0) > 1 && <><button name="series" value="oui" className="w-full rounded border-2 border-amber px-4 py-3 font-bold">{tr("Réserver aussi les dates suivantes", "Also book the next dates")}</button><p className="font-normal">{tr("Trajet régulier,", "Regular trip,")} {t.series_left} {tr("dates à venir. Chaque date avec assez de places est payée maintenant et reste annulable séparément.", "dates to come. Each date with enough seats is paid now and can be cancelled separately.")}</p></>}
        </form>
      )}
    </div>
  );
}
