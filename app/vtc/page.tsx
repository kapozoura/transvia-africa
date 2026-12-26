import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import AutoRefresh from "@/components/AutoRefresh";
import { VTC_CATEGORY_LABELS, VTC_LOST_LABELS, VTC_STATUS_LABELS, VTC_ZONES, fcfa, fmtDate, routeText } from "@/lib/roles";
import { cancelRide, declareLost, rateRide, requestRide, returnedLost } from "./actions";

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
// Numéro ivoirien à 10 chiffres : indicatif 225 pour WhatsApp.
const waNumber = (p: string) => (/^0\d{9}$/.test(p) ? `225${p}` : p.replace(/^\+|^00/, ""));

export default async function VtcPage({ searchParams }: { searchParams: Params }) {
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
    const [card, pin, fee] = await Promise.all([supabase.rpc("vtc_ride_card", { p_ride: r.id }), supabase.rpc("vtc_my_pin", { p_ride: r.id }), supabase.rpc("vtc_cancel_fee", { p_ride: r.id })]);
    return { card: ((card.data ?? []) as Card[])[0], pin: (pin.data as string) ?? null, fee: fee.data as number | null };
  }));
  const immediate = open.some((r) => !r.scheduled_at);

  const { from, to, at } = searchParams;
  const stops = [searchParams.s1, searchParams.s2].filter(Boolean) as string[];
  const quote = from && to ? await supabase.rpc("vtc_quote_trip", { p_pickup: from, p_dropoff: to, p_stops: stops }) : null;
  const quotes = (quote?.data ?? []) as Quote[];
  const Zone = ({ name, label, value, optional }: { name: string; label: string; value?: string; optional?: boolean }) => (
    <label className="text-sm font-semibold">{label}
      <select name={name} defaultValue={value ?? ""} className="mt-1 block w-full rounded border px-2 py-2 font-normal">{optional && <option value="">Aucun</option>}{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select>
    </label>
  );

  return (
    <div className="space-y-5">
      {open.length > 0 && quotes.length === 0 && <AutoRefresh />}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">VTC</h1>
        <div className="flex gap-3 text-sm font-semibold"><Link href="/vtc/chauffeur" className="underline">Espace chauffeur</Link><Link href="/vtc/flotte" className="underline">Espace flotte</Link></div>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}

      {open.map((r, n) => {
        const { card, pin, fee } = details[n];
        const booked = r.status === "acceptee" && !r.launched;
        const label = r.status === "demande" && r.scheduled_at ? "Recherche d'un chauffeur : vous serez prévenu" : booked ? VTC_STATUS_LABELS.programmee : VTC_STATUS_LABELS[r.status];
        const message = `Bonjour ${r.passenger_name}, votre VTC Transvia ${routeText(r)}${r.scheduled_at ? ` est prévu le ${fmtDate(r.scheduled_at)}` : " arrive"}. Véhicule : ${card?.vehicle}. Code à donner au chauffeur une fois sur place : ${pin}`;
        return (
          <section key={r.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
            <p className="text-sm font-bold text-amber-700">{label}</p>
            <p className="font-bold">{routeText(r)} <span className="text-sm font-normal">· {VTC_CATEGORY_LABELS[r.category]} · {fcfa(r.price_fcfa)}</span></p>
            {r.scheduled_at && <p className="text-sm">Prise en charge : <b>{fmtDate(r.scheduled_at)}</b> (heure d&apos;Abidjan)</p>}
            {r.passenger_name && <p className="text-sm">Pour <b>{r.passenger_name}</b>{card?.phone ? `, ${card.phone}` : ""}</p>}
            {r.status !== "demande" && card && <p className="text-sm">Chauffeur : <b>{card.driver_name}</b>{card.driver_stars ? ` (${card.driver_stars} ★, ${card.driver_ratings} avis)` : ""} · {card.vehicle}</p>}
            {pin && r.status !== "demande" && (
              <p className="rounded bg-amber/20 p-3 text-center">Code de prise en charge, à donner au chauffeur seulement une fois devant le véhicule : <b className="text-2xl tracking-widest">{pin}</b></p>
            )}
            {pin && r.status !== "demande" && r.passenger_name && card?.phone && (
              <p className="flex flex-wrap items-center gap-2 text-sm">Envoyer le code à {r.passenger_name} :
                <a href={`https://wa.me/${waNumber(card.phone)}?text=${encodeURIComponent(message)}`} target="_blank" rel="noreferrer" className="rounded bg-green-600 px-3 py-2 font-bold text-white">WhatsApp</a>
                <a href={`sms:${card.phone}?body=${encodeURIComponent(message)}`} className="rounded bg-navy px-3 py-2 font-bold text-white">SMS</a>
              </p>
            )}
            {r.status !== "demande" && <p className="text-sm font-semibold"><Link href="/securite" className="underline">Partager ce trajet ou SOS</Link>{!booked && <> · <Link href={`/signalements?service=vtc&id=${r.id}`} className="underline">Signaler un problème</Link></>}</p>}
            {fee !== null && fee !== undefined && (
              <form action={cancelRide}>
                <input type="hidden" name="ride" value={r.id} />
                <button className="rounded border border-red-600 px-3 py-1 text-sm font-bold text-red-700" type="submit">Annuler la course</button>
                <span className="ml-2 text-xs text-navy/60">{fee === 0 ? "Remboursement intégral" : `Frais de ${fcfa(fee)}`}{booked && fee === 0 ? ", gratuit jusqu'à 2 h avant" : ""}</span>
              </form>
            )}
          </section>
        );
      })}

      <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{immediate ? "Programmer une autre course" : "Où allez-vous ?"}</h2>
        <form className="grid grid-cols-2 gap-3">
          <Zone name="from" label="Départ" value={from ?? "Plateau"} /><Zone name="to" label="Arrivée" value={to ?? "Cocody"} />
          <Zone name="s1" label="Arrêt 1" value={searchParams.s1} optional /><Zone name="s2" label="Arrêt 2" value={searchParams.s2} optional />
          <label className="col-span-2 text-sm font-semibold">Date et heure (vide = maintenant)
            <input name="at" type="datetime-local" required={immediate} defaultValue={at} className="mt-1 block w-full rounded border px-2 py-2 font-normal" />
          </label>
          <button className="col-span-2 rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Voir les tarifs</button>
        </form>
        {quote?.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{quote.error.code === "P0001" ? quote.error.message : "Tarif indisponible : réessayez."}</p>}
        {quotes.length > 0 && (
          <form action={requestRide} className="space-y-3 border-t pt-3">
            <input type="hidden" name="pickup" value={from} /><input type="hidden" name="dropoff" value={to} /><input type="hidden" name="at" value={at ?? ""} />
            {stops.map((s, i) => <input key={i} type="hidden" name="stop" value={s} />)}
            <p className="text-sm"><b>{[from, ...stops, to].join(" → ")}</b> · {quotes[0].distance_km} km · environ {quotes[0].minutes} min · {at ? fmtDate(`${at}:00Z`) : "maintenant"}</p>
            <div className="divide-y rounded border">
              {quotes.map((q) => (
                <label key={q.category} className="flex items-center justify-between px-3 py-2"><span><input type="radio" name="category" value={q.category} defaultChecked={q.category === "standard"} className="mr-2" />{VTC_CATEGORY_LABELS[q.category]}</span><b>{fcfa(q.price_fcfa)}</b></label>
              ))}
            </div>
            <fieldset className="space-y-2 text-sm">
              <legend className="font-semibold">Pour qui ?</legend>
              <label className="mr-4"><input type="radio" name="who" value="moi" defaultChecked className="mr-2" />Moi</label>
              <label><input type="radio" name="who" value="autre" className="mr-2" />Un proche</label>
              <div className="flex flex-wrap gap-2">
                <input name="name" maxLength={60} aria-label="Nom du proche" placeholder="Nom du proche" className="min-w-0 flex-1 rounded border px-3 py-2" />
                <input name="phone" type="tel" maxLength={22} aria-label="Téléphone du proche" placeholder="Téléphone du proche" className="min-w-0 flex-1 rounded border px-3 py-2" />
              </div>
              <p className="text-xs text-navy/60">Pour un proche, le chauffeur voit son nom et son téléphone pendant la course seulement.</p>
            </fieldset>
            <button className="w-full rounded bg-amber px-4 py-3 font-bold text-navy" type="submit">{at ? "Programmer et payer" : "Commander et payer"}</button>
            <p className="text-xs text-navy/60">Le prix est débité de votre Wallet et gardé jusqu&apos;à l&apos;arrivée. {at ? "Sans chauffeur 15 minutes avant l'heure, vous êtes remboursé en totalité." : "Sans chauffeur au bout de 10 minutes, vous êtes remboursé en totalité."}</p>
          </form>
        )}
      </section>

      <section className="space-y-2">
        <h2 className="font-bold">Mes courses passées</h2>
        {past.length === 0 && <p className="text-sm text-navy/60">Aucune course pour le moment.</p>}
        {past.map((r) => {
          const items = lost.filter((o) => o.ride_id === r.id);
          const recent = r.status === "terminee" && Date.parse(r.ended_at ?? r.created_at) > Date.now() - 7 * 86400000;
          return (
            <div key={r.id} className="space-y-1 rounded-xl bg-white p-3 text-sm shadow-sm">
              <p className="font-semibold">{routeText(r)} · {fcfa(r.price_fcfa)} <span className="text-xs font-normal">({r.ref})</span></p>
              <p className="text-xs text-navy/70">{fmtDate(when(r))} · {VTC_STATUS_LABELS[r.status]}{r.passenger_name ? ` · pour ${r.passenger_name}` : ""}{r.refunded_fcfa > 0 ? ` · remboursé ${fcfa(r.refunded_fcfa)}` : ""}</p>
              {r.status === "terminee" && !r.rating && (
                <form action={rateRide} className="flex flex-wrap items-center gap-2">
                  <input type="hidden" name="ride" value={r.id} />
                  <select name="rating" aria-label="Note" defaultValue="5" className="rounded border px-2 py-1">{[5, 4, 3, 2, 1].map((n) => <option key={n} value={n}>{n} ★</option>)}</select>
                  <input name="comment" aria-label="Commentaire" placeholder="Commentaire (facultatif)" className="min-w-0 flex-1 rounded border px-2 py-1" />
                  <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">Noter</button>
                </form>
              )}
              {r.rating && <p className="text-xs">Votre note : {r.rating} ★</p>}
              {items.map((o) => (
                <form key={o.id} action={returnedLost} className="rounded bg-sand p-2">
                  <input type="hidden" name="id" value={o.id} />
                  <p>Objet perdu : <b>{o.description}</b> · {VTC_LOST_LABELS[o.status]}{o.answer ? ` : ${o.answer}` : ""}</p>
                  {o.status !== "rendu" && <button className="font-semibold underline" type="submit">J&apos;ai récupéré mon objet</button>}
                </form>
              ))}
              {recent && items.length < 3 && (
                <details><summary className="cursor-pointer text-xs font-semibold underline">Objet oublié dans le véhicule ?</summary>
                  <form action={declareLost} className="mt-1 flex flex-wrap gap-2"><input type="hidden" name="ride" value={r.id} /><input name="description" required minLength={5} maxLength={300} aria-label="Description de l'objet" placeholder="Décrivez l'objet" className="min-w-0 flex-1 rounded border px-2 py-1" /><button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">Déclarer</button></form>
                </details>
              )}
              {r.driver_id && <Link href={`/signalements?service=vtc&id=${r.id}`} className="text-xs font-semibold underline">Signaler un problème</Link>}
            </div>
          );
        })}
      </section>
    </div>
  );
}
