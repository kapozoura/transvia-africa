import type { Metadata } from "next";
import Link from "next/link";
import { ServiceBadge } from "@/components/Icon";
import WishButton from "@/components/WishButton";
import SearchForm from "@/components/SearchForm";
import { frError } from "@/lib/errors";
import { getLang, getT, when } from "@/lib/i18n";
import { COLIS_SERVICE_LABELS, FRET_TRUCK_LABELS, RENTAL_KIND_LABELS, VTC_CATEGORY_LABELS, VTC_ZONES, dayPlus, fcfa } from "@/lib/roles";
import { SERVICES } from "@/lib/services";
import { createClient } from "@/lib/supabase/server";
import CityOptions from "@/components/CityOptions";
import { cityNames, getPlaces } from "@/lib/pays";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Rechercher et voir les prix — Transvia Africa", description: "Horaires et prix des autocars, covoiturages, VTC, colis, fret et locations, sans créer de compte." };
type SP = { type?: string; de?: string; a?: string; jour?: string; fin?: string; kg?: string };
type Combo = { via: string; s1: string; id1: string; company1: string | null; dep1: string; arr1: string; price1: number; s2: string; id2: string; company2: string | null; dep2: string; arr2: string; price2: number; wait_min: number; total_fcfa: number };
type Trip = { service: string; id: string; company: string | null; departs_at: string; arrives_at: string | null; price_fcfa: number; seats_left: number; verified: boolean };
const color = (key: string) => SERVICES.find((s) => s.key === key)!.color;
const TRUCK_EN: Record<string, string> = { plateau: "Flatbed / tipper", semi: "Semi-trailer", citerne: "Tanker", grue: "Crane truck", curage: "Drain cleaning truck" };
const VTC_EN: Record<string, string> = { eco: "Eco", standard: "Standard", confort: "Comfort", premium: "Premium / VIP", xl: "XL (7 seats)", pmr: "Wheelchair accessible" };
const PARCEL_EN: Record<string, string> = { standard: "Standard", express: "Express", fragile: "Fragile", express_fragile: "Express and fragile" };
const KIND_EN: Record<string, string> = { voiture: "Car", utilitaire: "Van", camion: "Truck" };

export default async function SearchPage({ searchParams: s }: { searchParams: SP }) {
  const lang = getLang(), t = getT(lang), supabase = createClient(), places = await getPlaces(), names = cityNames(places);
  const type = ["vtc", "envoi", "location"].includes(s.type ?? "") ? s.type! : "voyage";
  const pick = (v: string | undefined, list: string[], fallback: string) => (v && list.includes(v) ? v : fallback);
  const day = (v: string | undefined) => (v && /^20\d\d-\d\d-\d\d$/.test(v) && !Number.isNaN(Date.parse(v)) ? v : null);
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const tabs: [string, string][] = [["voyage", t("Entre villes", "Between cities")], ["vtc", t("Course à Abidjan", "Ride in Abidjan")], ["envoi", t("Envoyer", "Send goods")], ["location", t("Louer", "Rent")]];
  const box = "grid gap-3 rounded-xl bg-white p-4 text-sm font-semibold shadow-sm sm:grid-cols-2 lg:grid-cols-[1fr_1fr_1fr_auto] sm:items-end", field = "mt-1 block w-full rounded border px-3 py-2 font-normal", go = "rounded bg-amber px-5 py-2 text-base font-bold text-navy";
  const book = (href: string, label: string) => <Link href={href} className="inline-block rounded bg-navy px-4 py-2 text-sm font-bold text-white">{label}</Link>;
  const failed = (e: { message: string; code?: string }) => <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{frError(e)}</p>;

  async function Trips() {
    const from = pick(s.de, names, "Abidjan"), to = pick(s.a, names, "Bouaké"), on = day(s.jour);
    const form = <SearchForm from={from} to={to} day={on ?? ""} />;
    if (from === to) return <>{form}<p className="text-sm">{t("Choisissez deux villes différentes.", "Choose two different cities.")}</p></>;
    const [{ data, error }, combos] = await Promise.all([supabase.rpc("vis_trips", { p_from: from, p_to: to, p_day: on }), supabase.rpc("vis_combo", { p_from: from, p_to: to, p_day: on }).then((r) => (r.data ?? []) as Combo[])]);
    const part = (service: string, id: string, company: string | null, a: string, b: string, dep: string, arr: string, price: number) => (
      <div className="flex flex-wrap items-center justify-between gap-2 border-t pt-2"><div className="flex min-w-0 items-center gap-3"><ServiceBadge name={service} color={color(service)} /><p className="min-w-0"><b>{a} → {b}</b><span className="block text-navy/70">{when(dep, lang)} → {when(arr, lang)} · {service === "autocar" ? company : t("Covoiturage", "Carpool")} · {fcfa(price)}</span></p></div>
        {book(service === "autocar" ? `/autocar/${id}` : `/covoiturage/trajet/${id}?${new URLSearchParams({ from: a, to: b })}`, t("Réserver", "Book"))}</div>);
    const list = ((data ?? []) as Trip[]).sort((a, b) => a.departs_at.localeCompare(b.departs_at));
    return (
      <>{form}{error && failed(error)}
        <h2 className="font-bold">{from} → {to} · {list.length} {t("départ(s)", "departure(s)")}</h2>
        {!error && list.length === 0 && <p className="text-sm">{t("Aucun départ pour cette recherche.", "No departure for this search.")} {on && <Link href={`/recherche?${new URLSearchParams({ de: from, a: to })}`} className="font-semibold underline">{t("Voir tous les jours", "See all days")}</Link>}</p>}
        {!error && list.length === 0 && <WishButton from={from} to={to} day={on} signedIn={Boolean(user)} />}
        {list.map((d) => (
          <div key={d.service + d.id} className="flex flex-wrap items-center justify-between gap-3 rounded-xl bg-white p-4 shadow-sm">
            <div className="flex min-w-0 items-center gap-3"><ServiceBadge name={d.service} color={color(d.service)} />
              <div className="min-w-0"><p className="font-bold">{when(d.departs_at, lang)}</p><p className="text-sm text-navy/70">{d.service === "autocar" ? `${t("Autocar", "Coach")} · ${d.company}` : `${t("Covoiturage", "Carpool")}${d.verified ? t(" · conducteur vérifié", " · verified driver") : ""}`} · {d.seats_left} {t("place(s)", "seat(s)")}</p>{d.arrives_at && <p className="text-xs text-navy/70">{t("Arrivée prévue", "Expected arrival")} {when(d.arrives_at, lang)}</p>}</div></div>
            <div className="ms-auto text-end"><p className="mb-1 text-lg font-extrabold">{fcfa(d.price_fcfa)}</p>{book(d.service === "autocar" ? `/autocar/${d.id}` : `/covoiturage/trajet/${d.id}?${new URLSearchParams({ from, to })}`, t("Réserver", "Book"))}</div>
          </div>
        ))}
        {!error && combos.length > 0 && (
          <details open={list.length === 0} className="space-y-3"><summary className="cursor-pointer font-bold">{t("Voyages avec un changement", "Trips with one change")} ({combos.length})</summary>
            <p className="mt-2 rounded bg-amber/20 p-3 text-sm">{t("Ce sont deux réservations séparées. Si le premier trajet a du retard et que vous ratez le second, le second n'est pas remboursé.", "These are two separate bookings. If the first trip is late and you miss the second one, the second one is not refunded.")}</p>
            {combos.map((c) => (
              <div key={c.id1 + c.id2} className="mt-3 space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
                <p className="flex flex-wrap justify-between gap-2"><span className="font-bold">{t("Changement à", "Change in")} {c.via} · {Math.floor(c.wait_min / 60)} h {String(c.wait_min % 60).padStart(2, "0")} {t("d'attente", "wait")}</span><span className="text-lg font-extrabold">{fcfa(c.total_fcfa)}</span></p>
                {part(c.s1, c.id1, c.company1, from, c.via, c.dep1, c.arr1, c.price1)}
                {part(c.s2, c.id2, c.company2, c.via, to, c.dep2, c.arr2, c.price2)}
              </div>
            ))}
          </details>
        )}
      </>
    );
  }
  async function City() {
    const from = pick(s.de, VTC_ZONES, "Plateau"), to = pick(s.a, VTC_ZONES, "Cocody");
    const { data, error } = from === to ? { data: [], error: null } : await supabase.rpc("vis_vtc", { p_from: from, p_to: to });
    const list = (data ?? []) as { category: string; price_fcfa: number; distance_km: number; minutes: number }[];
    return (
      <><form className={box}><input type="hidden" name="type" value="vtc" />
        <label>{t("Départ", "From")}<select name="de" defaultValue={from} className={field}>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select></label><label>{t("Arrivée", "To")}<select name="a" defaultValue={to} className={field}>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select></label><span /><button className={go}>{t("Voir les prix", "See prices")}</button></form>
        {error && failed(error)}{from === to && <p className="text-sm">{t("Choisissez deux quartiers différents.", "Choose two different areas.")}</p>}
        {list.length > 0 && <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm"><div className="flex items-center gap-3"><ServiceBadge name="vtc" color={color("vtc")} /><p className="font-bold">{from} → {to}<span className="block font-normal text-navy/70">{list[0].distance_km} km · {t("environ", "about")} {list[0].minutes} min</span></p></div>
          {list.map((q) => <p key={q.category} className="flex justify-between border-t pt-2"><span>{t(VTC_CATEGORY_LABELS[q.category] ?? q.category, VTC_EN[q.category] ?? q.category)}</span><b>{fcfa(q.price_fcfa)}</b></p>)}{book(`/vtc?${new URLSearchParams({ from, to })}`, t("Commander", "Order"))}</section>}</>
    );
  }
  async function Goods() {
    const from = pick(s.de, names, "Abidjan"), to = pick(s.a, names, "Bouaké"), kg = Number((s.kg ?? "5").replace(",", "."));
    const { data, error } = from === to ? { data: [], error: null } : await supabase.rpc("vis_goods", { p_from: from, p_to: to, p_kg: Number.isFinite(kg) ? kg : null });
    const list = (data ?? []) as { service: string; label: string; km: number; price_fcfa: number }[];
    const freight = list[0]?.service === "fret";
    return (
      <><form className={box}><input type="hidden" name="type" value="envoi" />
        <label>{t("Départ", "From")}<select name="de" defaultValue={from} className={field}><CityOptions places={places} /></select></label><label>{t("Arrivée", "To")}<select name="a" defaultValue={to} className={field}><CityOptions places={places} /></select></label>
        <label>{t("Poids en kg", "Weight in kg")}<input name="kg" required inputMode="decimal" defaultValue={s.kg ?? "5"} className={field} /></label><button className={go}>{t("Voir les prix", "See prices")}</button></form>
        {error && failed(error)}{from === to && <p className="text-sm">{t("Choisissez deux villes différentes.", "Choose two different cities.")}</p>}
        {list.length > 0 && <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm"><div className="flex items-center gap-3"><ServiceBadge name={list[0].service} color={color(list[0].service)} /><p className="font-bold">{freight ? t("Fret par camion", "Freight by truck") : t("Colis par autocar", "Parcel by coach")}<span className="block font-normal text-navy/70">{from} → {to} · {list[0].km} km</span></p></div>
          {list.map((q) => <p key={q.label} className="flex justify-between border-t pt-2"><span>{freight ? t(FRET_TRUCK_LABELS[q.label], TRUCK_EN[q.label] ?? "Low loader") : t(COLIS_SERVICE_LABELS[q.label] ?? q.label, PARCEL_EN[q.label] ?? q.label)}</span><b>{fcfa(q.price_fcfa)}</b></p>)}
          <p className="text-xs text-navy/70">{freight ? t("Prix indicatif. Vous pouvez aussi comparer les offres des transporteurs.", "Guide price. You can also compare offers from carriers.") : t("De gare à gare, garantie standard comprise. Collecte et livraison à domicile en option.", "Station to station, standard cover included. Home pick-up and delivery are optional.")}</p>
          {book(freight ? `/fret?${new URLSearchParams({ from, to, weight: String(Math.ceil(kg)) })}` : `/colis?${new URLSearchParams({ from, to })}`, freight ? t("Demander un transport", "Request transport") : t("Envoyer un colis", "Send a parcel"))}</section>}</>
    );
  }
  async function Rent() {
    const city = pick(s.de, names, "Abidjan"), start = day(s.jour) ?? dayPlus(1), end = day(s.fin) ?? dayPlus(2);
    const { data, error } = await supabase.rpc("vis_rentals", { p_city: city, p_from: start, p_to: end });
    const list = (data ?? []) as { kind: string; model: string; area: string; price_day_fcfa: number; deposit_fcfa: number; self_drive: boolean; driver_fee_day_fcfa: number | null }[];
    return (
      <><form className={box}><input type="hidden" name="type" value="location" />
        <label>{t("Ville", "City")}<select name="de" defaultValue={city} className={field}><CityOptions places={places} /></select></label><label>{t("Du", "First day")}<input name="jour" type="date" required min={dayPlus(0)} defaultValue={start} className={field} /></label><label>{t("Au (inclus)", "To (included)")}<input name="fin" type="date" required min={dayPlus(0)} defaultValue={end} className={field} /></label><button className={go}>{t("Rechercher", "Search")}</button></form>
        {error && failed(error)}{!error && list.length === 0 && <p className="text-sm">{t("Aucun véhicule libre à ces dates.", "No vehicle available on these dates.")}</p>}
        {!error && list.length === 0 && <WishButton from={city} day={start} end={end} signedIn={Boolean(user)} />}
        {list.map((v, i) => <div key={i} className="flex flex-wrap items-center justify-between gap-3 rounded-xl bg-white p-4 shadow-sm"><div className="flex items-center gap-3"><ServiceBadge name="location" color={color("location")} /><div><p className="font-bold">{v.model}</p><p className="text-sm text-navy/70">{t(RENTAL_KIND_LABELS[v.kind], KIND_EN[v.kind])} · {v.area}{v.self_drive ? ` · ${t("caution", "deposit")} ${fcfa(v.deposit_fcfa)}` : ""}{v.driver_fee_day_fcfa !== null ? ` · ${t("chauffeur", "driver")} ${fcfa(v.driver_fee_day_fcfa)}${t(" par jour", " per day")}` : ""}</p></div></div>
          <div className="ms-auto text-end"><p className="mb-1 text-lg font-extrabold">{fcfa(v.price_day_fcfa)}<span className="text-xs font-normal">{t(" / jour", " / day")}</span></p>{book(`/location?${new URLSearchParams({ city, start, end, kind: v.kind, ...(v.self_drive ? {} : { driver: "1" }) })}`, t("Louer", "Rent"))}</div></div>)}</>
    );
  }
  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-extrabold">{t("Rechercher et voir les prix", "Search and see prices")}</h1>
      <nav aria-label={t("Type de recherche", "Search type")} className="flex gap-2 overflow-x-auto pb-1 text-sm font-semibold">{tabs.map(([k, l]) => <Link key={k} href={`/recherche?type=${k}`} aria-current={k === type ? "page" : undefined} className={`whitespace-nowrap rounded-full px-4 py-2 ${k === type ? "bg-navy text-white" : "bg-white shadow-sm"}`}>{l}</Link>)}</nav>
      {type === "vtc" ? await City() : type === "envoi" ? await Goods() : type === "location" ? await Rent() : await Trips()}
      {!user && <p className="rounded-xl bg-amber/20 p-4 text-sm">{t("Vous pouvez regarder sans compte. Pour réserver, il faut", "You can look around without an account. To book, please")} <Link href="/auth/signup" className="font-bold underline">{t("créer un compte gratuit", "create a free account")}</Link> {t("ou", "or")} <Link href="/auth/login" className="font-bold underline">{t("vous connecter", "sign in")}</Link>.</p>}
    </div>
  );
}
