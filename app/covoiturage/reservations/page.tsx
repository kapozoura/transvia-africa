import AutoRefresh from "@/components/AutoRefresh";
import RideLive from "@/components/RideLive";
import SpotView from "@/components/SpotView";
import { VILLES, type Place } from "@/lib/carte";
import { getTr } from "@/lib/langue";
import Link from "next/link";
import CarpoolNav from "@/components/CarpoolNav";
import CarpoolRating from "@/components/CarpoolRating";
import KeepOffline from "@/components/KeepOffline";
import QrCode from "@/components/QrCode";
import { siteOrigin } from "@/lib/bus";
import { co2Saved } from "@/lib/co2";
import { createClient } from "@/lib/supabase/server";
import { BOOKING_STATUS_LABELS } from "@/lib/roles";
import { cancelBooking } from "../actions";

export const dynamic = "force-dynamic";

type Booking = {
  id: string; trip_id: string; from_city: string; to_city: string; departs_at: string; trip_departs_at: string; seats: number; amount_fcfa: number; refunded_fcfa: number; status: string; trip_status: string; boarded_at: string | null; code: string | null;
  driver_name: string; driver_phone: string | null; vehicle: string | null; plate: string | null; meeting_point: string | null; note: string | null; series_id: string | null; refund_now: number | null; unread: number;
};

export default async function ReservationsPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fcfa } = getTr();
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  await supabase.rpc("carpool_release");
  const [{ data }, { data: rated }] = await Promise.all([supabase.rpc("carpool_my_bookings"), supabase.from("sec_ratings").select("booking_id, stars").eq("rater_id", user!.id)]);
  const bookings = (data ?? []) as Booking[];
  const soonTrips = bookings.filter((b) => ["en_attente", "confirmee"].includes(b.status) && b.trip_status === "ouvert").map((b) => b.trip_id);
  const points = soonTrips.length ? ((await supabase.rpc("points_get", { p_legs: [], p_trips: soonTrips })).data ?? []) as Place[] : [];
  const done = bookings.filter((b) => b.status === "terminee");
  const { data: roads } = done.length > 0 ? await supabase.from("carpool_routes").select("city_a, city_b, distance_km") : { data: [] };
  const km = (b: Booking) => (roads ?? []).find((r) => (r.city_a === b.from_city && r.city_b === b.to_city) || (r.city_a === b.to_city && r.city_b === b.from_city))?.distance_km ?? 0;
  const saved = done.reduce((n, b) => n + co2Saved(km(b), b.seats), 0);
  const origin = siteOrigin();
  return (
    <div className="space-y-4">
      {bookings.some((b) => b.status === "confirmee" && b.trip_status === "ouvert" && Math.abs(Date.parse(b.trip_departs_at) - Date.now()) < 2 * 3600000) && <AutoRefresh seconds={30} />}
      <h1 className="text-2xl font-extrabold">{tr("Mes réservations", "My bookings")}</h1>
      <CarpoolNav current="/covoiturage/reservations" ok={searchParams.ok} error={searchParams.error} />
      {bookings.some((b) => b.status === "confirmee") && <KeepOffline title={tr("Mes covoiturages", "My carpools")} />}
      {saved > 0 && <section className="rounded-xl bg-green-50 p-4 text-sm text-green-700"><p className="text-base font-bold">{tr("Environ", "About")} {saved.toLocaleString("fr-FR")} kg {tr("de CO2 évités en", "of CO2 avoided over")} {done.length} {tr("trajet(s) terminé(s)", "completed trip(s)")}</p><p>{tr("Estimation : ce que vous auriez émis seul dans une voiture à essence, 218 g par km et par place (source : ADEME).", "Estimate: what you would have emitted alone in a petrol car, 218 g per km and per seat (source: ADEME).")}</p></section>}
      {bookings.length === 0 && <p className="text-sm">{tr("Aucune réservation.", "No booking.")} <Link href="/covoiturage" className="font-semibold underline">{tr("Chercher un trajet", "Find a trip")}</Link></p>}
      {bookings.map((b) => {
        const gone = Date.parse(b.trip_departs_at) <= Date.now();
        const soon = b.code && Date.parse(b.trip_departs_at) < Date.now() + 24 * 3600000;
        const waiting = b.status === "confirmee" && b.trip_status === "termine";
        return (
          <div key={b.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <p className="text-base font-bold">{b.from_city} → {b.to_city}</p>
            <p>{fmtDate(b.departs_at)} · {b.seats} {tr("place(s) ·", "seat(s) ·")} {fcfa(b.amount_fcfa)}</p>
            <p className="font-bold">{b.boarded_at && b.status === "confirmee" ? tr("À bord", "On board") : waiting ? tr("Trajet déclaré terminé par le conducteur", "Trip marked as finished by the driver") : tx(BOOKING_STATUS_LABELS[b.status])}{b.refunded_fcfa > 0 ? ` ${tr("· remboursé", "· refunded")} ${fcfa(b.refunded_fcfa)}` : ""}</p>
            {["en_attente", "confirmee"].includes(b.status) && <p>{b.driver_name}{b.driver_phone ? <> · <a href={`tel:${b.driver_phone}`} className="underline">{b.driver_phone}</a></> : ""}{b.vehicle ? ` · ${b.vehicle}` : ""}{b.plate ? <> · <b>{b.plate}</b></> : ""}<br />{tr("Rendez-vous :", "Meeting point:")} <b>{b.meeting_point ?? tr("à convenir", "to be agreed")}</b></p>}
            {["en_attente", "confirmee"].includes(b.status) && !b.boarded_at && (() => { const at = points.find((x) => x.object_id === b.trip_id); return at ? <SpotView title={tr("Point de rencontre :", "Meeting point (map):")} spot={{ side: "depart", note: b.meeting_point ?? "", lat: at.lat ?? undefined, lon: at.lon ?? undefined }} /> : null; })()}
            {b.status === "confirmee" && b.trip_status === "ouvert" && Date.parse(b.trip_departs_at) < Date.now() + 2 * 3600000 && (() => { const at = points.find((x) => x.object_id === b.trip_id); return <RideLive key={b.boarded_at ? "route" : "approche"} kind="covoiturage" ride={b.id} stage={b.boarded_at ? "route" : "approche"} goal={b.boarded_at ? VILLES[b.to_city] ?? null : at?.lat != null && at.lon != null ? { lat: at.lat, lon: at.lon } : null} />; })()}
            {waiting && !b.boarded_at && <p className="rounded bg-amber/20 p-2">{tr("Votre code n'a pas été vérifié. Si vous n'avez pas fait ce trajet, signalez-le dans les 24 h après le départ. Sinon, le conducteur est payé.", "Your code was not checked. If you did not make this trip, report it within 24 h after departure. Otherwise the driver is paid.")}</p>}
            {b.code && !gone && !soon && <p>{tr("Votre code de prise en charge s'affichera ici 24 h avant le départ.", "Your pick-up code will appear here 24 h before departure.")}</p>}
            {b.code && b.trip_status === "ouvert" && soon && (
              <div className="flex flex-col items-center gap-1 rounded bg-sand p-3 text-center">
                <QrCode text={`${origin}/covoiturage/embarquement?b=${b.id}&c=${b.code}`} label={tr("QR code de prise en charge", "Pick-up QR code")} />
                <p>{tr("Code de prise en charge :", "Pick-up code:")} <b className="text-lg tracking-widest">{b.code}</b></p>
                <p>{tr("Montrez-le au conducteur seulement une fois dans le véhicule, après avoir vérifié la plaque.", "Show it to the driver only once you are in the car, after checking the plate.")}</p>
              </div>
            )}
            <div className="flex flex-wrap items-center gap-3 font-semibold">
              <Link href={`/covoiturage/messages/${b.trip_id}`} className="underline">{tr("Messages", "Messages")}{b.unread > 0 ? ` (${b.unread} ${tr("non lus)", "unread)")}` : ""}</Link>
              {b.status === "confirmee" && !waiting && <Link href="/securite" className="underline">{tr("Partager mon trajet", "Share my trip")}</Link>}
              {gone && ["confirmee", "terminee"].includes(b.status) && <Link href={`/signalements?service=covoiturage&id=${b.id}`} className="underline">{tr("Signaler un problème", "Report a problem")}</Link>}
              {b.refund_now !== null && (
                <form action={cancelBooking}><input type="hidden" name="booking" value={b.id} /><button className="rounded border border-red-600 px-3 py-1 font-bold text-red-700" type="submit">{tr("Annuler (", "Cancel (")}{b.refund_now === b.amount_fcfa ? tr("remboursement total", "full refund") : b.refund_now === 0 ? tr("sans remboursement", "no refund") : `${fcfa(b.refund_now)} ${tr("rendus", "returned")}`})</button></form>
              )}
            </div>
            {b.status === "terminee" && <CarpoolRating booking={b.id} given={(rated ?? []).find((r) => r.booking_id === b.id)?.stars} label={tr("Noter le conducteur", "Rate the driver")} from="reservations" />}
          </div>
        );
      })}
    </div>
  );
}
