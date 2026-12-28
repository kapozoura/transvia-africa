import { getTr } from "@/lib/langue";
import Link from "next/link";
import VehicleDocuments from "@/components/VehicleDocuments";
import { TEAM_LABELS, toLocalInput } from "@/lib/bus";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { createClient } from "@/lib/supabase/server";
import { BUS_DEPARTURE_LABELS, ROLE_STATUS, VTC_ZONES } from "@/lib/roles";
import { addDriver, addTeam, addVehicle, assignDriver, cancelDeparture, publishDeparture, registerCompany, removeDriver, removeTeam, replyRating, saveCompany, setSales, setStation, updateDeparture } from "../actions";
import CityOptions from "@/components/CityOptions";
import { getPlaces } from "@/lib/pays";

export const dynamic = "force-dynamic";

type Space = { id: string; name: string; phone: string | null; address: string | null; my_role: string };
type Dep = { id: string; origin: string; destination: string; departs_at: string; arrives_at: string; price_fcfa: number; status: string; delay_min: number; sales_open: boolean; vehicle_id: string; plate: string; seats: number; sold: number; boarded: number; driver_id: string | null; driver_name: string | null; amount_fcfa: number };
type Net = { others: number; trips: number; fill: number | null; on_time: number | null; cancelled: number | null; stars: number | null; net_fill: number | null; net_on_time: number | null; net_cancelled: number | null; net_stars: number | null };
type Card = { id: string; problem: string | null; stars: number | null; ratings: number; trips: number; on_time: number };
type Person = { id: string; full_name: string; phone: string | null; kind: string };
type Stats = { done: number; seats_done: number; sold_done: number; net_fcfa: number; commission_fcfa: number; refunded_fcfa: number; upcoming: number; sold_upcoming: number; held_fcfa: number };
type Rating = { booking_id: string; route: string; departs_at: string; stars: number; comment: string; reply: string | null; hidden: boolean; average: number; ratings: number };
type Vehicle = { id: string; plate: string; model: string; seats: number; approved: boolean };

export default async function CompagniePage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fcfa } = getTr();
  const supabase = createClient();
  const places = await getPlaces();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data: role }, { data: spaces }] = await Promise.all([
    supabase.from("profile_roles").select("status").eq("profile_id", user!.id).eq("role", "compagnie").maybeSingle(),
    supabase.rpc("bus_my_space"),
  ]);
  const space = ((spaces ?? []) as Space[])[0];
  const owner = space?.my_role === "proprietaire";
  const manager = owner || space?.my_role === "gestionnaire";
  const [deps, people, stats, cars, docRows] = space
    ? await Promise.all([
        supabase.rpc("bus_company_departures").then((r) => (r.data ?? []) as Dep[]),
        supabase.rpc("bus_company_people").then((r) => (r.data ?? []) as Person[]),
        supabase.rpc("bus_company_stats", { p_days: 30 }).then((r) => ((r.data ?? []) as Stats[])[0]),
        supabase.from("bus_vehicles").select("id, plate, model, seats, approved").eq("company_id", space.id).order("created_at").then((r) => (r.data ?? []) as Vehicle[]),
        supabase.from("documents").select(DOC_COLUMNS).eq("owner_id", user!.id).eq("subject", "vehicule").is("replaced_at", null).then((r) => (r.data ?? []) as Doc[]),
      ])
    : [[] as Dep[], [] as Person[], undefined, [] as Vehicle[], [] as Doc[]];
  const ratings = manager ? (((await supabase.rpc("bus_company_ratings")).data ?? []) as Rating[]) : [];
  const net = manager ? ((await supabase.rpc("bus_network_compare", { p_days: 30 })).data ?? [])[0] as Net | undefined : undefined;
  const station = manager ? ((await supabase.rpc("bus_station_get")).data as string | null) : null;
  const cards = new Map(manager ? (((await supabase.rpc("bus_driver_cards")).data ?? []) as Card[]).map((x) => [x.id, x]) : []);
  const drivers = people.filter((p) => p.kind === "chauffeur");
  const team = people.filter((p) => p.kind !== "chauffeur");
  const approved = cars.filter((v) => v.approved);
  const open = deps.filter((d) => ["programme", "en_route"].includes(d.status));
  const past = deps.filter((d) => !["programme", "en_route"].includes(d.status));
  const DriverSelect = ({ value }: { value?: string | null }) => (
    <select name="driver" defaultValue={value ?? ""} aria-label={tr("Chauffeur", "Driver")} className="w-60 max-w-full rounded border px-2 py-2"><option value="">{tr("Sans chauffeur", "No driver")}</option>{drivers.map((p) => <option key={p.id} value={p.id} disabled={Boolean(cards.get(p.id)?.problem) && p.id !== value}>{p.full_name || tr("Sans nom", "No name")}{cards.get(p.id)?.problem ? ` (${tr("dossier incomplet", "file incomplete")})` : ""}</option>)}</select>
  );

  const DriverLine = ({ c }: { c?: Card }) => c ? (
    <span className="block text-xs">{c.problem ? <b className="text-red-700">{tx(c.problem)}</b> : <span className="text-green-700">{tr("Dossier validé", "File approved")}</span>} · {c.stars ? `${c.stars} ★ (${c.ratings})` : tr("pas encore de note", "no rating yet")} · {c.trips} {tr("trajet(s) en 30 jours", "trip(s) in 30 days")}{c.trips > 0 ? `, ${Math.round((c.on_time / c.trips) * 100)} % ${tr("à l'heure", "on time")}` : ""}</span>
  ) : null;

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{space?.name ?? tr("Espace compagnie", "Company space")}</h1>
        <div className="flex flex-wrap gap-3 text-sm font-semibold"><Link href="/autocar/chauffeur" className="underline">{tr("Embarquement", "Boarding")}</Link>{space && <><Link href="/autocar/guichet" className="underline">{tr("Vente au guichet", "Ticket desk sales")}</Link><Link href="/autocar/bagages" className="underline">{tr("Bagages en soute", "Bags in the hold")}</Link><Link href="/autocar/file" className="underline">{tr("File d'attente en gare", "Station queue")}</Link></>}{space && <Link href="/autocar/gare" className="underline">{tr("Quais et objets trouvés", "Platforms and lost property")}</Link>}<Link href="/colis/gare" className="underline">{tr("Colis en gare", "Parcels at the station")}</Link>{space && <Link href="/colis/tournees" className="underline">{tr("Tournées des coursiers", "Courier rounds")}</Link>}</div>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}

      {!space && role?.status !== "actif" && (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">
          {tr("Le rôle « Compagnie de transport » n'est pas actif (", "The “Transport company” role is not active (")}{role ? tx(ROLE_STATUS[role.status]) : tr("non demandé", "not requested")}{tr("). Demandez-le depuis", "). Request it from")}{" "}
          <Link href="/compte" className="underline">{tr("Mon compte", "My account")}</Link>{tr(". Si vous travaillez pour une compagnie, elle doit vous ajouter à son équipe.", ". If you work for a company, it must add you to its team.")}
        </p>
      )}
      {!space && role?.status === "actif" && (
        <form action={registerCompany} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          <h2 className="font-bold">{tr("Créer ma compagnie", "Create my company")}</h2>
          <input name="name" required aria-label={tr("Nom de la compagnie", "Company name")} placeholder={tr("Nom de la compagnie", "Company name")} className="w-full rounded border px-3 py-2" />
          <input name="phone" aria-label={tr("Téléphone", "Phone")} placeholder={tr("Téléphone", "Phone")} className="w-full rounded border px-3 py-2" />
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Créer", "Create")}</button>
        </form>
      )}

      {space && !owner && <p className="text-sm font-semibold">{tr("Votre rôle :", "Your role:")} {tx(TEAM_LABELS[space.my_role])}</p>}
      {stats && (
        <section className="grid grid-cols-2 gap-2 sm:grid-cols-4">
          {[[tr("Départs à venir", "Upcoming departures"), String(stats.upcoming)], [tr("Sièges vendus à venir", "Seats sold, upcoming"), String(stats.sold_upcoming)], [tr("Argent gardé en attente", "Money held for now"), fcfa(stats.held_fcfa)], [tr("Reçu en 30 jours, net", "Received in 30 days, net"), fcfa(stats.net_fcfa)],
            [tr("Départs terminés, 30 jours", "Departures completed, 30 days"), String(stats.done)], [tr("Remplissage, 30 jours", "Seats filled, 30 days"), stats.seats_done > 0 ? `${Math.round((100 * stats.sold_done) / stats.seats_done)} %` : "—"], [tr("Commission Transvia", "Transvia commission"), fcfa(stats.commission_fcfa)], [tr("Remboursé aux voyageurs", "Refunded to passengers"), fcfa(stats.refunded_fcfa)],
          ].map(([l, v]) => <div key={tx(l)} className="rounded-xl bg-white p-3 shadow-sm"><p className="text-xs text-navy/70">{tx(l)}</p><p className="text-lg font-extrabold">{v}</p></div>)}
        </section>
      )}

      {net && net.trips > 0 && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">{tr("Ma compagnie et le réseau, 30 jours", "My company and the network, 30 days")}</h2>
          <table className="w-full"><thead className="text-xs text-navy/70"><tr><th scope="col" className="py-1 text-start font-normal"><span className="sr-only">{tr("Mesure", "Measure")}</span></th><th scope="col" className="text-end font-normal">{tr("Vous", "You")}</th><th scope="col" className="text-end font-normal">{tr("Moyenne des autres", "Average of the others")}</th></tr></thead>
            <tbody>{([[tr("Remplissage", "Seats filled"), net.fill, net.net_fill, 1, " %"], [tr("À l'heure (15 min au plus)", "On time (15 min at most)"), net.on_time, net.net_on_time, 1, " %"], [tr("Départs annulés", "Departures cancelled"), net.cancelled, net.net_cancelled, -1, " %"], [tr("Note des voyageurs", "Passenger rating"), net.stars, net.net_stars, 1, " ★"]] as [string, number | null, number | null, number, string][]).map(([l, a, b, way, u]) => {
              const gap = a !== null && b !== null ? Math.sign(Number(a) - Number(b)) * way : 0;
              return <tr key={l} className="border-t"><th scope="row" className="py-2 text-start font-normal">{l}</th><td className={`text-end font-bold ${gap > 0 ? "text-green-700" : gap < 0 ? "text-red-700" : ""}`}>{a === null ? "—" : `${a}${u}`}{gap !== 0 && <span className="block text-xs font-normal">{gap > 0 ? tr("mieux", "better") : tr("moins bien", "worse")}</span>}</td><td className="text-end align-top pt-2">{b === null ? "—" : `${b}${u}`}</td></tr>;
            })}</tbody></table>
          {net.others < 3 && <p className="text-xs text-navy/70">{tr("La moyenne s'affiche quand au moins trois autres compagnies ont roulé sur la période, pour que personne ne devine les chiffres d'une seule.", "The average appears once at least three other companies have run trips over the period, so that nobody can guess the figures of a single one.")}</p>}
        </section>
      )}

      {space && (
        <section className="space-y-3">
          <h2 className="font-bold">{tr("Départs à venir (", "Upcoming departures (")}{open.length})</h2>
          {open.length === 0 && <p className="text-sm text-navy/70">{tr("Aucun départ prévu.", "No departure planned.")}</p>}
          {open.map((d) => (
            <div key={d.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
              <div className="flex flex-wrap justify-between gap-2">
                <p className="text-base font-bold">{d.origin} → {d.destination}</p>
                <p className="font-semibold">{d.status === "programme" && !d.sales_open ? tr("Vente suspendue", "Sales paused") : tx(BUS_DEPARTURE_LABELS[d.status])}</p>
              </div>
              <p>{fmtDate(d.departs_at)}{d.delay_min > 0 ? ` ${tr("· retard +", "· delay +")}${d.delay_min} min` : ""} · {fcfa(d.price_fcfa)} {tr("par siège ·", "per seat ·")} {d.plate} · {d.driver_name ?? tr("sans chauffeur", "no driver")}</p>
              <p><b>{d.sold}/{d.seats}</b> {tr("sièges vendus", "seats sold")}{d.boarded > 0 ? `, ${d.boarded} ${tr("embarqué(s)", "boarded")}` : ""}{manager ? ` · ${fcfa(d.amount_fcfa)} ${tr("payés en ligne", "paid online")}` : ""}</p>
              {manager && d.status === "programme" && (
                <>
                  <div className="flex flex-wrap gap-2">
                    <form action={assignDriver} className="flex flex-wrap gap-1"><input type="hidden" name="departure" value={d.id} /><DriverSelect value={d.driver_id} /><button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Affecter", "Assign")}</button></form>
                    <form action={setSales}><input type="hidden" name="departure" value={d.id} /><button name="open" value={d.sales_open ? "no" : "yes"} className="rounded border px-3 py-2 font-bold">{d.sales_open ? tr("Suspendre la vente", "Pause sales") : tr("Reprendre la vente", "Resume sales")}</button></form>
                  </div>
                  <details>
                    <summary className="cursor-pointer font-semibold">{tr("Modifier l'horaire, le prix ou l'autocar", "Change the time, the price or the coach")}</summary>
                    <form action={updateDeparture} className="mt-2 grid gap-2 rounded bg-sand p-3 sm:grid-cols-2">
                      <input type="hidden" name="departure" value={d.id} />
                      <label>{tr("Départ", "Departure")}<input name="departs_at" type="datetime-local" required defaultValue={toLocalInput(d.departs_at)} className="mt-1 block w-full rounded border px-2 py-2" /></label>
                      <label>{tr("Arrivée", "Arrival")}<input name="arrives_at" type="datetime-local" required defaultValue={toLocalInput(d.arrives_at)} className="mt-1 block w-full rounded border px-2 py-2" /></label>
                      <label>{tr("Prix par siège", "Price per seat")}<input name="price" type="number" min={500} max={200000} step={100} required defaultValue={d.price_fcfa} className="mt-1 block w-full rounded border px-2 py-2" /></label>
                      <label>{tr("Autocar", "Coach")}<select name="vehicle" defaultValue={d.vehicle_id} className="mt-1 block w-full rounded border px-2 py-2">{approved.map((v) => <option key={v.id} value={v.id}>{v.plate} ({v.seats} {tr("places)", "seats)")}</option>)}</select></label>
                      <p className="text-xs sm:col-span-2">{tr("Les billets déjà vendus gardent leur prix. Si vous changez l'heure de départ, les voyageurs sont prévenus. À partir d'une heure d'écart, ils peuvent annuler et être remboursés à 100 %.", "Tickets already sold keep their price. If you change the departure time, passengers are notified. From one hour of difference, they can cancel and get a 100% refund.")}</p>
                      <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button>
                    </form>
                  </details>
                  <details>
                    <summary className="cursor-pointer font-semibold text-red-700">{tr("Annuler ce départ", "Cancel this departure")}</summary>
                    <form action={cancelDeparture} className="mt-2 space-y-2 rounded bg-red-50 p-3"><input type="hidden" name="departure" value={d.id} />
                      <p>{d.sold > 0 ? `${d.sold} ${tr("siège(s) vendu(s) : tous les voyageurs seront remboursés à 100 %.", "seat(s) sold: all passengers will get a 100% refund.")}` : tr("Aucun billet vendu.", "No ticket sold.")} {tr("C'est définitif.", "This cannot be undone.")}</p>
                      <button className="rounded bg-red-600 px-3 py-2 font-bold text-white" type="submit">{tr("Confirmer l'annulation", "Confirm the cancellation")}</button></form>
                  </details>
                </>
              )}
            </div>
          ))}
        </section>
      )}

      {manager && (
        <>
          <form action={publishDeparture} className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">{tr("Publier un départ", "Publish a departure")}</h2>
            {approved.length === 0 ? <p>{tr("Il faut d'abord un autocar approuvé par Transvia.", "You first need a coach approved by Transvia.")}</p> : (
              <>
                <div className="grid gap-2 sm:grid-cols-2">
                  <label>{tr("De", "From")}<select name="origin" className="mt-1 block w-full rounded border px-2 py-2"><CityOptions places={places} /></select></label>
                  <label>{tr("À", "Destination")}<select name="destination" defaultValue="Bouaké" className="mt-1 block w-full rounded border px-2 py-2"><CityOptions places={places} /></select></label>
                  <label>{tr("Départ", "Departure")}<input name="departs_at" type="datetime-local" required className="mt-1 block w-full rounded border px-2 py-2" /></label>
                  <label>{tr("Arrivée", "Arrival")}<input name="arrives_at" type="datetime-local" required className="mt-1 block w-full rounded border px-2 py-2" /></label>
                  <label>{tr("Prix par siège", "Price per seat")}<input name="price" type="number" min={500} max={200000} step={100} required defaultValue={7000} className="mt-1 block w-full rounded border px-2 py-2" /></label>
                  <label>{tr("Autocar", "Coach")}<select name="vehicle" className="mt-1 block w-full rounded border px-2 py-2">{approved.map((v) => <option key={v.id} value={v.id}>{v.plate} ({v.seats} {tr("places)", "seats)")}</option>)}</select></label>
                </div>
                <div className="flex flex-wrap items-center gap-2"><DriverSelect /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Publier", "Publish")}</button></div>
                <p className="text-xs text-navy/70">{tr("Horaires en heure d'Abidjan.", "Times are Abidjan time.")}{places.length > 1 ? ` ${tr("Entre deux pays : prévoyez le temps de la frontière, vos autorisations de transport international et l'assurance valable dans les deux pays. Les colis ne sont pas acceptés sur ces départs.", "Between two countries: allow time for the border, your international transport permits and insurance valid in both countries. Parcels are not accepted on these departures.")}` : ""}</p>
              </>
            )}
          </form>

          <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">{tr("Autocars (", "Coaches (")}{cars.length})</h2>
            {cars.map((v) => (
              <div key={v.id} className="space-y-1 border-t pt-2">
                <p>{v.plate} — {v.model} ({v.seats} {tr("places) ·", "seats) ·")} <b>{v.approved ? tr("Approuvé", "Approved") : tr("En attente d'approbation Transvia", "Waiting for Transvia's approval")}</b></p>
                {owner && <VehicleDocuments vehicleId={v.id} docs={docRows} />}
              </div>
            ))}
            {!owner && <p className="text-xs text-navy/70">{tr("Les papiers des autocars sont déposés par le propriétaire.", "The coach documents are uploaded by the owner.")}</p>}
            <form action={addVehicle} className="flex flex-wrap gap-2 border-t pt-3">
              <input name="plate" required aria-label={tr("Plaque", "Number plate")} placeholder={tr("Plaque", "Number plate")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />
              <input name="model" required aria-label={tr("Modèle", "Model")} placeholder={tr("Modèle", "Model")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />
              <input name="seats" type="number" min={8} max={60} defaultValue={52} aria-label={tr("Nombre de places", "Number of seats")} className="w-20 rounded border px-2 py-2" />
              <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Ajouter", "Add")}</button>
            </form>
          </section>

          <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">{tr("Chauffeurs (", "Drivers (")}{drivers.length})</h2>
            {drivers.map((p) => <form key={p.id} action={removeDriver} className="flex justify-between gap-2 border-t pt-2"><input type="hidden" name="person" value={p.id} /><span><b>{p.full_name || tr("Sans nom", "No name")}</b>{p.phone ? ` · ${p.phone}` : ""}<DriverLine c={cards.get(p.id)} /></span><button className="self-start font-semibold underline" type="submit">{tr("Retirer", "Remove")}</button></form>)}
            <p className="text-xs text-navy/70">{tr("Un chauffeur doit faire valider son permis et son certificat médical par Transvia avant un nouveau départ. Vous voyez l'état du dossier, pas les documents.", "A driver must have their licence and medical certificate approved by Transvia before a new departure. You see the state of the file, not the documents.")}</p>
            <form action={addDriver} className="flex flex-wrap gap-2 border-t pt-3"><input name="email" type="email" required aria-label={tr("E-mail du chauffeur", "Driver's e-mail")} placeholder={tr("E-mail de son compte Transvia", "E-mail of their Transvia account")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" /><button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Ajouter", "Add")}</button></form>
          </section>
        </>
      )}

      {owner && (
        <>
          <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">{tr("Équipe (", "Team (")}{team.length})</h2>
            <p className="text-navy/70"><b>{tr("Gestionnaire", "Manager")}</b> {tr(": gère départs, autocars et chauffeurs, et voit les chiffres.", ": manages departures, coaches and drivers, and sees the figures.")} <b>{tr("Agent de gare", "Station agent")}</b> {tr(": contrôle les billets et s'occupe des colis. L'argent arrive toujours sur votre Wallet.", ": checks tickets and handles parcels. The money always goes to your Wallet.")}</p>
            {team.map((p) => <form key={p.id} action={removeTeam} className="flex justify-between gap-2 border-t pt-2"><input type="hidden" name="person" value={p.id} /><span><b>{p.full_name || tr("Sans nom", "No name")}</b> · {tx(TEAM_LABELS[p.kind])}{p.phone ? ` · ${p.phone}` : ""}</span><button className="font-semibold underline" type="submit">{tr("Retirer", "Remove")}</button></form>)}
            <form action={addTeam} className="flex flex-wrap gap-2 border-t pt-3">
              <input name="email" type="email" required aria-label={tr("E-mail de la personne", "Person's e-mail")} placeholder={tr("E-mail de son compte Transvia", "E-mail of their Transvia account")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />
              <select name="role" aria-label={tr("Rôle", "Role")} className="rounded border px-2 py-2"><option value="gare">{tr("Agent de gare", "Station agent")}</option><option value="gestionnaire">{tr("Gestionnaire", "Manager")}</option></select>
              <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Ajouter", "Add")}</button>
            </form>
          </section>
          <form action={setStation} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">{tr("Gare d'Abidjan", "Abidjan station")}</h2>
            <p className="text-navy/70">{tr("Vos voyageurs peuvent réserver un VTC vers votre gare ou à l'arrivée. Indiquez son quartier pour que le chauffeur aille au bon endroit.", "Your passengers can book a VTC to your station or on arrival. Give its area so that the driver goes to the right place.")}</p>
            <div className="flex flex-wrap gap-2"><select name="zone" aria-label={tr("Quartier de la gare", "Station area")} defaultValue={station ?? ""} className="rounded border px-2 py-2"><option value="">{tr("Non indiqué", "Not given")}</option>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select><button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button></div>
          </form>
          <form action={saveCompany} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">{tr("Fiche de la compagnie", "Company details")}</h2>
            <p className="text-navy/70">{tr("Visible sur les billets de vos voyageurs.", "Shown on your passengers' tickets.")}</p>
            <label className="block">{tr("Nom", "Name")}<input name="name" required minLength={2} maxLength={80} defaultValue={space.name} className="mt-1 block w-full rounded border px-2 py-2" /></label>
            <label className="block">{tr("Téléphone", "Phone")}<input name="phone" maxLength={30} defaultValue={space.phone ?? ""} className="mt-1 block w-full rounded border px-2 py-2" /></label>
            <label className="block">{tr("Adresse de la gare", "Station address")}<input name="address" maxLength={200} defaultValue={space.address ?? ""} className="mt-1 block w-full rounded border px-2 py-2" /></label>
            <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button>
          </form>
        </>
      )}

      {past.length > 0 && (
        <details className="rounded-xl bg-white p-4 text-sm shadow-sm"><summary className="cursor-pointer font-bold">{tr("Départs passés (", "Past departures (")}{past.length})</summary>
          <ul className="divide-y">{past.map((d) => <li key={d.id} className="py-2">{fmtDate(d.departs_at)} · {d.origin} → {d.destination} · {tx(BUS_DEPARTURE_LABELS[d.status])} · {d.sold}/{d.seats}{manager ? ` · ${fcfa(d.amount_fcfa)} ${tr("payés en ligne", "paid online")}` : ""}</li>)}</ul></details>
      )}
      {ratings.length > 0 && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">{tr("Avis des voyageurs :", "Passenger reviews:")} {ratings[0].average} ★ ({ratings[0].ratings})</h2>
          {ratings.map((r) => (
            <div key={r.booking_id} className="space-y-1 border-t pt-2">
              <p><b>{r.stars} ★</b> · {r.route}, {fmtDate(r.departs_at)}{r.hidden ? tr(" · commentaire masqué par Transvia", " · comment hidden by Transvia") : ""}</p>
              {r.comment && <p>{r.comment}</p>}
              {r.reply ? <p className="text-navy/70">{tr("Votre réponse :", "Your reply:")} {r.reply}</p> : (
                <details><summary className="cursor-pointer font-semibold underline">{tr("Répondre", "Reply")}</summary>
                  <form action={replyRating} className="mt-1 flex flex-wrap gap-2"><input type="hidden" name="booking" value={r.booking_id} /><input name="reply" required maxLength={300} aria-label={tr("Votre réponse", "Your reply")} placeholder={tr("Visible par tous, une seule réponse", "Visible to everyone, one reply only")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" /><button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Publier", "Publish")}</button></form>
                </details>
              )}
            </div>
          ))}
        </section>
      )}
    </div>
  );
}
