import type { Metadata } from "next";
import PayBy from "@/components/PayBy";
import Link from "next/link";
import { notFound } from "next/navigation";
import CarpoolNav from "@/components/CarpoolNav";
import { CIRCLE_KINDS, LUGGAGE, TRIP_NEEDS, TRIP_OPTIONS, driverLevel, type Trip } from "@/lib/carpool";
import { createClient } from "@/lib/supabase/server";
import { fcfa, fmtDate, fmtDay } from "@/lib/roles";
import { bookTrip } from "../../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Trajet en covoiturage — Transvia Africa" };

export default async function TripPage({ params, searchParams }: { params: { id: string }; searchParams: { from?: string; to?: string; ok?: string; error?: string } }) {
  if (!/^[0-9a-f-]{36}$/.test(params.id)) notFound();
  const supabase = createClient();
  const [{ data }, { data: ratingRows }] = await Promise.all([
    supabase.rpc("carpool_search", { p_trip: params.id, p_origin: searchParams.from || null, p_destination: searchParams.to || null }),
    supabase.rpc("sec_driver_ratings", { p_trips: [params.id] }),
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
        <p className="text-base font-bold">{fmtDate(t.departs_at)} · {t.km} km · {fcfa(t.price_fcfa)} par place</p>
        {t.stops.length > 0 && <p>Trajet complet : {path.map((c, i) => <span key={c}>{i > 0 ? " → " : ""}{c === t.origin || c === t.destination ? <b>{c}</b> : c}</span>)}. L&apos;heure de passage à une étape est estimée.</p>}
        <p>Rendez-vous : <b>{t.meeting_point ?? "à convenir avec le conducteur"}</b></p>
        <p>{t.driver_name}{t.driver_verified ? " ✓ identité vérifiée" : ""} · {rating ? `${rating.stars} ★ (${rating.ratings} avis) · ` : ""}{driverLevel(t)} · sur Transvia depuis le {fmtDay(t.driver_since)}</p>
        {t.vehicle && <p>Véhicule vérifié par Transvia : {t.vehicle}, {t.vehicle_year}. La plaque s&apos;affiche après confirmation.</p>}
        <p>Bagage par personne : {LUGGAGE[t.luggage]}{t.options.length > 0 ? ` · ${t.options.map((o) => TRIP_OPTIONS[o]).join(" · ")}` : ""}</p>
        {t.women_only && <p className="font-semibold">Trajet entre femmes.</p>}
        {t.circle && <p className="font-semibold">Réservé au groupe {t.circle} ({CIRCLE_KINDS[t.circle_kind!]}).</p>}
        {t.note && <p className="whitespace-pre-wrap break-words rounded bg-sand p-2">{t.note}</p>}
        {!t.mine && <p><Link href={`/covoiturage/messages/${t.id}`} className="font-semibold underline">Poser une question au conducteur</Link></p>}
      </section>
      {t.mine ? <p className="rounded-xl bg-white p-4 text-sm shadow-sm">C&apos;est votre trajet : gérez-le depuis <Link href="/covoiturage/conducteur" className="font-semibold underline">Conducteur</Link>.</p>
        : t.booked ? <p className="rounded-xl bg-white p-4 text-sm font-semibold shadow-sm">Vous avez réservé ce trajet : voir <Link href="/covoiturage/reservations" className="underline">Mes réservations</Link>.</p>
        : t.seats_left < 1 ? <p className="rounded-xl bg-white p-4 text-sm font-semibold shadow-sm">Ce trajet est complet.</p> : (
        <form action={bookTrip} className="space-y-3 rounded-xl bg-white p-4 text-sm font-semibold shadow-sm">
          <h2 className="text-base font-bold">Réserver</h2>
          <input type="hidden" name="trip" value={t.id} /><input type="hidden" name="from" value={t.origin} /><input type="hidden" name="to" value={t.destination} />
          <div className="grid grid-cols-2 gap-2">
            <label>Places (reste {t.seats_left})<input name="seats" type="number" required min={1} max={t.seats_left} defaultValue={1} className={field} /></label>
            <label>Bagage par personne<select name="luggage" className={field}>{Object.entries(LUGGAGE).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
          </div>
          <fieldset><legend>Besoin particulier</legend><div className="mt-1 flex flex-wrap gap-3 font-normal">{Object.entries(TRIP_NEEDS).map(([k, l]) => <label key={k}><input type="checkbox" name="need" value={k} className="mr-1" />{l}</label>)}</div></fieldset>
          <p className="font-normal">{t.instant_booking ? "Confirmation immédiate. Si votre bagage ou votre besoin dépasse ce que le trajet prévoit, le conducteur doit d'abord accepter." : "Le conducteur doit accepter votre demande. S'il refuse, vous êtes remboursé."}</p>
<PayBy service="covoiturage" />
          <button name="series" value="non" className="w-full rounded bg-amber px-4 py-3 font-bold text-navy">Réserver et payer</button>
          {(t.series_left ?? 0) > 1 && <><button name="series" value="oui" className="w-full rounded border-2 border-amber px-4 py-3 font-bold">Réserver aussi les dates suivantes</button><p className="font-normal">Trajet régulier, {t.series_left} dates à venir. Chaque date avec assez de places est payée maintenant et reste annulable séparément.</p></>}
        </form>
      )}
    </div>
  );
}
