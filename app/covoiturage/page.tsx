import Link from "next/link";
import CarpoolNav from "@/components/CarpoolNav";
import { CIRCLE_KINDS, TRIP_OPTIONS, driverLevel, type Trip } from "@/lib/carpool";
import { createClient } from "@/lib/supabase/server";
import { CITIES, dayPlus, fcfa, fmtDate } from "@/lib/roles";

export const dynamic = "force-dynamic";

type SP = { from?: string; to?: string; day?: string; time?: string; seats?: string; scope?: string; option?: string | string[]; ok?: string; error?: string };

export default async function CovoituragePage({ searchParams: s }: { searchParams: SP }) {
  const supabase = createClient();
  const options = ([] as string[]).concat(s.option ?? []);
  const { data, error } = await supabase.rpc("carpool_search", {
    p_origin: s.from || null, p_destination: s.to || null, p_day: /^\d{4}-\d{2}-\d{2}$/.test(s.day ?? "") ? s.day : null, p_seats: Number(s.seats) || 1, p_time: /^\d{2}:\d{2}/.test(s.time ?? "") ? s.time : null, p_options: options, p_scope: s.scope || "tous",
  });
  const trips = (data ?? []) as Trip[];
  const { data: ratingRows } = await supabase.rpc("sec_driver_ratings", { p_trips: trips.map((t) => t.id) });
  const ratings = new Map(((ratingRows ?? []) as { trip_id: string; stars: number; ratings: number }[]).map((r) => [r.trip_id, `${r.stars} ★ (${r.ratings} avis)`]));
  const field = "mt-1 block w-full rounded border px-2 py-2 font-normal";

  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">Covoiturage</h1>
      <CarpoolNav current="/covoiturage" ok={s.ok} error={s.error ?? (error ? "La recherche n'a pas abouti : réessayez." : undefined)} />

      <form className="space-y-3 rounded-xl bg-white p-4 text-sm font-semibold shadow-sm">
        <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
          <label>Départ<select name="from" defaultValue={s.from ?? ""} className={field}><option value="">Toutes les villes</option>{CITIES.map((c) => <option key={c}>{c}</option>)}</select></label>
          <label>Arrivée<select name="to" defaultValue={s.to ?? ""} className={field}><option value="">Toutes les villes</option>{CITIES.map((c) => <option key={c}>{c}</option>)}</select></label>
          <label>Jour<input name="day" type="date" min={dayPlus(0)} defaultValue={s.day} className={field} /></label>
          <label>Heure souhaitée<input name="time" type="time" defaultValue={s.time} className={field} /></label>
          <label>Places<input name="seats" type="number" min={1} max={8} defaultValue={s.seats ?? 1} className={field} /></label>
          <label>Trajets<select name="scope" defaultValue={s.scope ?? "tous"} className={field}><option value="tous">Tous</option><option value="femmes">Entre femmes</option><option value="groupes">Mes groupes</option></select></label>
        </div>
        <details open={options.length > 0}><summary className="cursor-pointer underline">Options</summary>
          <div className="mt-2 flex flex-wrap gap-3 font-normal">{Object.entries(TRIP_OPTIONS).map(([k, l]) => <label key={k}><input type="checkbox" name="option" value={k} defaultChecked={options.includes(k)} className="mr-1" />{l}</label>)}</div>
        </details>
        <button className="w-full rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Rechercher</button>
      </form>

      {trips.length === 0 && <p className="text-sm">Aucun trajet pour cette recherche. Essayez un autre jour, ou regardez les <Link href="/autocar" className="font-semibold underline">autocars</Link>.</p>}
      <div className="space-y-3">
        {trips.map((t) => (
          <Link key={t.id} href={`/covoiturage/trajet/${t.id}?from=${encodeURIComponent(t.origin)}&to=${encodeURIComponent(t.destination)}`} className="block space-y-1 rounded-xl bg-white p-4 shadow-sm">
            <span className="flex flex-wrap items-start justify-between gap-2">
              <span className="font-bold">{t.origin} → {t.destination}<span className="block text-sm font-normal">{fmtDate(t.departs_at)} · {t.km} km</span></span>
              <span className="text-lg font-extrabold">{fcfa(t.price_fcfa)}<span className="text-xs font-normal"> / place</span></span>
            </span>
            <span className="block text-sm text-navy/70">{t.driver_name || "Conducteur"}{t.driver_verified ? " ✓ identité vérifiée" : ""} · {ratings.get(t.id) ?? driverLevel(t)}{t.vehicle ? ` · ${t.vehicle}` : ""}</span>
            <span className="block text-xs">
              {t.booked ? <b className="text-green-700">Déjà réservé · </b> : t.mine ? <b>Votre trajet · </b> : null}{t.seats_left} place(s) · {t.instant_booking ? "réservation immédiate" : "le conducteur accepte"}{t.series_id ? " · trajet régulier" : ""}{t.women_only ? " · entre femmes" : ""}{t.circle ? ` · ${CIRCLE_KINDS[t.circle_kind!]} : ${t.circle}` : ""}
              {(t.trip_origin !== t.origin || t.trip_destination !== t.destination) ? ` · étape d'un trajet ${t.trip_origin} → ${t.trip_destination}` : ""}
            </span>
          </Link>
        ))}
      </div>
      <p className="text-xs text-navy/60">Paiement par Wallet, gardé jusqu&apos;à la fin du trajet. Annulation : remboursement total à plus de 24 h du départ, 50 % entre 6 h et 24 h, 0 % en dessous.</p>
    </div>
  );
}
