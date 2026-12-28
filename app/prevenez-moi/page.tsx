import type { Metadata } from "next";
import Link from "next/link";
import CityOptions from "@/components/CityOptions";
import NotificationPermission from "@/components/NotificationPermission";
import { getTr } from "@/lib/langue";
import { cityNames, getPlaces } from "@/lib/pays";
import { dayPlus } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { removeWish, saveWish } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Prévenez-moi — Transvia Africa" };
type Wish = { id: string; kind: string; origin: string; destination: string | null; day: string | null; day_end: string | null; until: string; told_at: string | null; matches: number };
type SP = { type?: string; de?: string; a?: string; jour?: string; fin?: string; ok?: string; error?: string };

export default async function WishPage({ searchParams: s }: { searchParams: SP }) {
  const { tr, tx, fmtDay } = getTr();
  const [{ data, error }, places] = await Promise.all([createClient().rpc("wish_mine"), getPlaces()]);
  const list = (data ?? []) as Wish[], names = cityNames(places);
  const city = (v: string | undefined, other: string) => (v && names.includes(v) ? v : other);
  const day = (v: string | undefined) => (v && /^20\d\d-\d\d-\d\d$/.test(v) && v >= dayPlus(0) ? v : "");
  const rent = s.type === "location", asked = Boolean(s.de);
  const field = "mt-1 block w-full rounded border px-3 py-2 font-normal", box = "space-y-3 rounded-xl bg-white p-4 text-sm font-semibold shadow-sm";
  const go = <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Prévenez-moi", "Notify me")}</button>;
  const see = (w: Wish) => (w.kind === "location" ? `/location?${new URLSearchParams({ city: w.origin, start: w.day!, end: w.day_end! })}` : `/recherche?${new URLSearchParams({ de: w.origin, a: w.destination!, ...(w.day ? { jour: w.day } : {}) })}`);
  const trip = (
    <form action={saveWish} className={box}><input type="hidden" name="type" value="trajet" />
      <h2 className="text-base font-bold">{tr("Un départ entre deux villes", "A departure between two cities")}</h2>
      <div className="grid gap-3 sm:grid-cols-3">
        <label>{tr("Départ", "From")}<select name="de" defaultValue={city(rent ? undefined : s.de, "Abidjan")} className={field}><CityOptions places={places} /></select></label>
        <label>{tr("Arrivée", "To")}<select name="a" defaultValue={city(s.a, "Bouaké")} className={field}><CityOptions places={places} /></select></label>
        <label>{tr("Jour (facultatif)", "Day (optional)")}<input name="jour" type="date" min={dayPlus(0)} max={dayPlus(180)} defaultValue={rent ? "" : day(s.jour)} className={field} /></label>
      </div>
      {go}
    </form>
  );
  const car = (
    <form action={saveWish} className={box}><input type="hidden" name="type" value="location" />
      <h2 className="text-base font-bold">{tr("Un véhicule à louer", "A vehicle to rent")}</h2>
      <div className="grid gap-3 sm:grid-cols-3">
        <label>{tr("Ville", "City")}<select name="de" defaultValue={city(rent ? s.de : undefined, "Abidjan")} className={field}><CityOptions places={places} /></select></label>
        <label>{tr("Du", "First day")}<input name="jour" type="date" required min={dayPlus(0)} max={dayPlus(180)} defaultValue={(rent && day(s.jour)) || dayPlus(1)} className={field} /></label>
        <label>{tr("Au (inclus)", "To (included)")}<input name="fin" type="date" required min={dayPlus(0)} max={dayPlus(210)} defaultValue={(rent && day(s.fin)) || dayPlus(2)} className={field} /></label>
      </div>
      {go}
    </form>
  );
  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-extrabold">{tr("Prévenez-moi", "Notify me")}</h1>
      {s.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(s.ok)}</p>}
      {(s.error || error) && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{s.error ? tx(s.error) : tr("La liste n'a pas pu être chargée : rechargez la page.", "The list could not be loaded: please reload the page.")}</p>}
      {asked && <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("Vérifiez votre recherche, puis touchez « Prévenez-moi ».", "Check your search, then tap Notify me.")}</p>}
      {asked && (rent ? car : trip)}
      {list.length > 0 && (
        <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">{tr("Mes recherches suivies", "My followed searches")} ({list.length})</h2>
          {list.map((w) => (
            <div key={w.id} className="space-y-2 border-t pt-3">
              <p className="font-bold">{w.kind === "location" ? `${tr("Location", "Rental")} · ${w.origin}` : `${w.origin} → ${w.destination}`}</p>
              <p className="text-navy/70">{w.kind === "location" ? `${fmtDay(w.day!)} → ${fmtDay(w.day_end!)}` : w.day ? fmtDay(w.day) : `${tr("Tous les jours, jusqu'au", "Any day, until")} ${fmtDay(w.until)}`} · {w.matches > 0 ? `${w.matches} ${tr("offre(s) en ce moment", "offer(s) right now")}` : tr("rien pour le moment", "nothing for now")}</p>
              <div className="flex flex-wrap items-center gap-4">
                {w.matches > 0 && <Link href={see(w)} className="rounded bg-navy px-4 py-2 font-bold text-white">{tr("Voir les offres", "See the offers")}</Link>}
                <form action={removeWish}><input type="hidden" name="id" value={w.id} /><button className="font-semibold underline" type="submit">{tr("Ne plus me prévenir", "Stop telling me")}</button></form>
              </div>
            </div>
          ))}
        </section>
      )}
      {list.length > 0 && <NotificationPermission compact />}
      {!(asked && !rent) && trip}
      {!(asked && rent) && car}
      <p className="text-xs text-navy/70">{tr("Une alerte par recherche et par jour au plus, seulement s'il y a du nouveau. Sans date, la recherche est suivie 60 jours. 10 recherches au plus. Une alerte ne réserve pas la place.", "At most one alert per search per day, and only if there is something new. Without a date, the search is followed for 60 days. 10 searches at most. An alert does not hold a seat.")}</p>
    </div>
  );
}
