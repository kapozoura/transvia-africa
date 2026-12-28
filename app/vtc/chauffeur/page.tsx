import NotificationPermission from "@/components/NotificationPermission";
import { getTr } from "@/lib/langue";
import Link from "next/link";
import VehicleDocuments from "@/components/VehicleDocuments";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { createClient } from "@/lib/supabase/server";
import RideChat, { type Talk } from "@/components/RideChat";
import { TrustCard } from "@/components/Trust";
import type { TrustDetail } from "@/lib/confiance";
import DriverLive from "@/components/DriverLive";
import SpotView from "@/components/SpotView";
import type { Spot } from "@/lib/carte";
import AutoRefresh from "@/components/AutoRefresh";
import { VTC_CATEGORY_LABELS, VTC_LOST_LABELS, VTC_STATUS_LABELS, VTC_ZONES, routeText } from "@/lib/roles";
import { acceptRide, acceptScheduled, addVtcVehicle, answerAssignment, answerLost, arriveRide, completeRide, driverCancel, goOnline, launchRide, leaveVehicle, startRide } from "../actions";

export const dynamic = "force-dynamic";

type Open = { id: string; category: string; pickup: string; dropoff: string; stops: string[]; distance_km: number; net_fcfa: number };
type Sched = Open & { vehicle_id: string; plate: string; scheduled_at: string };
type Car = { id: string; plate: string; model: string; category: string; approved: boolean; paused: boolean; mine: boolean; assignment_id: string | null; assignment_status: string | null; driver_share: number | null; fleet: string | null; problem: string | null };
type Ride = { id: string; ref: string; status: string; category: string; pickup: string; dropoff: string; stops: string[]; price_fcfa: number; scheduled_at: string | null; launched: boolean };
type Card = { traveller: string | null; phone: string | null };
type Stat = { period: string; rides: number; net_fcfa: number; drops: number };

export default async function VtcDriverPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fcfa } = getTr();
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const uid = user!.id;
  await supabase.rpc("vtc_sweep");
  const trust = (((await supabase.rpc("trust_mine", { p_service: "vtc" })).data ?? []) as TrustDetail[])[0];
  const { data: role } = await supabase.from("profile_roles").select("status").eq("profile_id", uid).eq("role", "chauffeur_vtc").eq("status", "actif").limit(1);
  const hasRole = (role ?? []).length > 0;
  const [cars, me, rating, mine, past, stats, demand, lost, docs] = await Promise.all([
    supabase.rpc("vtc_my_vehicles").then((r) => (r.data ?? []) as Car[]),
    supabase.from("vtc_drivers").select("online, zone, vehicle_id").eq("profile_id", uid).maybeSingle().then((r) => r.data),
    supabase.rpc("vtc_driver_rating", { p_driver: uid }).then((r) => ((r.data ?? []) as { avg_rating: number | null; rides: number }[])[0]),
    supabase.from("vtc_rides").select("id, ref, status, category, pickup, dropoff, stops, price_fcfa, scheduled_at, launched").eq("driver_id", uid).in("status", ["acceptee", "arrivee", "en_cours"]).order("scheduled_at").then((r) => (r.data ?? []) as Ride[]),
    supabase.from("vtc_rides").select("id, ref, pickup, dropoff, stops, driver_net_fcfa, rating, comment, ended_at, updated_at").eq("driver_id", uid).eq("status", "terminee").order("updated_at", { ascending: false }).limit(15).then((r) => r.data ?? []),
    supabase.rpc("vtc_driver_stats").then((r) => (r.data ?? []) as Stat[]),
    supabase.rpc("vtc_demand").then((r) => ((r.data ?? []) as { zone: string; waiting: number; week: number }[]).filter((z) => z.waiting + z.week > 0).slice(0, 6)),
    supabase.from("vtc_lost_items").select("id, description, status, answer, created_at, vtc_rides(ref)").eq("driver_id", uid).in("status", ["declare", "retrouve", "non_trouve"]).order("created_at", { ascending: false }).limit(10).then((r) => r.data ?? []),
    supabase.from("documents").select(DOC_COLUMNS).eq("owner_id", uid).eq("subject", "vehicule").is("replaced_at", null).then((r) => (r.data ?? []) as Doc[]),
  ]);
  const ride = mine.find((r) => r.launched);
  const upcoming = mine.filter((r) => !r.launched);
  const online = !!me?.online;
  const [open, scheduled, cards] = await Promise.all([
    online && !ride ? supabase.rpc("vtc_open_requests").then((r) => (r.data ?? []) as Open[]) : Promise.resolve([] as Open[]),
    hasRole ? supabase.rpc("vtc_open_scheduled").then((r) => (r.data ?? []) as Sched[]) : Promise.resolve([] as Sched[]),
    Promise.all(mine.map((r) => supabase.rpc("vtc_ride_card", { p_ride: r.id }).then((c) => [r.id, ((c.data ?? []) as Card[])[0]] as const))),
  ]);
  const card = new Map(cards);
  const talkRows = ((await supabase.rpc("vtc_talks", { p_rides: [...mine, ...past.slice(0, 5)].map((r) => r.id) })).data ?? []) as Talk[];
  const talks = new Map(talkRows.map((t) => [t.ride_id, t]));
  const spots = mine.length ? ((await supabase.rpc("vtc_spots_get", { p_rides: mine.map((r) => r.id) })).data ?? []) as Spot[] : [];
  const spot = (r: Ride, side: Spot["side"]) => spots.find((s) => s.ride_id === r.id && s.side === side);
  const usable = cars.filter((v) => !v.problem);
  const offers = cars.filter((v) => v.assignment_status === "proposee");
  const Traveller = ({ id }: { id: string }) => {
    const c = card.get(id);
    return c ? <><p className="text-sm">{tr("Passager :", "Passenger:")} <b>{c.traveller ?? "client"}</b>{c.phone ? <> · <a href={`tel:${c.phone}`} className="font-semibold underline">{c.phone}</a></> : ""}</p><RideChat t={talks.get(id)} /></> : null;
  };

  return (
    <div className="space-y-5">
      {hasRole && <><AutoRefresh seconds={online ? 6 : 30} /><NotificationPermission compact /></>}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{tr("Espace chauffeur — VTC", "Driver space: VTC")}</h1>
        <div className="flex gap-3 text-sm font-semibold"><Link href="/vtc" className="underline">{tr("Commander une course", "Order a ride")}</Link><Link href="/vtc/flotte" className="underline">{tr("Espace flotte", "Fleet space")}</Link></div>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}

      {!hasRole && (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">
          {tr("Le rôle « Chauffeur VTC » n'est pas actif. Demandez-le depuis", "The “VTC driver” role is not active. Request it from")} <Link href="/compte" className="underline">{tr("Mon compte", "My account")}</Link> {tr("; l'équipe Transvia le valide après vérification. Si vous possédez des véhicules sans conduire, utilisez l'", "; the Transvia team approves it after checking. If you own vehicles without driving, use the")}<Link href="/vtc/flotte" className="underline">{tr("Espace flotte", "Fleet space")}</Link>.
        </p>
      )}

      {ride && (
        <section className="space-y-2 rounded-xl border-2 border-amber bg-white p-4 shadow-sm">
          <p className="text-sm font-bold text-amber-700">{tx(VTC_STATUS_LABELS[ride.status])}</p>
          <p className="font-bold">{routeText(ride)} <span className="text-sm font-normal">· {fcfa(ride.price_fcfa)} ({ride.ref})</span></p>
          {ride.scheduled_at && <p className="text-sm">{tr("Attendu le", "Expected on")} <b>{fmtDate(ride.scheduled_at)}</b></p>}
          <Traveller id={ride.id} />
          <DriverLive key={ride.id} ride={ride.id} />
          {ride.status !== "en_cours" && <SpotView spot={spot(ride, "depart")} />}
          <SpotView spot={spot(ride, "arrivee")} />
          <p className="text-sm font-semibold"><Link href="/securite" className="underline">{tr("Sécurité et SOS", "Safety and SOS")}</Link> · <Link href={`/signalements?service=vtc&id=${ride.id}`} className="underline">{tr("Signaler un problème", "Report a problem")}</Link></p>
          {ride.status === "acceptee" && (
            <div className="flex gap-2">
              <form action={arriveRide}><input type="hidden" name="ride" value={ride.id} /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Je suis arrivé", "I have arrived")}</button></form>
              <form action={driverCancel}><input type="hidden" name="ride" value={ride.id} /><button className="rounded border border-red-600 px-3 py-2 text-sm font-bold text-red-700" type="submit">{tr("Annuler", "Cancel")}</button></form>
            </div>
          )}
          {ride.status === "arrivee" && (
            <div className="space-y-2">
              <form action={startRide} className="flex gap-2">
                <input type="hidden" name="ride" value={ride.id} />
                <input name="pin" required inputMode="numeric" maxLength={4} aria-label={tr("Code du passager", "Passenger's code")} placeholder={tr("Code du passager", "Passenger's code")} className="w-40 rounded border px-2 py-2" />
                <button className="rounded bg-green-700 px-4 py-2 font-bold text-white" type="submit">{tr("Démarrer", "Start")}</button>
              </form>
              <form action={driverCancel}><input type="hidden" name="ride" value={ride.id} /><button className="rounded border border-red-600 px-3 py-1 text-xs font-bold text-red-700" type="submit">{tr("Annuler (passager absent)", "Cancel (passenger not there)")}</button></form>
            </div>
          )}
          {ride.status === "en_cours" && (
            <form action={completeRide}><input type="hidden" name="ride" value={ride.id} /><button className="rounded bg-green-700 px-4 py-2 font-bold text-white" type="submit">{tr("Arrivée à destination", "Arrived at destination")}</button></form>
          )}
        </section>
      )}

      {upcoming.length > 0 && (
        <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
          <h2 className="font-bold">{tr("Mes courses programmées (", "My scheduled rides (")}{upcoming.length})</h2>
          {upcoming.map((r) => {
            const min = Math.round((Date.parse(r.scheduled_at!) - Date.now()) / 60000);
            return (
              <div key={r.id} className="space-y-1 border-t pt-2">
                <p className="font-bold">{fmtDate(r.scheduled_at!)} <span className="font-normal">· {routeText(r)}</span></p>
                <Traveller id={r.id} />
                <SpotView spot={spot(r, "depart")} /><SpotView spot={spot(r, "arrivee")} />
                <div className="flex flex-wrap items-center gap-2">
                  {min <= 90 ? <form action={launchRide}><input type="hidden" name="ride" value={r.id} /><button className="rounded bg-green-700 px-4 py-2 font-bold text-white" type="submit">{tr("Je pars", "I'm leaving")}</button></form> : <span className="text-xs text-navy/70">{tr("« Je pars » s'ouvre 90 minutes avant.", "“I'm leaving” opens 90 minutes before.")}</span>}
                  <form action={driverCancel}><input type="hidden" name="ride" value={r.id} /><button className="rounded border border-red-600 px-3 py-2 text-sm font-bold text-red-700" type="submit">{tr("Me désister", "Withdraw")}</button></form>
                </div>
              </div>
            );
          })}
          <p className="text-xs text-navy/70">{tr("Sans départ 15 minutes après l'heure prévue, la course est annulée et le passager remboursé.", "If you have not left 15 minutes after the planned time, the ride is cancelled and the passenger refunded.")}</p>
        </section>
      )}

      {offers.map((v) => (
        <form key={v.id} action={answerAssignment} className="space-y-2 rounded-xl border-2 border-amber bg-white p-4 text-sm shadow-sm">
          <input type="hidden" name="id" value={v.assignment_id!} />
          <p><b>{v.fleet}</b> {tr("vous propose de conduire :", "invites you to drive:")} <b>{v.model} — {v.plate}</b> ({tx(VTC_CATEGORY_LABELS[v.category])}).</p>
          <p>{tr("Votre part :", "Your share:")} <b>{v.driver_share} %</b> {tr("de chaque course après la commission Transvia de 8 %. Le reste va à la flotte.", "of each ride after Transvia's 8% commission. The rest goes to the fleet.")}</p>
          <div className="flex gap-2"><button name="answer" value="oui" className="rounded bg-green-700 px-4 py-2 font-bold text-white">{tr("Accepter", "Accept")}</button><button name="answer" value="non" className="rounded border px-4 py-2 font-bold">{tr("Refuser", "Decline")}</button></div>
        </form>
      ))}

      {lost.map((o) => (
        <form key={o.id} action={answerLost} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <input type="hidden" name="id" value={o.id} />
          <p>{tr("Objet oublié :", "Lost item:")} <b>{o.description}</b> · {fmtDate(o.created_at)} · {tx(VTC_LOST_LABELS[o.status])}{o.answer ? ` : ${o.answer}` : ""}</p>
          {o.status !== "retrouve" && (
            <>
              <input name="note" maxLength={300} aria-label={tr("Lieu et heure de remise", "Place and time to hand it over")} placeholder={tr("Où et quand le récupérer", "Where and when to collect it")} className="w-full rounded border px-3 py-2" />
              <div className="flex gap-2"><button name="answer" value="oui" className="rounded bg-green-700 px-4 py-2 font-bold text-white">{tr("Je l'ai trouvé", "I found it")}</button>{o.status === "declare" && <button name="answer" value="non" className="rounded border px-4 py-2 font-bold">{tr("Pas trouvé", "Not found")}</button>}</div>
            </>
          )}
        </form>
      ))}

      {hasRole && (
        <>
          <section className="rounded-xl bg-white p-4 shadow-sm">
            {online ? (
              <form action={goOnline} className="flex flex-wrap items-center justify-between gap-2">
                <span className="font-bold text-green-700">{tr("● En ligne — zone", "● Online: area")} {me?.zone}, {cars.find((v) => v.id === me?.vehicle_id)?.plate}</span>
                <input type="hidden" name="online" value="no" />
                <button className="rounded border px-3 py-1 font-bold" type="submit">{tr("Passer hors ligne", "Go offline")}</button>
              </form>
            ) : (
              <form action={goOnline} className="flex flex-wrap items-center gap-2">
                <input type="hidden" name="online" value="yes" />
                <select name="vehicle" aria-label={tr("Véhicule", "Vehicle")} className="rounded border px-2 py-2">{usable.map((v) => <option key={v.id} value={v.id}>{v.plate} ({tx(VTC_CATEGORY_LABELS[v.category])}){v.fleet ? ` · ${v.fleet}` : ""}</option>)}</select>
                <select name="zone" aria-label={tr("Quartier", "Area")} className="rounded border px-2 py-2">{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select>
                <button className="rounded bg-green-700 px-4 py-2 font-bold text-white" type="submit">{tr("Passer en ligne", "Go online")}</button>
                {usable.length === 0 && <span className="text-xs text-navy/70">{tr("Il faut d'abord un véhicule approuvé et en service.", "You first need a vehicle that is approved and in service.")}</span>}
              </form>
            )}
          </section>

          {online && !ride && (
            <section className="space-y-2">
              <h2 className="font-bold">{tr("Demandes immédiates (", "Immediate requests (")}{open.length})</h2>
              {open.length === 0 && <p className="text-sm text-navy/70">{tr("Aucune demande pour votre catégorie. La liste se met à jour toute seule.", "No request for your category. The list updates by itself.")}</p>}
              {open.map((o) => (
                <form key={o.id} action={acceptRide} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 shadow-sm">
                  <input type="hidden" name="ride" value={o.id} />
                  <div><p className="font-bold">{routeText(o)}</p><p className="text-xs text-navy/70">{o.distance_km} km · {tx(VTC_CATEGORY_LABELS[o.category])} {tr("· vous gagnez", "· you earn")} {fcfa(o.net_fcfa)}</p></div>
                  <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Accepter", "Accept")}</button>
                </form>
              ))}
            </section>
          )}

          <section className="space-y-2">
            <h2 className="font-bold">{tr("Courses programmées à prendre (", "Scheduled rides available (")}{scheduled.length})</h2>
            {scheduled.length === 0 && <p className="text-sm text-navy/70">{tr("Aucune pour vos véhicules. Pas besoin d'être en ligne pour en réserver une.", "None for your vehicles. You do not need to be online to book one.")}</p>}
            {scheduled.map((o) => (
              <form key={o.id + o.vehicle_id} action={acceptScheduled} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 shadow-sm">
                <input type="hidden" name="ride" value={o.id} /><input type="hidden" name="vehicle" value={o.vehicle_id} />
                <div><p className="font-bold">{fmtDate(o.scheduled_at)}</p><p className="text-sm">{routeText(o)}</p><p className="text-xs text-navy/70">{o.distance_km} km · {tx(VTC_CATEGORY_LABELS[o.category])} {tr("· avec", "· with")} {o.plate} {tr("· vous gagnez", "· you earn")} {fcfa(o.net_fcfa)}</p></div>
                <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Réserver", "Book")}</button>
              </form>
            ))}
          </section>

          <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">{tr("Mes gains", "My earnings")}</h2>
            <p className="text-navy/70">{tr("Note moyenne :", "Average rating:")} {rating?.avg_rating ? `${rating.avg_rating} ★ (${rating.rides} ${tr("avis)", "reviews)")}` : tr("pas encore d'avis", "no review yet")}</p>
            <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
              {stats.map((s) => <div key={s.period} className="rounded bg-sand p-2"><p className="text-xs">{tx(s.period)}</p><p className="font-extrabold">{fcfa(s.net_fcfa)}</p><p className="text-xs">{s.rides} {tr("course(s)", "ride(s)")}{s.drops > 0 ? `, ${s.drops} ${tr("désistement(s)", "withdrawal(s)")}` : ""}</p></div>)}
            </div>
            <p className="text-xs"><Link href="/wallet" className="underline">{tr("Télécharger le relevé du mois depuis le Wallet", "Download the statement for the month from the Wallet")}</Link></p>
            <details><summary className="cursor-pointer font-semibold">{tr("Dernières courses (", "Latest rides (")}{past.length})</summary>
              {past.map((r) => <p key={r.id} className="border-t py-1">{fmtDate((r.ended_at ?? r.updated_at) as string)} · {routeText(r)} · <b>{fcfa(r.driver_net_fcfa)}</b>{r.rating ? ` · ${r.rating} ★` : ""}{r.comment ? ` « ${r.comment} »` : ""}{talks.get(r.id) && <span className="block py-1"><RideChat t={talks.get(r.id)} /></span>}</p>)}
            </details>
          </section>

          {demand.length > 0 && (
            <section className="rounded-xl bg-white p-4 text-sm shadow-sm">
              <h2 className="text-base font-bold">{tr("Où sont les clients", "Where the customers are")}</h2>
              {demand.map((z) => <p key={z.zone} className="flex justify-between border-t py-1"><span>{z.zone}</span><span>{z.waiting > 0 && <b className="text-green-700">{z.waiting} {tr("en attente ·", "waiting ·")} </b>}{z.week} {tr("sur 7 jours", "in 7 days")}</span></p>)}
            </section>
          )}

          <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
            <h2 className="font-bold">{tr("Mes véhicules", "My vehicles")}</h2>
            {cars.filter((v) => v.assignment_status !== "proposee").map((v) => (
              <div key={v.id} className="space-y-1">
                <p className="text-sm">{v.plate} — {v.model} · {tx(VTC_CATEGORY_LABELS[v.category])} · <b>{!v.approved ? tr("En attente d'approbation Transvia", "Waiting for Transvia's approval") : v.paused ? tr("Immobilisé", "Out of service") : tr("Approuvé", "Approved")}</b>{v.fleet ? ` · ${v.fleet}${tr(", votre part", ", your share")} ${v.driver_share} %` : ""}</p>
                {v.mine ? <VehicleDocuments vehicleId={v.id} docs={docs} /> : <form action={leaveVehicle}><input type="hidden" name="id" value={v.assignment_id!} /><button className="text-xs font-semibold underline" type="submit">{tr("Rendre ce véhicule à la flotte", "Give this vehicle back to the fleet")}</button></form>}
              </div>
            ))}
            <form action={addVtcVehicle} className="flex flex-wrap gap-2">
              <input name="plate" required aria-label={tr("Plaque", "Number plate")} placeholder={tr("Plaque", "Number plate")} className="rounded border px-2 py-1" />
              <input name="model" required aria-label={tr("Modèle", "Model")} placeholder={tr("Modèle", "Model")} className="rounded border px-2 py-1" />
              <select name="category" aria-label={tr("Catégorie", "Category")} className="rounded border px-2 py-1">{Object.entries(VTC_CATEGORY_LABELS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
              <input name="seats" type="number" min={2} max={9} defaultValue={4} aria-label={tr("Places", "Seats")} className="w-16 rounded border px-2 py-1" />
              <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{tr("Ajouter", "Add")}</button>
            </form>
          </section>
        </>
      )}
      {hasRole && <TrustCard t={trust} />}
    </div>
  );
}
