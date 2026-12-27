import Link from "next/link";
import VehicleDocuments from "@/components/VehicleDocuments";
import { TEAM_LABELS, toLocalInput } from "@/lib/bus";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { createClient } from "@/lib/supabase/server";
import { BUS_DEPARTURE_LABELS, CITIES, ROLE_STATUS, VTC_ZONES, fcfa, fmtDate } from "@/lib/roles";
import { addDriver, addTeam, addVehicle, assignDriver, cancelDeparture, publishDeparture, registerCompany, removeDriver, removeTeam, replyRating, saveCompany, setSales, setStation, updateDeparture } from "../actions";

export const dynamic = "force-dynamic";

type Space = { id: string; name: string; phone: string | null; address: string | null; my_role: string };
type Dep = { id: string; origin: string; destination: string; departs_at: string; arrives_at: string; price_fcfa: number; status: string; delay_min: number; sales_open: boolean; vehicle_id: string; plate: string; seats: number; sold: number; boarded: number; driver_id: string | null; driver_name: string | null; amount_fcfa: number };
type Person = { id: string; full_name: string; phone: string | null; kind: string };
type Stats = { done: number; seats_done: number; sold_done: number; net_fcfa: number; commission_fcfa: number; refunded_fcfa: number; upcoming: number; sold_upcoming: number; held_fcfa: number };
type Rating = { booking_id: string; route: string; departs_at: string; stars: number; comment: string; reply: string | null; hidden: boolean; average: number; ratings: number };
type Vehicle = { id: string; plate: string; model: string; seats: number; approved: boolean };

export default async function CompagniePage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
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
  const station = manager ? ((await supabase.rpc("bus_station_get")).data as string | null) : null;
  const drivers = people.filter((p) => p.kind === "chauffeur");
  const team = people.filter((p) => p.kind !== "chauffeur");
  const approved = cars.filter((v) => v.approved);
  const open = deps.filter((d) => ["programme", "en_route"].includes(d.status));
  const past = deps.filter((d) => !["programme", "en_route"].includes(d.status));
  const DriverSelect = ({ value }: { value?: string | null }) => (
    <select name="driver" defaultValue={value ?? ""} aria-label="Chauffeur" className="rounded border px-2 py-2"><option value="">Sans chauffeur</option>{drivers.map((p) => <option key={p.id} value={p.id}>{p.full_name || "Sans nom"}</option>)}</select>
  );

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{space?.name ?? "Espace compagnie"}</h1>
        <div className="flex gap-3 text-sm font-semibold"><Link href="/autocar/chauffeur" className="underline">Embarquement</Link>{space && <Link href="/autocar/gare" className="underline">Quais et objets trouvés</Link>}<Link href="/colis/gare" className="underline">Colis en gare</Link></div>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}

      {!space && role?.status !== "actif" && (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">
          Le rôle « Compagnie de transport » n&apos;est pas actif ({role ? ROLE_STATUS[role.status] : "non demandé"}). Demandez-le depuis{" "}
          <Link href="/compte" className="underline">Mon compte</Link>. Si vous travaillez pour une compagnie, elle doit vous ajouter à son équipe.
        </p>
      )}
      {!space && role?.status === "actif" && (
        <form action={registerCompany} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          <h2 className="font-bold">Créer ma compagnie</h2>
          <input name="name" required aria-label="Nom de la compagnie" placeholder="Nom de la compagnie" className="w-full rounded border px-3 py-2" />
          <input name="phone" aria-label="Téléphone" placeholder="Téléphone" className="w-full rounded border px-3 py-2" />
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Créer</button>
        </form>
      )}

      {space && !owner && <p className="text-sm font-semibold">Votre rôle : {TEAM_LABELS[space.my_role]}</p>}
      {stats && (
        <section className="grid grid-cols-2 gap-2 sm:grid-cols-4">
          {[["Départs à venir", String(stats.upcoming)], ["Sièges vendus à venir", String(stats.sold_upcoming)], ["Argent gardé en attente", fcfa(stats.held_fcfa)], ["Reçu en 30 jours, net", fcfa(stats.net_fcfa)],
            ["Départs terminés, 30 jours", String(stats.done)], ["Remplissage, 30 jours", stats.seats_done > 0 ? `${Math.round((100 * stats.sold_done) / stats.seats_done)} %` : "—"], ["Commission Transvia", fcfa(stats.commission_fcfa)], ["Remboursé aux voyageurs", fcfa(stats.refunded_fcfa)],
          ].map(([l, v]) => <div key={l} className="rounded-xl bg-white p-3 shadow-sm"><p className="text-xs text-navy/60">{l}</p><p className="text-lg font-extrabold">{v}</p></div>)}
        </section>
      )}

      {space && (
        <section className="space-y-3">
          <h2 className="font-bold">Départs à venir ({open.length})</h2>
          {open.length === 0 && <p className="text-sm text-navy/60">Aucun départ prévu.</p>}
          {open.map((d) => (
            <div key={d.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
              <div className="flex flex-wrap justify-between gap-2">
                <p className="text-base font-bold">{d.origin} → {d.destination}</p>
                <p className="font-semibold">{d.status === "programme" && !d.sales_open ? "Vente suspendue" : BUS_DEPARTURE_LABELS[d.status]}</p>
              </div>
              <p>{fmtDate(d.departs_at)}{d.delay_min > 0 ? ` · retard +${d.delay_min} min` : ""} · {fcfa(d.price_fcfa)} par siège · {d.plate} · {d.driver_name ?? "sans chauffeur"}</p>
              <p><b>{d.sold}/{d.seats}</b> sièges vendus{d.boarded > 0 ? `, ${d.boarded} embarqué(s)` : ""}{manager ? ` · ${fcfa(d.amount_fcfa)}` : ""}</p>
              {manager && d.status === "programme" && (
                <>
                  <div className="flex flex-wrap gap-2">
                    <form action={assignDriver} className="flex gap-1"><input type="hidden" name="departure" value={d.id} /><DriverSelect value={d.driver_id} /><button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">Affecter</button></form>
                    <form action={setSales}><input type="hidden" name="departure" value={d.id} /><button name="open" value={d.sales_open ? "no" : "yes"} className="rounded border px-3 py-2 font-bold">{d.sales_open ? "Suspendre la vente" : "Reprendre la vente"}</button></form>
                  </div>
                  <details>
                    <summary className="cursor-pointer font-semibold">Modifier l&apos;horaire, le prix ou l&apos;autocar</summary>
                    <form action={updateDeparture} className="mt-2 grid gap-2 rounded bg-sand p-3 sm:grid-cols-2">
                      <input type="hidden" name="departure" value={d.id} />
                      <label>Départ<input name="departs_at" type="datetime-local" required defaultValue={toLocalInput(d.departs_at)} className="mt-1 block w-full rounded border px-2 py-2" /></label>
                      <label>Arrivée<input name="arrives_at" type="datetime-local" required defaultValue={toLocalInput(d.arrives_at)} className="mt-1 block w-full rounded border px-2 py-2" /></label>
                      <label>Prix par siège<input name="price" type="number" min={500} max={200000} step={100} required defaultValue={d.price_fcfa} className="mt-1 block w-full rounded border px-2 py-2" /></label>
                      <label>Autocar<select name="vehicle" defaultValue={d.vehicle_id} className="mt-1 block w-full rounded border px-2 py-2">{approved.map((v) => <option key={v.id} value={v.id}>{v.plate} ({v.seats} places)</option>)}</select></label>
                      <p className="text-xs sm:col-span-2">Les billets déjà vendus gardent leur prix. Si vous changez l&apos;heure de départ, les voyageurs sont prévenus. À partir d&apos;une heure d&apos;écart, ils peuvent annuler et être remboursés à 100 %.</p>
                      <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">Enregistrer</button>
                    </form>
                  </details>
                  <details>
                    <summary className="cursor-pointer font-semibold text-red-700">Annuler ce départ</summary>
                    <form action={cancelDeparture} className="mt-2 space-y-2 rounded bg-red-50 p-3"><input type="hidden" name="departure" value={d.id} />
                      <p>{d.sold > 0 ? `${d.sold} siège(s) vendu(s) : tous les voyageurs seront remboursés à 100 %.` : "Aucun billet vendu."} C&apos;est définitif.</p>
                      <button className="rounded bg-red-600 px-3 py-2 font-bold text-white" type="submit">Confirmer l&apos;annulation</button></form>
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
            <h2 className="text-base font-bold">Publier un départ</h2>
            {approved.length === 0 ? <p>Il faut d&apos;abord un autocar approuvé par Transvia.</p> : (
              <>
                <div className="grid gap-2 sm:grid-cols-2">
                  <label>De<select name="origin" className="mt-1 block w-full rounded border px-2 py-2">{CITIES.map((c) => <option key={c}>{c}</option>)}</select></label>
                  <label>À<select name="destination" defaultValue="Bouaké" className="mt-1 block w-full rounded border px-2 py-2">{CITIES.map((c) => <option key={c}>{c}</option>)}</select></label>
                  <label>Départ<input name="departs_at" type="datetime-local" required className="mt-1 block w-full rounded border px-2 py-2" /></label>
                  <label>Arrivée<input name="arrives_at" type="datetime-local" required className="mt-1 block w-full rounded border px-2 py-2" /></label>
                  <label>Prix par siège<input name="price" type="number" min={500} max={200000} step={100} required defaultValue={7000} className="mt-1 block w-full rounded border px-2 py-2" /></label>
                  <label>Autocar<select name="vehicle" className="mt-1 block w-full rounded border px-2 py-2">{approved.map((v) => <option key={v.id} value={v.id}>{v.plate} ({v.seats} places)</option>)}</select></label>
                </div>
                <div className="flex flex-wrap items-center gap-2"><DriverSelect /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Publier</button></div>
                <p className="text-xs text-navy/60">Horaires en heure d&apos;Abidjan.</p>
              </>
            )}
          </form>

          <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">Autocars ({cars.length})</h2>
            {cars.map((v) => (
              <div key={v.id} className="space-y-1 border-t pt-2">
                <p>{v.plate} — {v.model} ({v.seats} places) · <b>{v.approved ? "Approuvé" : "En attente d'approbation Transvia"}</b></p>
                {owner && <VehicleDocuments vehicleId={v.id} docs={docRows} />}
              </div>
            ))}
            {!owner && <p className="text-xs text-navy/60">Les papiers des autocars sont déposés par le propriétaire.</p>}
            <form action={addVehicle} className="flex flex-wrap gap-2 border-t pt-3">
              <input name="plate" required aria-label="Plaque" placeholder="Plaque" className="min-w-0 flex-1 rounded border px-2 py-2" />
              <input name="model" required aria-label="Modèle" placeholder="Modèle" className="min-w-0 flex-1 rounded border px-2 py-2" />
              <input name="seats" type="number" min={8} max={60} defaultValue={52} aria-label="Nombre de places" className="w-20 rounded border px-2 py-2" />
              <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">Ajouter</button>
            </form>
          </section>

          <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">Chauffeurs ({drivers.length})</h2>
            {drivers.map((p) => <form key={p.id} action={removeDriver} className="flex justify-between gap-2 border-t pt-2"><input type="hidden" name="person" value={p.id} /><span><b>{p.full_name || "Sans nom"}</b>{p.phone ? ` · ${p.phone}` : ""}</span><button className="font-semibold underline" type="submit">Retirer</button></form>)}
            <form action={addDriver} className="flex flex-wrap gap-2 border-t pt-3"><input name="email" type="email" required aria-label="E-mail du chauffeur" placeholder="E-mail de son compte Transvia" className="min-w-0 flex-1 rounded border px-2 py-2" /><button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">Ajouter</button></form>
          </section>
        </>
      )}

      {owner && (
        <>
          <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">Équipe ({team.length})</h2>
            <p className="text-navy/70"><b>Gestionnaire</b> : gère départs, autocars et chauffeurs, et voit les chiffres. <b>Agent de gare</b> : contrôle les billets et s&apos;occupe des colis. L&apos;argent arrive toujours sur votre Wallet.</p>
            {team.map((p) => <form key={p.id} action={removeTeam} className="flex justify-between gap-2 border-t pt-2"><input type="hidden" name="person" value={p.id} /><span><b>{p.full_name || "Sans nom"}</b> · {TEAM_LABELS[p.kind]}{p.phone ? ` · ${p.phone}` : ""}</span><button className="font-semibold underline" type="submit">Retirer</button></form>)}
            <form action={addTeam} className="flex flex-wrap gap-2 border-t pt-3">
              <input name="email" type="email" required aria-label="E-mail de la personne" placeholder="E-mail de son compte Transvia" className="min-w-0 flex-1 rounded border px-2 py-2" />
              <select name="role" aria-label="Rôle" className="rounded border px-2 py-2"><option value="gare">Agent de gare</option><option value="gestionnaire">Gestionnaire</option></select>
              <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">Ajouter</button>
            </form>
          </section>
          <form action={setStation} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">Gare d&apos;Abidjan</h2>
            <p className="text-navy/70">Vos voyageurs peuvent réserver un VTC vers votre gare ou à l&apos;arrivée. Indiquez son quartier pour que le chauffeur aille au bon endroit.</p>
            <div className="flex flex-wrap gap-2"><select name="zone" aria-label="Quartier de la gare" defaultValue={station ?? ""} className="rounded border px-2 py-2"><option value="">Non indiqué</option>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select><button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">Enregistrer</button></div>
          </form>
          <form action={saveCompany} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">Fiche de la compagnie</h2>
            <p className="text-navy/70">Visible sur les billets de vos voyageurs.</p>
            <label className="block">Nom<input name="name" required minLength={2} maxLength={80} defaultValue={space.name} className="mt-1 block w-full rounded border px-2 py-2" /></label>
            <label className="block">Téléphone<input name="phone" maxLength={30} defaultValue={space.phone ?? ""} className="mt-1 block w-full rounded border px-2 py-2" /></label>
            <label className="block">Adresse de la gare<input name="address" maxLength={200} defaultValue={space.address ?? ""} className="mt-1 block w-full rounded border px-2 py-2" /></label>
            <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Enregistrer</button>
          </form>
        </>
      )}

      {past.length > 0 && (
        <details className="rounded-xl bg-white p-4 text-sm shadow-sm"><summary className="cursor-pointer font-bold">Départs passés ({past.length})</summary>
          <ul className="divide-y">{past.map((d) => <li key={d.id} className="py-2">{fmtDate(d.departs_at)} · {d.origin} → {d.destination} · {BUS_DEPARTURE_LABELS[d.status]} · {d.sold}/{d.seats}{manager ? ` · ${fcfa(d.amount_fcfa)}` : ""}</li>)}</ul></details>
      )}
      {ratings.length > 0 && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">Avis des voyageurs : {ratings[0].average} ★ ({ratings[0].ratings})</h2>
          {ratings.map((r) => (
            <div key={r.booking_id} className="space-y-1 border-t pt-2">
              <p><b>{r.stars} ★</b> · {r.route}, {fmtDate(r.departs_at)}{r.hidden ? " · commentaire masqué par Transvia" : ""}</p>
              {r.comment && <p>{r.comment}</p>}
              {r.reply ? <p className="text-navy/70">Votre réponse : {r.reply}</p> : (
                <details><summary className="cursor-pointer font-semibold underline">Répondre</summary>
                  <form action={replyRating} className="mt-1 flex flex-wrap gap-2"><input type="hidden" name="booking" value={r.booking_id} /><input name="reply" required maxLength={300} aria-label="Votre réponse" placeholder="Visible par tous, une seule réponse" className="min-w-0 flex-1 rounded border px-2 py-2" /><button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">Publier</button></form>
                </details>
              )}
            </div>
          ))}
        </section>
      )}
    </div>
  );
}
