import Link from "next/link";
import CarpoolNav from "@/components/CarpoolNav";
import CarpoolRating from "@/components/CarpoolRating";
import VehicleDocuments from "@/components/VehicleDocuments";
import { CIRCLE_KINDS, DAYS, LUGGAGE, TRIP_NEEDS, TRIP_OPTIONS, TRIP_STATUS } from "@/lib/carpool";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { createClient } from "@/lib/supabase/server";
import { BOOKING_STATUS_LABELS, CITIES, ROLE_STATUS, fcfa, fmtDate } from "@/lib/roles";
import { addVehicle, boardPassenger, cancelSeries, cancelTrip, completeTrip, decideBooking, publishTrip, removeVehicle, updateTrip } from "../actions";

export const dynamic = "force-dynamic";

type Passenger = { booking_id: string; passenger_id: string; passenger_name: string; phone: string | null; seats: number; status: string; from_city: string; to_city: string; luggage: string; needs: string[]; boarded_at: string | null; verified: boolean; unread: number };
type Stats = { trips: number; seats_offered: number; seats_sold: number; net_fcfa: number; pending_fcfa: number; stars: number | null; ratings: number };
type Vehicle = { id: string; plate: string; model: string; color: string; year: number; seats: number; approved: boolean };

export default async function ConducteurPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  await supabase.rpc("carpool_release");
  const cols = "id, origin, destination, stops, departs_at, seats_total, price_fcfa, instant_booking, status, meeting_point, note, women_only, circle_id, series_id";
  const mine = () => supabase.from("carpool_trips").select(cols).eq("driver_id", user!.id);
  const [{ data: role }, { data: open }, { data: past }, { data: cars }, { data: docRows }, { data: statRows }, { data: circleRows }, { data: women }] = await Promise.all([
    supabase.from("profile_roles").select("status").eq("profile_id", user!.id).eq("role", "conducteur_covoiturage").maybeSingle(),
    mine().eq("status", "ouvert").order("departs_at").limit(40), mine().neq("status", "ouvert").order("departs_at", { ascending: false }).limit(10),
    supabase.from("carpool_vehicles").select("id, plate, model, color, year, seats, approved").eq("owner_id", user!.id).eq("active", true).order("created_at"),
    supabase.from("documents").select(DOC_COLUMNS).eq("owner_id", user!.id).eq("subject", "vehicule").is("replaced_at", null),
    supabase.rpc("carpool_driver_stats"), supabase.rpc("carpool_my_circles"), supabase.from("carpool_women").select("status").eq("profile_id", user!.id).maybeSingle(),
  ]);
  const trips = [...(open ?? []), ...(past ?? [])];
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
      <h1 className="text-2xl font-extrabold">Espace conducteur — Covoiturage</h1>
      <CarpoolNav current="/covoiturage/conducteur" ok={searchParams.ok} error={searchParams.error} />

      {!active && (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">
          Le rôle « Conducteur Covoiturage » n&apos;est pas actif ({role ? ROLE_STATUS[role.status] : "non demandé"}). Demandez-le depuis{" "}
          <Link href="/compte" className="underline">Mon compte</Link> ; l&apos;équipe Transvia le valide après vérification de votre identité.
        </p>
      )}

      {active && s && (
        <section className="grid grid-cols-2 gap-2 text-sm sm:grid-cols-4">
          {([["Gagné sur 30 jours", fcfa(s.net_fcfa)], ["En attente", fcfa(s.pending_fcfa)], ["Places vendues", s.seats_offered > 0 ? `${s.seats_sold} sur ${s.seats_offered}` : "—"], ["Note", s.stars ? `${s.stars} ★ (${s.ratings} avis)` : "pas encore d'avis"]] as [string, string][]).map(([l, v]) => <div key={l} className="rounded-xl bg-white p-3 shadow-sm"><p className="text-xs">{l}</p><p className="font-extrabold">{v}</p></div>)}
        </section>
      )}

      {active && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">Mon véhicule</h2>
          {vehicles.map((v) => (
            <div key={v.id} className="space-y-1 border-t pt-2">
              <p><b>{v.plate}</b> · {v.model}, {v.color}, {v.year} · {v.seats} place(s) passagers · <b>{v.approved ? "Approuvé" : "En attente d'approbation Transvia"}</b></p>
              <VehicleDocuments vehicleId={v.id} docs={docs} />
              <form action={removeVehicle}><input type="hidden" name="vehicle" value={v.id} /><button className="text-xs underline" type="submit">Retirer ce véhicule</button></form>
            </div>
          ))}
          <details open={vehicles.length === 0}><summary className="cursor-pointer font-semibold underline">Ajouter un véhicule</summary>
            <form action={addVehicle} className="mt-2 grid grid-cols-2 gap-2 sm:grid-cols-5">
              <input name="model" required minLength={2} maxLength={60} aria-label="Marque et modèle" placeholder="Marque et modèle" className="rounded border px-2 py-2" /><input name="plate" required minLength={3} maxLength={20} aria-label="Plaque" placeholder="Plaque" className="rounded border px-2 py-2" />
              <input name="color" required minLength={2} maxLength={30} aria-label="Couleur" placeholder="Couleur" className="rounded border px-2 py-2" /><input name="year" type="number" required min={1980} max={2100} aria-label="Année" placeholder="Année" className="rounded border px-2 py-2" />
              <input name="seats" type="number" required min={1} max={8} aria-label="Places passagers" placeholder="Places passagers" className="rounded border px-2 py-2" />
              <button className="col-span-2 rounded bg-navy px-3 py-2 font-bold text-white sm:col-span-5" type="submit">Ajouter</button>
            </form>
          </details>
        </section>
      )}

      {active && approved.length > 0 && (
        <details open={(open ?? []).length === 0} className="rounded-xl bg-white p-4 shadow-sm"><summary className="cursor-pointer font-bold">Publier un trajet</summary>
          <form action={publishTrip} className="mt-3 space-y-3 text-sm font-semibold">
            <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
              <label>Départ<select name="origin" className={field}>{CITIES.map((c) => <option key={c}>{c}</option>)}</select></label>
              <label>Arrivée<select name="destination" defaultValue="Bouaké" className={field}>{CITIES.map((c) => <option key={c}>{c}</option>)}</select></label>
              <label>Date et heure<input name="departs_at" type="datetime-local" required className={field} /></label>
              <label>Étape 1<select name="stop" className={field}><option value="">Aucune</option>{CITIES.map((c) => <option key={c}>{c}</option>)}</select></label>
              <label>Étape 2<select name="stop" className={field}><option value="">Aucune</option>{CITIES.map((c) => <option key={c}>{c}</option>)}</select></label>
              <label>Véhicule<select name="vehicle" className={field}>{approved.map((v) => <option key={v.id} value={v.id}>{v.plate} ({v.seats} places)</option>)}</select></label>
              <label>Places<input name="seats" type="number" required min={1} max={8} defaultValue={3} className={field} /></label>
              <label>Prix par place<input name="price" type="number" required min={500} step={100} defaultValue={6000} className={field} /></label>
              <label>Bagage par personne<select name="luggage" defaultValue="moyen" className={field}>{Object.entries(LUGGAGE).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
            </div>
            <label className="block">Point de rencontre<input name="meeting" required minLength={5} maxLength={200} placeholder="Lieu connu et éclairé : station, gare, grande enseigne" className={field} /></label>
            <fieldset><legend>Options</legend><div className="mt-1 flex flex-wrap gap-3 font-normal">{Object.entries(TRIP_OPTIONS).map(([k, l]) => <label key={k}><input type="checkbox" name="option" value={k} className="mr-1" />{l}</label>)}</div></fieldset>
            <label className="block">Visible par<select name="audience" className={field}><option value="">Tout le monde</option>{women?.status === "valide" && <option value="femmes">Entre femmes</option>}{circles.map((c) => <option key={c.id} value={c.id}>{CIRCLE_KINDS[c.kind]} : {c.name}</option>)}</select></label>
            <fieldset><legend>Trajet régulier (facultatif)</legend>
              <div className="mt-1 flex flex-wrap items-center gap-3 font-normal">{DAYS.map(([n, l]) => <label key={n}><input type="checkbox" name="day" value={n} className="mr-1" />{l}</label>)}<label>pendant <select name="weeks" className="rounded border px-2 py-1">{[1, 2, 3, 4].map((n) => <option key={n} value={n}>{n} semaine(s)</option>)}</select></label></div>
              <p className="mt-1 text-xs font-normal">Un trajet est publié pour chaque jour coché, à partir de la date choisie et à la même heure.</p>
            </fieldset>
            <label className="block">Note pour les passagers (facultatif)<input name="note" maxLength={300} className={field} /></label>
            <label className="block font-normal"><input type="checkbox" name="instant" defaultChecked className="mr-2" />Réservation immédiate, sans votre accord</label>
            <p className="text-xs font-normal">Le prix est plafonné : c&apos;est un partage de frais. Un passager qui monte ou descend à une étape paie selon la distance. Heure d&apos;Abidjan.</p>
            <button className="w-full rounded bg-amber px-4 py-3 font-bold text-navy" type="submit">Publier</button>
          </form>
        </details>
      )}
      {active && vehicles.length > 0 && approved.length === 0 && <p className="text-sm font-semibold">Vous pourrez publier dès que Transvia aura approuvé votre véhicule.</p>}

      <section className="space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="font-bold">Mes trajets</h2>{(open ?? []).length > 0 && <Link href="/covoiturage/embarquement" className="rounded bg-navy px-3 py-2 text-sm font-bold text-white">Scanner un passager</Link>}</div>
        {trips.length === 0 && <p className="text-sm">Aucun trajet publié.</p>}
        {trips.map((t) => {
          const list = passengers.get(t.id) ?? [];
          const departs = Date.parse(t.departs_at);
          const boarding = t.status === "ouvert" && departs < Date.now() + 2 * 3600000;
          return (
            <div key={t.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
              <p className="text-base font-bold">{[t.origin, ...(t.stops ?? []), t.destination].join(" → ")} <span className="text-xs font-normal">({TRIP_STATUS[t.status]})</span></p>
              <p>{fmtDate(t.departs_at)} · {t.seats_total} place(s) · {fcfa(t.price_fcfa)} / place · {t.instant_booking ? "réservation immédiate" : "sur votre accord"}{t.women_only ? " · entre femmes" : ""}{t.circle_id ? ` · groupe ${circles.find((c) => c.id === t.circle_id)?.name ?? ""}` : ""}{t.series_id ? " · régulier" : ""}</p>
              {t.meeting_point && <p>Rendez-vous : {t.meeting_point}</p>}
              <ul className="divide-y">
                {list.map((p) => {
                  const r = ratings.get(p.booking_id);
                  return (
                    <li key={p.booking_id} className="space-y-1 py-2">
                      <p><b>{p.passenger_name}</b>{p.verified ? " ✓" : ""}{r?.stars ? ` · ${r.stars} ★ (${r.ratings} avis)` : ""} · {p.seats} place(s) · {p.from_city} → {p.to_city}{p.phone ? <> · <a href={`tel:${p.phone}`} className="underline">{p.phone}</a></> : ""}</p>
                      <p><em>{p.boarded_at && p.status === "confirmee" ? "À bord" : p.status === "confirmee" && t.status === "termine" ? "Payé 24 h après le départ, sauf signalement" : BOOKING_STATUS_LABELS[p.status]}</em> · bagage {p.luggage}{p.needs.length > 0 ? <b> · besoin : {p.needs.map((n) => TRIP_NEEDS[n]).join(", ")}</b> : ""}</p>
                      <div className="flex flex-wrap items-center gap-2">
                        {p.status === "en_attente" && t.status === "ouvert" && (
                          <form action={decideBooking} className="flex gap-1"><input type="hidden" name="booking" value={p.booking_id} /><button name="decision" value="accept" className="rounded bg-green-600 px-3 py-1 font-bold text-white">Accepter</button><button name="decision" value="refuse" className="rounded bg-red-600 px-3 py-1 font-bold text-white">Refuser</button></form>
                        )}
                        {boarding && p.status === "confirmee" && !p.boarded_at && (
                          <form action={boardPassenger} className="flex gap-1"><input type="hidden" name="booking" value={p.booking_id} /><input name="code" required inputMode="numeric" maxLength={6} aria-label="Code du passager" placeholder="Code du passager" className="w-40 rounded border px-2 py-1" /><button className="rounded bg-green-600 px-3 py-1 font-bold text-white" type="submit">À bord</button></form>
                        )}
                        <Link href={`/covoiturage/messages/${t.id}?p=${p.passenger_id}`} className="font-semibold underline">Messages{p.unread > 0 ? ` (${p.unread})` : ""}</Link>
                        {departs <= Date.now() && ["confirmee", "terminee"].includes(p.status) && <Link href={`/signalements?service=covoiturage&id=${p.booking_id}`} className="font-semibold underline">Signaler</Link>}
                      </div>
                      {p.status === "terminee" && !r?.rated && <CarpoolRating booking={p.booking_id} label="Noter ce passager" from="conducteur" />}
                    </li>
                  );
                })}
              </ul>
              {t.status === "ouvert" && (
                <div className="flex flex-wrap items-start gap-2">
                  {departs <= Date.now() && <form action={completeTrip}><input type="hidden" name="trip" value={t.id} /><button className="rounded bg-green-600 px-3 py-1 font-bold text-white" type="submit">Terminer le trajet</button></form>}
                  <form action={cancelTrip}><input type="hidden" name="trip" value={t.id} /><button className="rounded border border-red-600 px-3 py-1 font-bold text-red-700" type="submit">Annuler le trajet</button></form>
                  {t.series_id && departs > Date.now() && <form action={cancelSeries}><input type="hidden" name="series" value={t.series_id} /><button className="rounded border border-red-600 px-3 py-1 font-bold text-red-700" type="submit">Annuler toute la série</button></form>}
                  {departs > Date.now() && (
                    <details className="w-full"><summary className="cursor-pointer font-semibold underline">Modifier</summary>
                      <form action={updateTrip} className="mt-2 grid gap-2 font-semibold sm:grid-cols-3"><input type="hidden" name="trip" value={t.id} />
                        <label>Places<input name="seats" type="number" required min={1} max={8} defaultValue={t.seats_total} className={field} /></label>
                        <label>Point de rencontre<input name="meeting" required minLength={5} maxLength={200} defaultValue={t.meeting_point ?? ""} className={field} /></label>
                        <label>Note<input name="note" maxLength={300} defaultValue={t.note ?? ""} className={field} /></label>
                        <button className="rounded bg-navy px-3 py-2 font-bold text-white sm:col-span-3" type="submit">Enregistrer</button>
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
