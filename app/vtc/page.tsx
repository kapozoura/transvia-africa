import { getTr } from "@/lib/langue";
import Link from "next/link";
import FavPick from "@/components/FavPick";
import PayBy from "@/components/PayBy";
import { getFavorites } from "@/lib/favoris";
import { createClient } from "@/lib/supabase/server";
import RideChat, { type Talk } from "@/components/RideChat";
import { TrustBadges } from "@/components/Trust";
import type { Trust } from "@/lib/confiance";
import RideLive from "@/components/RideLive";
import SpotPick from "@/components/SpotPick";
import type { Spot } from "@/lib/carte";
import AutoRefresh from "@/components/AutoRefresh";
import { smsLink, waLink } from "@/lib/phone";
import { VTC_CATEGORY_LABELS, VTC_LOST_LABELS, VTC_STATUS_LABELS, VTC_ZONES, routeText } from "@/lib/roles";
import { cancelRide, declareLost, rateRide, requestRide, returnedLost, saveSpots } from "./actions";

export const dynamic = "force-dynamic";

type Quote = { category: string; price_fcfa: number; distance_km: number; minutes: number };
type Ride = {
  id: string; ref: string; status: string; category: string; pickup: string; dropoff: string; stops: string[]; price_fcfa: number; refunded_fcfa: number; rating: number | null;
  created_at: string; scheduled_at: string | null; launched: boolean; ended_at: string | null; driver_id: string | null; passenger_name: string | null;
};
type Card = { driver_name: string | null; driver_stars: number | null; driver_ratings: number; vehicle: string | null; traveller: string | null; phone: string | null };
type Lost = { id: string; ride_id: string; description: string; status: string; answer: string | null };
type Params = { from?: string; to?: string; s1?: string; s2?: string; at?: string; ok?: string; error?: string };

const OPEN = ["demande", "acceptee", "arrivee", "en_cours"];

export default async function VtcPage({ searchParams }: { searchParams: Params }) {
  const { tr, tx, fmtDate, fcfa } = getTr();
  const supabase = createClient();
  await supabase.rpc("vtc_sweep");
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const cols = "id, ref, status, category, pickup, dropoff, stops, price_fcfa, refunded_fcfa, rating, created_at, scheduled_at, launched, ended_at, driver_id, passenger_name";
  const [{ data: openRows }, { data: pastRows }, { data: lostRows }] = await Promise.all([
    supabase.from("vtc_rides").select(cols).eq("passenger_id", user!.id).in("status", OPEN),
    supabase.from("vtc_rides").select(cols).eq("passenger_id", user!.id).in("status", ["terminee", "annulee_passager", "annulee_chauffeur", "expiree"]).order("created_at", { ascending: false }).limit(20),
    supabase.from("vtc_lost_items").select("id, ride_id, description, status, answer").eq("passenger_id", user!.id).order("created_at"),
  ]);
  const when = (r: Ride) => r.scheduled_at ?? r.created_at;
  const open = ((openRows ?? []) as Ride[]).sort((a, b) => when(a).localeCompare(when(b)));
  const past = (pastRows ?? []) as Ride[];
  const lost = (lostRows ?? []) as Lost[];
  const details = await Promise.all(open.map(async (r) => {
    const [card, pin, fee, trust] = await Promise.all([supabase.rpc("vtc_ride_card", { p_ride: r.id }), supabase.rpc("vtc_my_pin", { p_ride: r.id }), supabase.rpc("vtc_cancel_fee", { p_ride: r.id }), supabase.rpc("trust_rides", { p_rides: [r.id] })]);
    return { card: ((card.data ?? []) as Card[])[0], pin: (pin.data as string) ?? null, fee: fee.data as number | null, trust: ((trust.data ?? []) as Trust[])[0] };
  }));
  const talks = new Map((((await supabase.rpc("vtc_talks", { p_rides: [...open, ...past.filter((r) => r.status === "terminee").slice(0, 5)].map((r) => r.id) })).data ?? []) as Talk[]).map((t) => [t.ride_id, t]));
  const spots = open.length ? ((await supabase.rpc("vtc_spots_get", { p_rides: open.map((r) => r.id) })).data ?? []) as Spot[] : [];
  const people = (await getFavorites()).filter((f) => f.kind === "personne");
  const immediate = open.some((r) => !r.scheduled_at);

  const { from, to, at } = searchParams;
  const stops = [searchParams.s1, searchParams.s2].filter(Boolean) as string[];
  const quote = from && to ? await supabase.rpc("vtc_quote_trip", { p_pickup: from, p_dropoff: to, p_stops: stops }) : null;
  const quotes = (quote?.data ?? []) as Quote[];
  const Zone = ({ name, label, value, optional }: { name: string; label: string; value?: string; optional?: boolean }) => (
    <label className="text-sm font-semibold">{label}
      <select name={name} defaultValue={value ?? ""} className="mt-1 block w-full rounded border px-2 py-2 font-normal">{optional && <option value="">{tr("Aucun", "None")}</option>}{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select>
    </label>
  );

  return (
    <div className="space-y-5">
      {open.length > 0 && quotes.length === 0 && <AutoRefresh />}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{tr("VTC", "City ride")}</h1>
        <div className="flex flex-wrap gap-3 text-sm font-semibold"><Link href="/vtc/series" className="underline">{tr("Course qui se répète", "Repeating ride")}</Link><Link href="/vtc/chauffeur" className="underline">{tr("Espace chauffeur", "Driver area")}</Link><Link href="/vtc/flotte" className="underline">{tr("Espace flotte", "Fleet area")}</Link></div>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}

      {open.map((r, n) => {
        const { card, pin, fee, trust } = details[n];
        const booked = r.status === "acceptee" && !r.launched;
        const label = r.status === "demande" && r.scheduled_at ? tr("Recherche d'un chauffeur : vous serez prévenu", "Looking for a driver: we will notify you") : booked ? VTC_STATUS_LABELS.programmee : tx(VTC_STATUS_LABELS[r.status]);
        const message = `${tr("Bonjour", "Hello")} ${r.passenger_name}${tr(", votre VTC Transvia", ", your Transvia ride")} ${routeText(r)}${r.scheduled_at ? ` ${tr("est prévu le", "is planned for")} ${fmtDate(r.scheduled_at)}` : tr(" arrive", " is on its way")}${tr(". Véhicule :", ". Vehicle:")} ${card?.vehicle}${tr(". Code à donner au chauffeur une fois sur place :", ". Code to give the driver once at the car:")} ${pin}`;
        return (
          <section key={r.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
            <p className="text-sm font-bold text-amber-700">{label}</p>
            <p className="font-bold">{routeText(r)} <span className="text-sm font-normal">· {tx(VTC_CATEGORY_LABELS[r.category])} · {fcfa(r.price_fcfa)}</span></p>
            {r.scheduled_at && <p className="text-sm">{tr("Prise en charge :", "Pick-up:")} <b>{fmtDate(r.scheduled_at)}</b> {tr("(heure d'Abidjan)", "(Abidjan time)")}</p>}
            {r.passenger_name && <p className="text-sm">{tr("Pour", "For")} <b>{r.passenger_name}</b>{card?.phone ? `, ${card.phone}` : ""}</p>}
            {r.status !== "demande" && card && <p className="text-sm">{tr("Chauffeur :", "Driver:")} <b>{card.driver_name}</b>{card.driver_stars ? ` (${card.driver_stars} ★, ${card.driver_ratings} ${tr("avis)", "reviews)")}` : ""} · {card.vehicle}</p>}
            {r.status !== "demande" && r.launched && (() => { const s = spots.find((x) => x.ride_id === r.id && x.side === (r.status === "en_cours" ? "arrivee" : "depart")); return <RideLive ride={r.id} stage={r.status === "en_cours" ? "route" : r.status === "arrivee" ? "arrive" : "approche"} goal={s?.lat != null && s.lon != null ? { lat: s.lat, lon: s.lon } : null} />; })()}
            {r.status !== "demande" && <TrustBadges t={trust} />}
            <RideChat t={talks.get(r.id)} />
            {pin && r.status !== "demande" && (
              <p className="rounded bg-amber/20 p-3 text-center">{tr("Code de prise en charge, à donner au chauffeur seulement une fois devant le véhicule :", "Pick-up code, to give the driver only once you are at the car:")} <b className="text-2xl tracking-widest">{pin}</b></p>
            )}
            {pin && r.status !== "demande" && r.passenger_name && card?.phone && (
              <p className="flex flex-wrap items-center gap-2 text-sm">{tr("Envoyer le code à", "Send the code to")} {r.passenger_name} :
                <a href={waLink(card.phone, message)} target="_blank" rel="noreferrer" className="rounded bg-green-700 px-3 py-2 font-bold text-white">WhatsApp</a>
                <a href={smsLink(card.phone, message)} className="rounded bg-navy px-3 py-2 font-bold text-white">SMS</a>
              </p>
            )}
            {r.status !== "demande" && <p className="text-sm font-semibold"><Link href="/securite" className="underline">{tr("Partager ce trajet ou SOS", "Share this trip or SOS")}</Link>{!booked && <> · <Link href={`/signalements?service=vtc&id=${r.id}`} className="underline">{tr("Signaler un problème", "Report a problem")}</Link></>}</p>}
            <details className="rounded bg-sand p-3 text-sm"><summary className="cursor-pointer font-semibold">{spots.some((s) => s.ride_id === r.id) ? tr("Lieu exact indiqué ✓ : voir ou changer", "Exact place given ✓: see or change") : tr("Indiquer le lieu exact au chauffeur", "Give the driver the exact place")}</summary>
              <form action={saveSpots} className="mt-3 space-y-3 rounded bg-white p-2">
                <input type="hidden" name="ride" value={r.id} />
                {(r.status === "en_cours" ? ["arrivee" as const] : ["depart" as const, "arrivee" as const]).map((side) => { const s = spots.find((x) => x.ride_id === r.id && x.side === side); return <SpotPick key={side} side={side} zone={side === "depart" ? r.pickup : r.dropoff} spot={s?.lat != null && s.lon != null ? { lat: s.lat, lon: s.lon } : null} note={s?.note} />; })}
                <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Enregistrer le lieu", "Save the place")}</button>
              </form>
            </details>
            {fee !== null && fee !== undefined && (
              <form action={cancelRide}>
                <input type="hidden" name="ride" value={r.id} />
                <button className="rounded border border-red-600 px-3 py-1 text-sm font-bold text-red-700" type="submit">{tr("Annuler la course", "Cancel the ride")}</button>
                <span className="ms-2 text-xs text-navy/70">{fee === 0 ? tr("Remboursement intégral", "Full refund") : `${tr("Frais de", "Fee of")} ${fcfa(fee)}`}{booked && fee === 0 ? tr(", gratuit jusqu'à 2 h avant", ", free up to 2 h before") : ""}</span>
              </form>
            )}
          </section>
        );
      })}

      <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{immediate ? tr("Programmer une autre course", "Schedule another ride") : tr("Où allez-vous ?", "Where are you going?")}</h2>
        <form className="grid grid-cols-2 gap-3">
          <Zone name="from" label={tr("Départ", "From")} value={from ?? "Plateau"} /><Zone name="to" label={tr("Arrivée", "To")} value={to ?? "Cocody"} />
          <Zone name="s1" label={tr("Arrêt 1", "Stop 1")} value={searchParams.s1} optional /><Zone name="s2" label={tr("Arrêt 2", "Stop 2")} value={searchParams.s2} optional />
          <label className="col-span-2 text-sm font-semibold">{tr("Date et heure (vide = maintenant)", "Date and time (empty = now)")}
            <input name="at" type="datetime-local" required={immediate} defaultValue={at} className="mt-1 block w-full rounded border px-2 py-2 font-normal" />
          </label>
          <button className="col-span-2 rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Voir les tarifs", "See prices")}</button>
        </form>
        {quote?.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{quote.error.code === "P0001" ? tx(quote.error.message) : tr("Tarif indisponible : réessayez.", "Price unavailable: try again.")}</p>}
        {quotes.length > 0 && (
          <form action={requestRide} className="space-y-3 border-t pt-3">
            <input type="hidden" name="pickup" value={from} /><input type="hidden" name="dropoff" value={to} /><input type="hidden" name="at" value={at ?? ""} />
            {stops.map((s, i) => <input key={i} type="hidden" name="stop" value={s} />)}
            <p className="text-sm"><b>{[from, ...stops, to].join(" → ")}</b> · {quotes[0].distance_km} {tr("km · environ", "km · about")} {quotes[0].minutes} min · {at ? fmtDate(`${at}:00Z`) : tr("maintenant", "now")}</p>
            <div className="divide-y rounded border">
              {quotes.map((q) => (
                <label key={q.category} className="flex items-center justify-between px-3 py-2"><span><input type="radio" name="category" value={q.category} defaultChecked={q.category === "standard"} className="me-2" />{tx(VTC_CATEGORY_LABELS[q.category])}</span><b>{fcfa(q.price_fcfa)}</b></label>
              ))}
            </div>
            <SpotPick key={`d${from}`} side="depart" zone={from!} /><SpotPick key={`a${to}`} side="arrivee" zone={to!} />
            <p className="text-xs text-navy/70">{tr("Le prix ne change pas. Le chauffeur voit ces lieux après avoir accepté la course, et ils sont effacés à la fin.", "The price does not change. The driver sees these places after accepting the ride, and they are deleted at the end.")}</p>
            <fieldset className="space-y-2 text-sm">
              <legend className="font-semibold">{tr("Pour qui ?", "Who is it for?")}</legend>
              <label className="me-4"><input type="radio" name="who" value="moi" defaultChecked className="me-2" />{tr("Moi", "Me")}</label>
              <label><input type="radio" name="who" value="autre" className="me-2" />{tr("Un proche", "Someone else")}</label>
              <FavPick label={tr("Mes favoris", "My favourites")} items={people.map((p) => ({ id: p.id, label: p.name, values: { name: p.name, phone: p.phone ?? "" } }))} />
              <div className="flex flex-wrap gap-2">
                <input name="name" maxLength={60} aria-label={tr("Nom du proche", "Their name")} placeholder={tr("Nom du proche", "Their name")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" />
                <input name="phone" type="tel" maxLength={22} aria-label={tr("Téléphone du proche", "Their phone")} placeholder={tr("Téléphone du proche", "Their phone")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" />
              </div>
              <p className="text-xs text-navy/70">{tr("Pour un proche, le chauffeur voit son nom et son téléphone pendant la course seulement.", "For someone else, the driver sees their name and phone during the ride only.")}</p>
            </fieldset>
<PayBy service="vtc" />
            <button className="w-full rounded bg-amber px-4 py-3 font-bold text-navy" type="submit">{at ? tr("Programmer et payer", "Schedule and pay") : tr("Commander et payer", "Order and pay")}</button>
            <p className="text-xs text-navy/70">{tr("Le prix est débité de votre Wallet et gardé jusqu'à l'arrivée.", "The price is taken from your Wallet and held until arrival.")} {at ? tr("Sans chauffeur 15 minutes avant l'heure, vous êtes remboursé en totalité.", "If there is no driver 15 minutes before the time, you get a full refund.") : tr("Sans chauffeur au bout de 10 minutes, vous êtes remboursé en totalité.", "If there is no driver after 10 minutes, you get a full refund.")}</p>
          </form>
        )}
      </section>

      <section className="space-y-2">
        <h2 className="font-bold">{tr("Mes courses passées", "My past rides")}</h2>
        {past.length === 0 && <p className="text-sm text-navy/70">{tr("Aucune course pour le moment.", "No ride yet.")}</p>}
        {past.map((r) => {
          const items = lost.filter((o) => o.ride_id === r.id);
          const recent = r.status === "terminee" && Date.parse(r.ended_at ?? r.created_at) > Date.now() - 7 * 86400000;
          return (
            <div key={r.id} className="space-y-1 rounded-xl bg-white p-3 text-sm shadow-sm">
              <p className="font-semibold">{routeText(r)} · {fcfa(r.price_fcfa)} <span className="text-xs font-normal">({r.ref})</span></p>
              <p className="text-xs text-navy/70">{fmtDate(when(r))} · {tx(VTC_STATUS_LABELS[r.status])}{r.passenger_name ? ` ${tr("· pour", "· for")} ${r.passenger_name}` : ""}{r.refunded_fcfa > 0 ? ` ${tr("· remboursé", "· refunded")} ${fcfa(r.refunded_fcfa)}` : ""}</p>
              {r.status === "terminee" && !r.rating && (
                <form action={rateRide} className="flex flex-wrap items-center gap-2">
                  <input type="hidden" name="ride" value={r.id} />
                  <select name="rating" aria-label={tr("Note", "Rating")} defaultValue="5" className="rounded border px-2 py-1">{[5, 4, 3, 2, 1].map((n) => <option key={n} value={n}>{n} ★</option>)}</select>
                  <input name="comment" aria-label={tr("Commentaire", "Comment")} placeholder={tr("Commentaire (facultatif)", "Comment (optional)")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-1" />
                  <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{tr("Noter", "Rate")}</button>
                </form>
              )}
              <RideChat t={talks.get(r.id)} />
              {r.rating && <p className="text-xs">{tr("Votre note :", "Your rating:")} {r.rating} ★</p>}
              {items.map((o) => (
                <form key={o.id} action={returnedLost} className="rounded bg-sand p-2">
                  <input type="hidden" name="id" value={o.id} />
                  <p>{tr("Objet perdu :", "Lost item:")} <b>{o.description}</b> · {tx(VTC_LOST_LABELS[o.status])}{o.answer ? ` : ${o.answer}` : ""}</p>
                  {o.status !== "rendu" && <button className="font-semibold underline" type="submit">{tr("J'ai récupéré mon objet", "I got my item back")}</button>}
                </form>
              ))}
              {recent && items.length < 3 && (
                <details><summary className="cursor-pointer text-xs font-semibold underline">{tr("Objet oublié dans le véhicule ?", "Left something in the car?")}</summary>
                  <form action={declareLost} className="mt-1 flex flex-wrap gap-2"><input type="hidden" name="ride" value={r.id} /><input name="description" required minLength={5} maxLength={300} aria-label={tr("Description de l'objet", "Description of the item")} placeholder={tr("Décrivez l'objet", "Describe the item")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-1" /><button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{tr("Déclarer", "Report it")}</button></form>
                </details>
              )}
              {r.driver_id && <Link href={`/signalements?service=vtc&id=${r.id}`} className="text-xs font-semibold underline">{tr("Signaler un problème", "Report a problem")}</Link>}
            </div>
          );
        })}
      </section>
    </div>
  );
}
