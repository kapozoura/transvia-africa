import Link from "next/link";
import CarpoolNav from "@/components/CarpoolNav";
import CarpoolRating from "@/components/CarpoolRating";
import KeepOffline from "@/components/KeepOffline";
import QrCode from "@/components/QrCode";
import { siteOrigin } from "@/lib/bus";
import { createClient } from "@/lib/supabase/server";
import { BOOKING_STATUS_LABELS, fcfa, fmtDate } from "@/lib/roles";
import { cancelBooking } from "../actions";

export const dynamic = "force-dynamic";

type Booking = {
  id: string; trip_id: string; from_city: string; to_city: string; departs_at: string; trip_departs_at: string; seats: number; amount_fcfa: number; refunded_fcfa: number; status: string; trip_status: string; boarded_at: string | null; code: string | null;
  driver_name: string; driver_phone: string | null; vehicle: string | null; plate: string | null; meeting_point: string | null; note: string | null; series_id: string | null; refund_now: number | null; unread: number;
};

export default async function ReservationsPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  await supabase.rpc("carpool_release");
  const [{ data }, { data: rated }] = await Promise.all([supabase.rpc("carpool_my_bookings"), supabase.from("sec_ratings").select("booking_id, stars").eq("rater_id", user!.id)]);
  const bookings = (data ?? []) as Booking[];
  const origin = siteOrigin();
  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-extrabold">Mes réservations</h1>
      <CarpoolNav current="/covoiturage/reservations" ok={searchParams.ok} error={searchParams.error} />
      {bookings.some((b) => b.status === "confirmee") && <KeepOffline title="Mes covoiturages" />}
      {bookings.length === 0 && <p className="text-sm">Aucune réservation. <Link href="/covoiturage" className="font-semibold underline">Chercher un trajet</Link></p>}
      {bookings.map((b) => {
        const gone = Date.parse(b.trip_departs_at) <= Date.now();
        const soon = b.code && Date.parse(b.trip_departs_at) < Date.now() + 24 * 3600000;
        const waiting = b.status === "confirmee" && b.trip_status === "termine";
        return (
          <div key={b.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <p className="text-base font-bold">{b.from_city} → {b.to_city}</p>
            <p>{fmtDate(b.departs_at)} · {b.seats} place(s) · {fcfa(b.amount_fcfa)}</p>
            <p className="font-bold">{b.boarded_at && b.status === "confirmee" ? "À bord" : waiting ? "Trajet déclaré terminé par le conducteur" : BOOKING_STATUS_LABELS[b.status]}{b.refunded_fcfa > 0 ? ` · remboursé ${fcfa(b.refunded_fcfa)}` : ""}</p>
            {["en_attente", "confirmee"].includes(b.status) && <p>{b.driver_name}{b.driver_phone ? <> · <a href={`tel:${b.driver_phone}`} className="underline">{b.driver_phone}</a></> : ""}{b.vehicle ? ` · ${b.vehicle}` : ""}{b.plate ? <> · <b>{b.plate}</b></> : ""}<br />Rendez-vous : <b>{b.meeting_point ?? "à convenir"}</b></p>}
            {waiting && !b.boarded_at && <p className="rounded bg-amber/20 p-2">Votre code n&apos;a pas été vérifié. Si vous n&apos;avez pas fait ce trajet, signalez-le dans les 24 h après le départ. Sinon, le conducteur est payé.</p>}
            {b.code && !gone && !soon && <p>Votre code de prise en charge s&apos;affichera ici 24 h avant le départ.</p>}
            {b.code && b.trip_status === "ouvert" && soon && (
              <div className="flex flex-col items-center gap-1 rounded bg-sand p-3 text-center">
                <QrCode text={`${origin}/covoiturage/embarquement?b=${b.id}&c=${b.code}`} label="QR code de prise en charge" />
                <p>Code de prise en charge : <b className="text-lg tracking-widest">{b.code}</b></p>
                <p>Montrez-le au conducteur seulement une fois dans le véhicule, après avoir vérifié la plaque.</p>
              </div>
            )}
            <div className="flex flex-wrap items-center gap-3 font-semibold">
              <Link href={`/covoiturage/messages/${b.trip_id}`} className="underline">Messages{b.unread > 0 ? ` (${b.unread} non lus)` : ""}</Link>
              {b.status === "confirmee" && !waiting && <Link href="/securite" className="underline">Partager mon trajet</Link>}
              {gone && ["confirmee", "terminee"].includes(b.status) && <Link href={`/signalements?service=covoiturage&id=${b.id}`} className="underline">Signaler un problème</Link>}
              {b.refund_now !== null && (
                <form action={cancelBooking}><input type="hidden" name="booking" value={b.id} /><button className="rounded border border-red-600 px-3 py-1 font-bold text-red-700" type="submit">Annuler ({b.refund_now === b.amount_fcfa ? "remboursement total" : b.refund_now === 0 ? "sans remboursement" : `${fcfa(b.refund_now)} rendus`})</button></form>
              )}
            </div>
            {b.status === "terminee" && <CarpoolRating booking={b.id} given={(rated ?? []).find((r) => r.booking_id === b.id)?.stars} label="Noter le conducteur" from="reservations" />}
          </div>
        );
      })}
    </div>
  );
}
