import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import ShareLink from "@/components/ShareLink";
import SosPanel from "@/components/SosPanel";
import { createClient } from "@/lib/supabase/server";
import { EMERGENCY_LABELS, getPlaces } from "@/lib/pays";
import { routeText } from "@/lib/roles";
import { addContact, removeContact, shareTrip, stopSharing } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Sécurité — Transvia Africa" };

type Trip = { service: string; id: string; label: string; at: string };
const one = <T,>(x: T | T[] | null): T | null => (Array.isArray(x) ? x[0] ?? null : x);
type Leg = { origin: string; destination: string; departs_at: string };

export default async function SecuritePage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDate } = getTr();
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const uid = user!.id;
  const [{ data: rides }, { data: carpools }, { data: buses }, { data: contacts }, { data: shares }, { data: sos }] = await Promise.all([
    supabase.from("vtc_rides").select("id, pickup, dropoff, stops, created_at, scheduled_at").or(`passenger_id.eq.${uid},driver_id.eq.${uid}`).in("status", ["acceptee", "arrivee", "en_cours"]),
    supabase.from("carpool_bookings").select("id, carpool_trips(origin, destination, departs_at)").eq("passenger_id", uid).eq("status", "confirmee"),
    supabase.from("bus_bookings").select("id, bus_departures(origin, destination, departs_at)").eq("passenger_id", uid).in("status", ["confirme", "embarque"]),
    supabase.from("sec_contacts").select("id, name, phone").order("created_at"),
    supabase.from("sec_shares").select("token, object_id").gt("expires_at", new Date().toISOString()),
    supabase.from("sec_sos").select("id").eq("profile_id", uid).eq("status", "ouverte").limit(1),
  ]);
  const legs = (rows: { id: string }[] | null, key: string, service: string, name: string): Trip[] =>
    (rows ?? []).flatMap((b) => {
      const t = one((b as unknown as Record<string, Leg | Leg[] | null>)[key]);
      return t ? [{ service, id: b.id, label: `${name} ${t.origin} → ${t.destination}`, at: t.departs_at }] : [];
    });
  const trips = [
    ...(rides ?? []).map((r) => ({ service: "vtc", id: r.id as string, label: `VTC ${routeText(r)}`, at: (r.scheduled_at ?? r.created_at) as string })),
    ...legs(carpools, "carpool_trips", "covoiturage", tr("Covoiturage", "Carpool")), ...legs(buses, "bus_departures", "autocar", tr("Autocar", "Coach")),
  ].filter((t) => Date.parse(t.at) > Date.now() - 24 * 3600 * 1000).sort((a, b) => a.at.localeCompare(b.at));
  const current = trips.find((t) => Date.parse(t.at) <= Date.now() + 3600 * 1000); // trajet en cours ou imminent, joint au SOS

  const places = await getPlaces();
  const near = (cities: string[]) => (current && current.service !== "vtc" && cities.some((c) => current.label.includes(c)) ? 0 : 1); // pays du trajet en premier
  const crossed = places.some((p) => near(p.cities) === 0);
  const help = places.map((p, i) => ({ first: crossed ? near(p.cities) === 0 : i === 0, country: tx(p.country), numbers: Object.keys(EMERGENCY_LABELS).filter((k) => p.numbers[k]).map((k) => [tx(EMERGENCY_LABELS[k]), p.numbers[k]] as [string, string]) }));

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2"><h1 className="text-2xl font-extrabold">{tr("Sécurité", "Safety")}</h1><Link href="/signalements" className="text-sm font-semibold underline">{tr("Mes signalements", "My reports")}</Link></div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <SosPanel help={help} service={current?.service} objectId={current?.id} label={current?.label} contacts={contacts ?? []} open={(sos ?? []).length > 0} />

      <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{tr("Partager mon trajet avec un proche", "Share my trip with someone")}</h2>
        <p className="text-sm text-navy/70">{tr("Votre proche voit le trajet, son avancement, le prénom du chauffeur et le véhicule quand il est connu. Il n'a pas besoin de compte. Le lien s'arrête 24 h après le départ.", "They see the trip, its progress, the driver's first name and the vehicle when known. No account needed. The link stops 24 h after departure.")}</p>
        {trips.length === 0 && <p className="text-sm">{tr("Aucun trajet confirmé en ce moment.", "No confirmed trip right now.")}</p>}
        {trips.map((t) => {
          const share = (shares ?? []).find((s) => s.object_id === t.id);
          return (
            <div key={t.id} className="space-y-2 border-t pt-3">
              <p className="text-sm font-semibold">{t.label} <span className="font-normal text-navy/70">· {fmtDate(t.at)}</span></p>
              {share ? (
                <>
                  <ShareLink path={`/trajet/${share.token}`} label={t.label} />
                  <form action={stopSharing}><input type="hidden" name="token" value={share.token} /><button className="text-sm font-semibold underline" type="submit">{tr("Arrêter le partage", "Stop sharing")}</button></form>
                </>
              ) : (
                <form action={shareTrip}><input type="hidden" name="service" value={t.service} /><input type="hidden" name="object" value={t.id} /><button className="rounded bg-amber px-4 py-2 text-sm font-bold text-navy" type="submit">{tr("Créer un lien de partage", "Create a sharing link")}</button></form>
              )}
            </div>
          );
        })}
      </section>

      <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{tr("Contacts de confiance (5 maximum)", "Trusted contacts (5 maximum)")}</h2>
        <p className="text-sm text-navy/70">{tr("En cas de SOS, un bouton prépare un SMS pour chacun. C'est vous qui l'envoyez.", "In an SOS, a button prepares a text message for each one. You send it yourself.")}</p>
        {(contacts ?? []).map((c) => (
          <form key={c.id} action={removeContact} className="flex items-center justify-between gap-2 border-t pt-2 text-sm">
            <input type="hidden" name="id" value={c.id} /><span><b>{c.name}</b> · {c.phone}</span><button className="font-semibold underline" type="submit">{tr("Retirer", "Remove")}</button>
          </form>
        ))}
        {(contacts ?? []).length < 5 && (
          <form action={addContact} className="flex flex-wrap gap-2">
            <input name="name" required minLength={2} maxLength={60} aria-label={tr("Nom du contact", "Contact's name")} placeholder={tr("Nom", "Name")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" />
            <input name="phone" required type="tel" maxLength={22} aria-label={tr("Téléphone du contact", "Contact's phone")} placeholder={tr("Téléphone", "Phone")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" />
            <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Ajouter", "Add")}</button>
          </form>
        )}
      </section>
    </div>
  );
}
