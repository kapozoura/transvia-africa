import DriverLive from "@/components/DriverLive";
import SpotPick from "@/components/SpotPick";
import type { Place as MapPlace } from "@/lib/carte";
import NotificationPermission from "@/components/NotificationPermission";
import { getTr } from "@/lib/langue";
import Link from "next/link";
import CarpoolNav from "@/components/CarpoolNav";
import CarpoolRating from "@/components/CarpoolRating";
import VehicleDocuments from "@/components/VehicleDocuments";
import { CIRCLE_KINDS, DAYS, LUGGAGE, LUGGAGE_SHORT, TRIP_NEEDS, TRIP_OPTIONS, TRIP_STATUS } from "@/lib/carpool";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { createClient } from "@/lib/supabase/server";
import { TrustCard } from "@/components/Trust";
import type { Rate, TrustDetail } from "@/lib/confiance";
import { BOOKING_STATUS_LABELS, ROLE_STATUS } from "@/lib/roles";
import { addVehicle, boardPassenger, cancelSeries, cancelTrip, completeTrip, decideBooking, publishTrip, removeVehicle, saveMeetingPoint, updateTrip } from "../actions";
import CityOptions from "@/components/CityOptions";
import { getPlaces } from "@/lib/pays";

export const dynamic = "force-dynamic";

type Passenger = { booking_id: string; passenger_id: string; passenger_name: string; phone: string | null; seats: number; status: string; from_city: string; to_city: string; luggage: string; needs: string[]; boarded_at: string | null; verified: boolean; unread: number };
type Stats = { trips: number; seats_offered: number; seats_sold: number; net_fcfa: number; pending_fcfa: number; stars: number | null; ratings: number };
type Vehicle = { id: string; plate: string; model: string; color: string; year: number; seats: number; approved: boolean };

export default async function ConducteurPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fcfa } = getTr();
  const supabase = createClient();
  const places = await getPlaces();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  await supabase.rpc("carpool_release");
  const cols = "id, origin, destination, stops, departs_at, seats_total, price_fcfa, instant_booking, status, meeting_point, note, women_only, circle_id, series_id";
  const mine = () => supabase.from("carpool_trips").select(cols).eq("driver_id", user!.id);
  const [{ data: role }, { data: open }, { data: past }, { data: cars }, { data: docRows }, { data: statRows }, { data: circleRows }, { data: women }, { data: trustRows }, { data: rateRows }] = await Promise.all([
    supabase.from("profile_roles").select("status").eq("profile_id", user!.id).eq("role", "conducteur_covoiturage").maybeSingle(),
    mine().eq("status", "ouvert").order("departs_at").limit(40), mine().neq("status", "ouvert").order("departs_at", { ascending: false }).limit(10),
    supabase.from("carpool_vehicles").select("id, plate, model, color, year, seats, approved").eq("owner_id", user!.id).eq("active", true).order("created_at"),
    supabase.from("documents").select(DOC_COLUMNS).eq("owner_id", user!.id).eq("subject", "vehicule").is("replaced_at", null),
    supabase.rpc("carpool_driver_stats"), supabase.rpc("carpool_my_circles"), supabase.from("carpool_women").select("status").eq("profile_id", user!.id).maybeSingle(),
    supabase.rpc("trust_mine", { p_service: "covoiturage" }), supabase.rpc("carpool_reply_mine"),
  ]);
  const trips = [...(open ?? []), ...(past ?? [])];
  const points = (open ?? []).length ? ((await supabase.rpc("points_get", { p_legs: [], p_trips: (open ?? []).map((t) => t.id) })).data ?? []) as MapPlace[] : [];
  const vehicles = (cars ?? []) as Vehicle[];
  const approved = vehicles.filter((v) => v.approved);
  const docs = (docRows ?? []) as Doc[];
  const s = ((statRows ?? []) as Stats[])[0];
  const circles = (circleRows ?? []) as { id: string; name: string; kind: string }[];
  const passengers = new Map(await Promise.all(trips.map(async (t) => [t.id as string, ((await supabase.rpc("carpool_trip_passengers", { p_trip: t.id })).data ?? []) as Passenger[]] as const)));
  const { data: ratingRows } = await supabase.rpc("sec_passenger_ratings", { p_trips: trips.map((t) => t.id) });
  const ratings = new Map(((ratingRows ?? []) as { booking_id: string; stars: number | null; ratings: number; rated: boolean }[]).map((r) => [r.booking_id, r]));
  const active = role?.status === "actif";
  const field = "mt-1 block w-full rounded border px-2 py-2 font-normal";

  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">{tr("Espace conducteur — Covoiturage", "Driver space: Carpooling")}</h1>
      <CarpoolNav current="/covoiturage/conducteur" ok={searchParams.ok} error={searchParams.error} />
      {active && <NotificationPermission compact />}
      {!active && (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">
          {tr("Le rôle « Conducteur Covoiturage » n'est pas actif (", "The “Carpooling driver” role is not active (")}{role ? tx(ROLE_STATUS[role.status]) : tr("non demandé", "not requested")}{tr("). Demandez-le depuis", "). Request it from")}{" "}
          <Link href="/compte" className="underline">{tr("Mon compte", "My account")}</Link> {tr("; l'équipe Transvia le valide après vérification de votre identité.", "; the Transvia team approves it after checking your identity.")}
        </p>
      )}

      {active && s && (
        <section className="grid grid-cols-2 gap-2 text-sm sm:grid-cols-4">
          {([[tr("Gagné sur 30 jours", "Earned in 30 days"), fcfa(s.net_fcfa)], [tr("En attente", "Pending"), fcfa(s.pending_fcfa)], [tr("Places vendues", "Seats sold"), s.seats_offered > 0 ? `${s.seats_sold} ${tr("sur", "out of")} ${s.seats_offered}` : "—"], [tr("Note", "Rating"), s.stars ? `${s.stars} ★ (${s.ratings} ${tr("avis)", "reviews)")}` : tr("pas encore d'avis", "no review yet")]] as [string, string][]).map(([l, v]) => <div key={tx(l)} className="rounded-xl bg-white p-3 shadow-sm"><p className="text-xs">{tx(l)}</p><p className="font-extrabold">{v}</p></div>)}
        </section>
      )}

      {active && <TrustCard t={((trustRows ?? []) as TrustDetail[])[0]} rate={((rateRows ?? []) as Rate[])[0]} />}

      {active && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">{tr("Mon véhicule", "My vehicle")}</h2>
          {vehicles.map((v) => (
            <div key={v.id} className="space-y-1 border-t pt-2">
              <p><b>{v.plate}</b> · {v.model}, {v.color}, {v.year} · {v.seats} {tr("place(s) passagers ·", "passenger seat(s) ·")} <b>{v.approved ? tr("Approuvé", "Approved") : tr("En attente d'approbation Transvia", "Waiting for Transvia's approval")}</b></p>
              <VehicleDocuments vehicleId={v.id} docs={docs} />
              <form action={removeVehicle}><input type="hidden" name="vehicle" value={v.id} /><button className="text-xs underline" type="submit">{tr("Retirer ce véhicule", "Remove this vehicle")}</button></form>
            </div>
          ))}
          <details open={vehicles.length === 0}><summary className="cursor-pointer font-semibold underline">{tr("Ajouter un véhicule", "Add a vehicle")}</summary>
            <form action={addVehicle} className="mt-2 grid grid-cols-2 gap-2 sm:grid-cols-5">
              <input name="model" required minLength={2} maxLength={60} aria-label={tr("Marque et modèle", "Make and model")} placeholder={tr("Marque et modèle", "Make and model")} className="rounded border px-2 py-2" /><input name="plate" required minLength={3} maxLength={20} aria-label={tr("Plaque", "Number plate")} placeholder={tr("Plaque", "Number plate")} className="rounded border px-2 py-2" />
              <input name="color" required minLength={2} maxLength={30} aria-label={tr("Couleur", "Colour")} placeholder={tr("Couleur", "Colour")} className="rounded border px-2 py-2" /><input name="year" type="number" required min={1980} max={2100} aria-label={tr("Année", "Year")} placeholder={tr("Année", "Year")} className="rounded border px-2 py-2" />
              <input name="seats" type="number" required min={1} max={8} aria-label={tr("Places passagers", "Passenger seats")} placeholder={tr("Places passagers", "Passenger seats")} className="rounded border px-2 py-2" />
              <button className="col-span-2 rounded bg-navy px-3 py-2 font-bold text-white sm:col-span-5" type="submit">{tr("Ajouter", "Add")}</button>
            </form>
          </details>
        </section>
      )}

      {active && approved.length > 0 && (
        <details open={(open ?? []).length === 0} className="rounded-xl bg-white p-4 shadow-sm"><summary className="cursor-pointer font-bold">{tr("Publier un trajet", "Publish a trip")}</summary>
          <form action={publishTrip} className="mt-3 space-y-3 text-sm font-semibold">
            <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
              <label>{tr("Départ", "Departure")}<select name="origin" className={field}><CityOptions places={places} /></select></label>
              <label>{tr("Arrivée", "Arrival")}<select name="destination" defaultValue="Bouaké" className={field}><CityOptions places={places} /></select></label>
              <label>{tr("Date et heure", "Date and time")}<input name="departs_at" type="datetime-local" required className={field} /></label>
              <label>{tr("Étape 1", "Stop 1")}<select name="stop" className={field}><option value="">{tr("Aucune", "None")}</option><CityOptions places={places} /></select></label>
              <label>{tr("Étape 2", "Stop 2")}<select name="stop" className={field}><option value="">{tr("Aucune", "None")}</option><CityOptions places={places} /></select></label>
              <label>{tr("Véhicule", "Vehicle")}<select name="vehicle" className={field}>{approved.map((v) => <option key={v.id} value={v.id}>{v.plate} ({v.seats} {tr("places)", "seats)")}</option>)}</select></label>
              <label>{tr("Places", "Seats")}<input name="seats" type="number" required min={1} max={8} defaultValue={3} className={field} /></label>
              <label>{tr("Prix par place", "Price per seat")}<input name="price" type="number" required min={500} step={100} defaultValue={6000} className={field} /></label>
              <label>{tr("Bagage par personne", "Luggage per person")}<select name="luggage" defaultValue="moyen" className={field}>{Object.entries(LUGGAGE).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select></label>
            </div>
            <label className="block">{tr("Point de rencontre", "Meeting point")}<input name="meeting" required minLength={5} maxLength={200} placeholder={tr("Lieu connu et éclairé : station, gare, grande enseigne", "Well-known, well-lit place: petrol station, coach station, big store")} className={field} /></label>
            <fieldset><legend>{tr("Options", "Options")}</legend><div className="mt-1 flex flex-wrap gap-3 font-normal">{Object.entries(TRIP_OPTIONS).map(([k, l]) => <label key={k}><input type="checkbox" name="option" value={k} className="me-1" />{tx(l)}</label>)}</div></fieldset>
            <label className="block">{tr("Visible par", "Visible to")}<select name="audience" className={field}><option value="">{tr("Tout le monde", "Everyone")}</option>{women?.status === "valide" && <option value="femmes">{tr("Entre femmes", "Women only")}</option>}{circles.map((c) => <option key={c.id} value={c.id}>{tx(CIRCLE_KINDS[c.kind])} : {c.name}</option>)}</select></label>
            <fieldset><legend>{tr("Trajet régulier (facultatif)", "Regular trip (optional)")}</legend>
              <div className="mt-1 flex flex-wrap items-center gap-3 font-normal">{DAYS.map(([n, l]) => <label key={n}><input type="checkbox" name="day" value={n} className="me-1" />{tx(l)}</label>)}<label>{tr("pendant", "for")} <select name="weeks" className="rounded border px-2 py-1">{[1, 2, 3, 4].map((n) => <option key={n} value={n}>{n} {tr("semaine(s)", "week(s)")}</option>)}</select></label></div>
              <p className="mt-1 text-xs font-normal">{tr("Un trajet est publié pour chaque jour coché, à partir de la date choisie et à la même heure.", "One trip is published for each ticked day, from the chosen date and at the same time.")}</p>
            </fieldset>
            <label className="block">{tr("Note pour les passagers (facultatif)", "Note for passengers (optional)")}<input name="note" maxLength={300} className={field} /></label>
            <label className="block font-normal"><input type="checkbox" name="instant" defaultChecked className="me-2" />{tr("Réservation immédiate, sans votre accord", "Instant booking, without your approval")}</label>
            <p className="text-xs font-normal">{tr("Le prix est plafonné : c'est un partage de frais. Un passager qui monte ou descend à une étape paie selon la distance. Heure d'Abidjan.", "The price is capped: this is cost sharing. A passenger who gets on or off at a stop pays according to the distance. Abidjan time.")}</p>
            <button className="w-full rounded bg-amber px-4 py-3 font-bold text-navy" type="submit">{tr("Publier", "Publish")}</button>
          </form>
        </details>
      )}
      {active && vehicles.length > 0 && approved.length === 0 && <p className="text-sm font-semibold">{tr("Vous pourrez publier dès que Transvia aura approuvé votre véhicule.", "You can publish as soon as Transvia has approved your vehicle.")}</p>}

      <section className="space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="font-bold">{tr("Mes trajets", "My trips")}</h2>{(open ?? []).length > 0 && <Link href="/covoiturage/embarquement" className="rounded bg-navy px-3 py-2 text-sm font-bold text-white">{tr("Scanner un passager", "Scan a passenger")}</Link>}</div>
        {trips.length === 0 && <p className="text-sm">{tr("Aucun trajet publié.", "No trip published.")}</p>}
        {trips.map((t) => {
          const list = passengers.get(t.id) ?? [];
          const departs = Date.parse(t.departs_at);
          const boarding = t.status === "ouvert" && departs < Date.now() + 2 * 3600000;
          return (
            <div key={t.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
              <p className="text-base font-bold">{[t.origin, ...(t.stops ?? []), t.destination].join(" → ")} <span className="text-xs font-normal">({tx(TRIP_STATUS[t.status])})</span></p>
              <p>{fmtDate(t.departs_at)} · {t.seats_total} {tr("place(s) ·", "seat(s) ·")} {fcfa(t.price_fcfa)} {tr("/ place ·", "/ seat ·")} {t.instant_booking ? tr("réservation immédiate", "instant booking") : tr("sur votre accord", "with your approval")}{t.women_only ? tr(" · entre femmes", " · women only") : ""}{t.circle_id ? ` ${tr("· groupe", "· group")} ${circles.find((c) => c.id === t.circle_id)?.name ?? ""}` : ""}{t.series_id ? tr(" · régulier", " · regular") : ""}</p>
              {t.meeting_point && <p>{tr("Rendez-vous :", "Meeting point:")} {t.meeting_point}</p>}
              {boarding && departs > Date.now() - 24 * 3600000 && list.some((p) => p.status === "confirmee") && <DriverLive key={t.id} kind="covoiturage" ride={t.id} road={departs < Date.now() - 30 * 60000} />}
              <ul className="divide-y">
                {list.map((p) => {
                  const r = ratings.get(p.booking_id);
                  return (
                    <li key={p.booking_id} className="space-y-1 py-2">
                      <p><b>{p.passenger_name}</b>{p.verified ? " ✓" : ""}{r?.stars ? ` · ${r.stars} ★ (${r.ratings} ${tr("avis)", "reviews)")}` : ""} · {p.seats} {tr("place(s) ·", "seat(s) ·")} {p.from_city} → {p.to_city}{p.phone ? <> · <a href={`tel:${p.phone}`} className="underline">{p.phone}</a></> : ""}</p>
                      <p><em>{p.boarded_at && p.status === "confirmee" ? tr("À bord", "On board") : p.status === "confirmee" && t.status === "termine" ? tr("Payé 24 h après le départ, sauf signalement", "Paid 24 h after departure, unless a problem is reported") : tx(BOOKING_STATUS_LABELS[p.status])}</em> {tr("· bagage", "· luggage")} {tr(LUGGAGE_SHORT[p.luggage][0], LUGGAGE_SHORT[p.luggage][1])}{p.needs.length > 0 ? <b> {tr("· besoin :", "· needs:")} {p.needs.map((n) => tx(TRIP_NEEDS[n])).join(", ")}</b> : ""}</p>
                      <div className="flex flex-wrap items-center gap-2">
                        {p.status === "en_attente" && t.status === "ouvert" && (
                          <form action={decideBooking} className="flex gap-1"><input type="hidden" name="booking" value={p.booking_id} /><button name="decision" value="accept" className="rounded bg-green-700 px-3 py-1 font-bold text-white">{tr("Accepter", "Accept")}</button><button name="decision" value="refuse" className="rounded bg-red-600 px-3 py-1 font-bold text-white">{tr("Refuser", "Decline")}</button></form>
                        )}
                        {boarding && p.status === "confirmee" && !p.boarded_at && (
                          <form action={boardPassenger} className="flex gap-1"><input type="hidden" name="booking" value={p.booking_id} /><input name="code" required inputMode="numeric" maxLength={6} aria-label={tr("Code du passager", "Passenger's code")} placeholder={tr("Code du passager", "Passenger's code")} className="w-40 rounded border px-2 py-1" /><button className="rounded bg-green-700 px-3 py-1 font-bold text-white" type="submit">{tr("À bord", "On board")}</button></form>
                        )}
                        <Link href={`/covoiturage/messages/${t.id}?p=${p.passenger_id}`} className="font-semibold underline">{tr("Messages", "Messages")}{p.unread > 0 ? ` (${p.unread})` : ""}</Link>
                        {departs <= Date.now() && ["confirmee", "terminee"].includes(p.status) && <Link href={`/signalements?service=covoiturage&id=${p.booking_id}`} className="font-semibold underline">{tr("Signaler", "Report")}</Link>}
                      </div>
                      {p.status === "terminee" && !r?.rated && <CarpoolRating booking={p.booking_id} label={tr("Noter ce passager", "Rate this passenger")} from="conducteur" />}
                    </li>
                  );
                })}
              </ul>
              {t.status === "ouvert" && (
                <div className="flex flex-wrap items-start gap-2">
                  {departs <= Date.now() && <form action={completeTrip}><input type="hidden" name="trip" value={t.id} /><button className="rounded bg-green-700 px-3 py-1 font-bold text-white" type="submit">{tr("Terminer le trajet", "Finish the trip")}</button></form>}
                  <form action={cancelTrip}><input type="hidden" name="trip" value={t.id} /><button className="rounded border border-red-600 px-3 py-1 font-bold text-red-700" type="submit">{tr("Annuler le trajet", "Cancel the trip")}</button></form>
                  {t.series_id && departs > Date.now() && <form action={cancelSeries}><input type="hidden" name="series" value={t.series_id} /><button className="rounded border border-red-600 px-3 py-1 font-bold text-red-700" type="submit">{tr("Annuler toute la série", "Cancel the whole series")}</button></form>}
                  {(() => { const at = points.find((x) => x.object_id === t.id); return (
                    <details className="w-full rounded bg-sand p-2"><summary className="cursor-pointer font-semibold">{at ? tr("Point de rencontre sur la carte ✓ : voir ou changer", "Meeting point on the map ✓: see or change") : tr("Placer le point de rencontre sur la carte", "Place the meeting point on the map")}</summary>
                      <form action={saveMeetingPoint} className="mt-2 space-y-2 rounded bg-white p-2"><input type="hidden" name="trip" value={t.id} />
                        <SpotPick key={`${t.id}${at?.lat}`} side="depart" zone="" city={t.origin} mine spot={at?.lat != null && at.lon != null ? { lat: at.lat, lon: at.lon } : null} title={`${t.origin}${t.meeting_point ? `, ${t.meeting_point}` : ""}`} />
                        {t.series_id && <label className="block"><input type="checkbox" name="series" defaultChecked className="me-2" />{tr("Aussi pour les autres dates de ce trajet régulier", "Also for the other dates of this regular trip")}</label>}
                        <p className="text-xs text-navy/70">{tr("Seuls les passagers qui ont réservé voient ce point.", "Only passengers who have booked see this point.")}</p>
                        <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Enregistrer le lieu", "Save the place")}</button>
                      </form></details>); })()}
                  {departs > Date.now() && (
                    <details className="w-full"><summary className="cursor-pointer font-semibold underline">{tr("Modifier", "Change")}</summary>
                      <form action={updateTrip} className="mt-2 grid gap-2 font-semibold sm:grid-cols-3"><input type="hidden" name="trip" value={t.id} />
                        <label>{tr("Places", "Seats")}<input name="seats" type="number" required min={1} max={8} defaultValue={t.seats_total} className={field} /></label>
                        <label>{tr("Point de rencontre", "Meeting point")}<input name="meeting" required minLength={5} maxLength={200} defaultValue={t.meeting_point ?? ""} className={field} /></label>
                        <label>{tr("Note", "Rating")}<input name="note" maxLength={300} defaultValue={t.note ?? ""} className={field} /></label>
                        <button className="rounded bg-navy px-3 py-2 font-bold text-white sm:col-span-3" type="submit">{tr("Enregistrer", "Save")}</button>
                      </form>
                    </details>
                  )}
                </div>
              )}
            </div>
          );
        })}
      </section>
    </div>
  );
}
