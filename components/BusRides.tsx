import Link from "next/link";
import FavPick from "@/components/FavPick";
import PayBy from "@/components/PayBy";
import { bookBusRide } from "@/app/autocar/actions";
import { frError } from "@/lib/errors";
import { getFavorites } from "@/lib/favoris";
import { getTr } from "@/lib/langue";
import { VTC_CATEGORY_LABELS, VTC_STATUS_LABELS, VTC_ZONES } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

type Ride = { id: string; kind: string; status: string; launched: boolean; at: string; pickup: string; dropoff: string; price: number };
type Options = { can_go: boolean; can_back: boolean; station_zone: string | null; rides: Ride[] };
type Quote = { category: string; price_fcfa: number; distance_km: number; minutes: number; at: string; pickup: string; dropoff: string };

// VTC vers la gare ou depuis la gare, rattaché au billet : son heure suit celle de l'autocar.
export default async function BusRides({ booking, query }: { booking: string; query: { vtc?: string; zone?: string; station?: string } }) {
  const { tr, tx, fmtDate, fcfa } = getTr();
  const supabase = createClient();
  const o = (((await supabase.rpc("bus_ride_options", { p_booking: booking })).data ?? []) as Options[])[0];
  if (!o || (!o.can_go && !o.can_back && o.rides.length === 0)) return null;
  const free = (kind: string) => !o.rides.some((r) => r.kind === kind && r.status !== "terminee");
  const kinds = [...(o.can_go && free("aller") ? ["aller"] : []), ...(o.can_back && free("retour") ? ["retour"] : [])];
  const kind = kinds.includes(query.vtc ?? "") ? query.vtc! : null;
  const quote = kind && query.zone ? await supabase.rpc("bus_ride_quote", { p_booking: booking, p_kind: kind, p_zone: query.zone, p_station: query.station || null }) : null;
  const quotes = (quote?.data ?? []) as Quote[];
  const homes = kinds.length > 0 ? (await getFavorites()).filter((f) => f.kind === "adresse" && f.city === "Abidjan" && f.zone) : [];
  const field = "mt-1 block w-full rounded border px-2 py-2 font-normal";
  return (
    <section id="vtc" className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm print:hidden">
      <h2 className="text-base font-bold">{tr("VTC pour la gare", "City ride to or from the station")}</h2>
      {o.rides.map((r) => (
        <div key={r.id} className="rounded border-2 border-amber p-3">
          <p className="font-bold">{r.kind === "aller" ? tr("Vers la gare", "To the station") : tr("Depuis la gare", "From the station")} : {fmtDate(r.at)}</p>
          <p>{r.pickup} → {r.dropoff} · {fcfa(r.price)} · {r.status === "demande" ? tr("nous cherchons un chauffeur", "we are looking for a driver") : tx(r.status === "acceptee" && !r.launched ? VTC_STATUS_LABELS.programmee : VTC_STATUS_LABELS[r.status])}</p>
          {r.status !== "terminee" && <p><Link href="/vtc" className="font-semibold underline">{tr("Voir le chauffeur, le code, ou annuler", "See the driver, the code, or cancel")}</Link></p>}
        </div>
      ))}
      {kinds.map((k) => (
        <details key={k} open={kind === k}>
          <summary className="cursor-pointer rounded border border-navy px-3 py-2 font-bold">{k === "aller" ? tr("Réserver un VTC pour aller à la gare", "Book a ride to the station") : tr("Réserver un VTC à l'arrivée", "Book a ride on arrival")}</summary>
          <form action={`/autocar/billets/${booking}#vtc`} className="mt-2 grid gap-2 font-semibold sm:grid-cols-2">
            <input type="hidden" name="vtc" value={k} />
            <label>{k === "aller" ? tr("Où vous prendre ?", "Where do we pick you up?") : tr("Où vous déposer ?", "Where do we drop you off?")}<select name="zone" defaultValue={kind === k ? query.zone : homes[0]?.zone ?? "Cocody"} className={field}>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select></label>
            {o.station_zone ? <p className="self-end pb-2 font-normal">{tr("Gare de la compagnie :", "Company's station:")} <b>{o.station_zone}</b></p>
              : <label>{tr("Quartier de la gare", "Area of the station")}<select name="station" defaultValue={kind === k ? query.station : "Adjamé"} className={field}>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select></label>}
            <div className="flex flex-wrap gap-2 sm:col-span-2"><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Voir les prix", "See prices")}</button><FavPick label={tr("Mes adresses", "My addresses")} items={homes.map((h) => ({ id: h.id, label: h.name, values: { zone: h.zone! } }))} /></div>
          </form>
          {kind === k && quote?.error && <p role="alert" className="mt-2 rounded bg-red-50 p-3 font-semibold text-red-700">{tx(frError(quote.error))}</p>}
          {kind === k && quotes.length > 0 && (
            <form action={bookBusRide} className="mt-3 space-y-3 border-t pt-3">
              <input type="hidden" name="booking" value={booking} /><input type="hidden" name="kind" value={k} /><input type="hidden" name="zone" value={query.zone} /><input type="hidden" name="station" value={query.station ?? ""} />
              <p><b>{quotes[0].pickup} → {quotes[0].dropoff}</b> · {quotes[0].distance_km} km · {tr("environ", "about")} {quotes[0].minutes} min<br />{tr("Prise en charge :", "Pick-up:")} <b>{fmtDate(quotes[0].at)}</b></p>
              <div className="divide-y rounded border">{quotes.map((q) => <label key={q.category} className="flex items-center justify-between px-3 py-2"><span><input type="radio" name="category" value={q.category} defaultChecked={q.category === "standard"} className="me-2" />{tx(VTC_CATEGORY_LABELS[q.category])}</span><b>{fcfa(q.price_fcfa)}</b></label>)}</div>
              <PayBy service="vtc" />
              <button className="w-full rounded bg-amber px-4 py-3 font-bold text-navy" type="submit">{tr("Réserver et payer le VTC", "Book and pay for the ride")}</button>
              <p className="text-xs text-navy/70">{k === "aller" ? tr("Arrivée prévue à la gare 45 minutes avant le départ.", "Expected at the station 45 minutes before departure.") : tr("Le chauffeur vous attend 20 minutes après l'arrivée prévue.", "The driver meets you 20 minutes after the expected arrival.")} {tr("Si la compagnie change l'horaire ou annonce un retard, l'heure du VTC change aussi, tant que le chauffeur n'est pas parti. Si elle annule le départ, le VTC est remboursé.", "If the company changes the time or announces a delay, the ride time changes too, as long as the driver has not left. If it cancels the departure, the ride is refunded.")} {k === "aller" ? tr("Correspondance garantie : si vous êtes prêt à l'heure et que le VTC vous fait rater l'autocar, Transvia vous rend le prix du billet, 100 000 FCFA au plus, sans démarche.", "Guaranteed connection: if you are ready on time and the ride makes you miss the coach, Transvia refunds the ticket price, 100,000 FCFA at most, with no claim to make.") : ""}</p>
            </form>
          )}
        </details>
      ))}
    </section>
  );
}
