import { getTr } from "@/lib/langue";
import Link from "next/link";
import CarpoolNav from "@/components/CarpoolNav";
import { CIRCLE_KINDS, TRIP_OPTIONS, type Trip } from "@/lib/carpool";
import { co2Saved } from "@/lib/co2";
import { createClient } from "@/lib/supabase/server";
import { dayPlus } from "@/lib/roles";
import { TrustBadges } from "@/components/Trust";
import type { Trust } from "@/lib/confiance";
import WishButton from "@/components/WishButton";
import CityOptions from "@/components/CityOptions";
import { getPlaces } from "@/lib/pays";

export const dynamic = "force-dynamic";

type SP = { from?: string; to?: string; day?: string; time?: string; seats?: string; scope?: string; option?: string | string[]; ok?: string; error?: string };

export default async function CovoituragePage({ searchParams: s }: { searchParams: SP }) {
  const { tr, tx, fmtDate, driverLevel, fcfa } = getTr();
  const supabase = createClient();
  const places = await getPlaces();
  const options = ([] as string[]).concat(s.option ?? []);
  const { data, error } = await supabase.rpc("carpool_search", {
    p_origin: s.from || null, p_destination: s.to || null, p_day: /^\d{4}-\d{2}-\d{2}$/.test(s.day ?? "") ? s.day : null, p_seats: Number(s.seats) || 1, p_time: /^\d{2}:\d{2}/.test(s.time ?? "") ? s.time : null, p_options: options, p_scope: s.scope || "tous",
  });
  const trips = (data ?? []) as Trip[];
  const [{ data: ratingRows }, { data: trustRows }] = await Promise.all([supabase.rpc("sec_driver_ratings", { p_trips: trips.map((t) => t.id) }), supabase.rpc("trust_trips", { p_trips: trips.map((t) => t.id) })]);
  const trust = new Map(((trustRows ?? []) as (Trust & { trip_id: string })[]).map((r) => [r.trip_id, r]));
  const ratings = new Map(((ratingRows ?? []) as { trip_id: string; stars: number; ratings: number }[]).map((r) => [r.trip_id, `${r.stars} ★ (${r.ratings} ${tr("avis)", "reviews)")}`]));
  const field = "mt-1 block w-full rounded border px-2 py-2 font-normal";

  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">{tr("Covoiturage", "Carpool")}</h1>
      <CarpoolNav current="/covoiturage" ok={s.ok} error={s.error ?? (error ? "La recherche n'a pas abouti : réessayez." : undefined)} />

      <form className="space-y-3 rounded-xl bg-white p-4 text-sm font-semibold shadow-sm">
        <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
          <label>{tr("Départ", "From")}<select name="from" defaultValue={s.from ?? ""} className={field}><option value="">{tr("Toutes les villes", "All cities")}</option><CityOptions places={places} /></select></label>
          <label>{tr("Arrivée", "To")}<select name="to" defaultValue={s.to ?? ""} className={field}><option value="">{tr("Toutes les villes", "All cities")}</option><CityOptions places={places} /></select></label>
          <label>{tr("Jour", "Day")}<input name="day" type="date" min={dayPlus(0)} defaultValue={s.day} className={field} /></label>
          <label>{tr("Heure souhaitée", "Preferred time")}<input name="time" type="time" defaultValue={s.time} className={field} /></label>
          <label>{tr("Places", "Seats")}<input name="seats" type="number" min={1} max={8} defaultValue={s.seats ?? 1} className={field} /></label>
          <label>{tr("Trajets", "Trips")}<select name="scope" defaultValue={s.scope ?? "tous"} className={field}><option value="tous">{tr("Tous", "All")}</option><option value="femmes">{tr("Entre femmes", "Women only")}</option><option value="groupes">{tr("Mes groupes", "My groups")}</option></select></label>
        </div>
        <details open={options.length > 0}><summary className="cursor-pointer underline">{tr("Options", "Options")}</summary>
          <div className="mt-2 flex flex-wrap gap-3 font-normal">{Object.entries(TRIP_OPTIONS).map(([k, l]) => <label key={k}><input type="checkbox" name="option" value={k} defaultChecked={options.includes(k)} className="me-1" />{tx(l)}</label>)}</div>
        </details>
        <button className="w-full rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Rechercher", "Search")}</button>
      </form>

      {trips.length === 0 && <p className="text-sm">{tr("Aucun trajet pour cette recherche. Essayez un autre jour, ou regardez les", "No trip for this search. Try another day, or see the")} <Link href="/autocar" className="font-semibold underline">{tr("autocars", "coaches")}</Link>.</p>}
      {!error && trips.length === 0 && s.from && s.to && s.from !== s.to && <WishButton from={s.from} to={s.to} day={/^\d{4}-\d{2}-\d{2}$/.test(s.day ?? "") ? s.day : null} />}
      <div className="space-y-3">
        {trips.map((t) => (
          <Link key={t.id} href={`/covoiturage/trajet/${t.id}?from=${encodeURIComponent(t.origin)}&to=${encodeURIComponent(t.destination)}`} className="block space-y-1 rounded-xl bg-white p-4 shadow-sm">
            <span className="flex flex-wrap items-start justify-between gap-2">
              <span className="font-bold">{t.origin} → {t.destination}<span className="block text-sm font-normal">{fmtDate(t.departs_at)} · {t.km} km · <span className="text-green-700">{tr("environ", "about")} {co2Saved(t.km)} kg {tr("de CO2 évités", "of CO2 avoided")}</span></span></span>
              <span className="text-lg font-extrabold">{fcfa(t.price_fcfa)}<span className="text-xs font-normal"> {tr("/ place", "/ seat")}</span></span>
            </span>
            <span className="block text-sm text-navy/70">{t.driver_name || tr("Conducteur", "Driver")}{t.driver_verified ? tr(" ✓ identité vérifiée", " ✓ identity checked") : ""} · {ratings.get(t.id) ?? driverLevel(t)}{t.vehicle ? ` · ${t.vehicle}` : ""}</span>
            <TrustBadges t={trust.get(t.id)} />
            <span className="block text-xs">
              {t.booked ? <b className="text-green-700">{tr("Déjà réservé ·", "Already booked ·")} </b> : t.mine ? <b>{tr("Votre trajet ·", "Your trip ·")} </b> : null}{t.seats_left} {tr("place(s) ·", "seat(s) ·")} {t.instant_booking ? tr("réservation immédiate", "instant booking") : tr("le conducteur accepte", "the driver accepts")}{t.series_id ? tr(" · trajet régulier", " · regular trip") : ""}{t.women_only ? tr(" · entre femmes", " · women only") : ""}{t.circle ? ` · ${tx(CIRCLE_KINDS[t.circle_kind!])} : ${t.circle}` : ""}
              {(t.trip_origin !== t.origin || t.trip_destination !== t.destination) ? ` ${tr("· étape d'un trajet", "· part of a trip")} ${t.trip_origin} → ${t.trip_destination}` : ""}
            </span>
          </Link>
        ))}
      </div>
      <p className="text-xs text-navy/70">{tr("Paiement par Wallet, gardé jusqu'à la fin du trajet. Annulation : remboursement total à plus de 24 h du départ, 50 % entre 6 h et 24 h, 0 % en dessous.", "Paid by Wallet, held until the trip ends. Cancellation: full refund more than 24 h before departure, 50% between 6 h and 24 h, nothing after that.")}</p>
    </div>
  );
}
