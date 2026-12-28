import { getTr } from "@/lib/langue";
import Link from "next/link";
import PayBy from "@/components/PayBy";
import RentalPhotos, { type RentalPhoto } from "@/components/RentalPhotos";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";
import { DONNEES_ESSAI, RENTAL_KIND_LABELS, dayPlus } from "@/lib/roles";
import { requestRental } from "./actions";
import WishButton from "@/components/WishButton";
import CityOptions from "@/components/CityOptions";
import { getPlaces } from "@/lib/pays";

export const dynamic = "force-dynamic";

type SP = { city?: string; start?: string; end?: string; kind?: string; driver?: string; ok?: string; error?: string };
type Offer = { id: string; kind: string; model: string; area: string; description: string; professional: boolean; mine: boolean; price_day_fcfa: number;
  driver_fee_day_fcfa: number | null; days: number; rental_fcfa: number; deposit_fcfa: number; stars: number | null; ratings: number };

export default async function LocationPage({ searchParams }: { searchParams: SP }) {
  const { tr, tx, fmtDay, fcfa } = getTr();
  const supabase = createClient();
  const places = await getPlaces();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const city = searchParams.city || "Abidjan";
  const start = searchParams.start || dayPlus(1);
  const end = searchParams.end || dayPlus(2);
  const kind = searchParams.kind || "";
  const driver = searchParams.driver === "1";
  const [{ data, error }, { data: me }, guide] = await Promise.all([
    supabase.rpc("rental_search", { p_city: city, p_start: start, p_end: end, p_kind: kind || null, p_with_driver: driver }),
    supabase.from("profiles").select("id_verified, staff_role").eq("id", user!.id).maybeSingle(), DONNEES_ESSAI ? supabase.rpc("guide_mine") : { data: null },
  ]);
  const verified = Boolean(me?.id_verified) || (DONNEES_ESSAI && (guide.data as { identity?: string } | null)?.identity === "essai");
  const offers = (data ?? []) as Offer[];
  const { data: photoRows } = await supabase.rpc("rental_photo_list", { p_refs: [...offers.map((o) => o.id)] });
  const photosOf = (ref: string, place?: string) => ((photoRows ?? []) as RentalPhoto[]).filter((p) => p.ref === ref && (!place || p.place === place));
  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{tr("Louer un véhicule", "Rent a vehicle")}</h1>
        <div className="flex flex-wrap gap-3 text-sm font-semibold">
          <Link href="/location/mes-locations" className="underline">{tr("Mes locations", "My rentals")}</Link>
          <Link href="/location/loueur" className="underline">{tr("Mettre mon véhicule en location", "Rent out my vehicle")}</Link>
        </div>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {!verified && (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("Pour louer, votre identité doit être vérifiée une fois : envoyez votre pièce depuis", "To rent, your identity must be checked once: send your ID from")} <Link href="/compte" className="underline">{tr("Mon compte", "My account")}</Link>.{DONNEES_ESSAI && <> {tr("Pour essayer sans vrai papier :", "To try without real papers:")} <Link href="/essai" className="underline">{tr("Guide du testeur", "Tester's guide")}</Link>.</>}</p>
      )}

      <form className="grid gap-3 rounded-xl bg-white p-4 shadow-sm sm:grid-cols-3">
        <label className="text-sm font-semibold">{tr("Ville", "City")}
          <select name="city" defaultValue={city} className="mt-1 w-full rounded border px-2 py-2"><CityOptions places={places} /></select>
        </label>
        <label className="text-sm font-semibold">{tr("Du", "First day")}
          <input name="start" type="date" required min={dayPlus(0)} defaultValue={start} className="mt-1 w-full rounded border px-2 py-2" />
        </label>
        <label className="text-sm font-semibold">{tr("Au (inclus)", "To (included)")}
          <input name="end" type="date" required min={dayPlus(0)} defaultValue={end} className="mt-1 w-full rounded border px-2 py-2" />
        </label>
        <label className="text-sm font-semibold">{tr("Véhicule", "Vehicle")}
          <select name="kind" defaultValue={kind} className="mt-1 w-full rounded border px-2 py-2">
            <option value="">{tr("Tous", "All")}</option>{Object.entries(RENTAL_KIND_LABELS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}
          </select>
        </label>
        <label className="text-sm font-semibold">{tr("Conduite", "Driving")}
          <select name="driver" defaultValue={driver ? "1" : ""} className="mt-1 w-full rounded border px-2 py-2"><option value="">{tr("Sans chauffeur", "Without driver")}</option><option value="1">{tr("Avec chauffeur", "With driver")}</option></select>
        </label>
        <button className="self-end rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Rechercher", "Search")}</button>
      </form>

      {error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(frError(error))}</p>}
      {!error && offers.length === 0 && <p className="text-sm text-navy/70">{tr("Aucun véhicule disponible à", "No vehicle available in")} {city} {tr("du", "from")} {fmtDay(start)} {tr("au", "to")} {fmtDay(end)}{tr(". Essayez d'autres dates ou un autre mode.", ". Try other dates or the other driving option.")}</p>}
      {!error && offers.length === 0 && <WishButton from={city} day={start} end={end} />}
      {offers.map((o) => (
        <section key={o.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          <div className="flex flex-wrap items-start justify-between gap-2">
            <div>
              <p className="font-bold">{o.model}</p>
              <p className="text-sm text-navy/70">{tx(RENTAL_KIND_LABELS[o.kind])} · {o.area} · {o.professional ? tr("Loueur professionnel", "Professional") : tr("Particulier", "Private owner")} · {o.ratings > 0 ? `${o.stars}/5 (${o.ratings} ${tr("avis)", "reviews)")}` : tr("Pas encore noté", "Not rated yet")}</p>
            </div>
            <p className="font-extrabold">{fcfa(o.rental_fcfa)} <span className="text-sm font-normal">{tr("pour", "for")} {o.days} {tr(o.days > 1 ? "jours" : "jour", o.days > 1 ? "days" : "day")}</span></p>
          </div>
          <RentalPhotos photos={photosOf(o.id)} alt={o.model} removable={["admin", "fondateur"].includes(me?.staff_role ?? "") ? "admin" : undefined} />
          {o.description && <p className="text-sm">{o.description}</p>}
          <p className="text-sm text-navy/70">{fcfa(o.price_day_fcfa)} {tr("par jour", "per day")}{driver ? ` ${tr("+ chauffeur", "+ driver")} ${fcfa(o.driver_fee_day_fcfa)} ${tr("par jour · sans caution", "per day · no deposit")}` : o.deposit_fcfa > 0 ? ` ${tr("· caution", "· deposit")} ${fcfa(o.deposit_fcfa)}${tr(", rendue après un retour sans problème", ", returned after a return without problems")}` : tr(" · sans caution", " · no deposit")}</p>
          {o.mine ? <p className="text-sm font-bold text-amber-700">{tr("Votre annonce", "Your listing")}</p> : verified ? (
            <form action={requestRental} className="space-y-2">
              <input type="hidden" name="vehicle" value={o.id} /><input type="hidden" name="start" value={start} /><input type="hidden" name="end" value={end} />
              <input type="hidden" name="city" value={city} /><input type="hidden" name="kind" value={kind} />
              <input type="hidden" name="with_driver" value={driver ? "1" : "0"} /><input type="hidden" name="expected" value={o.rental_fcfa + o.deposit_fcfa} />
              {!driver && (
                <>
                  <input name="license" required minLength={5} placeholder={tr("Numéro de votre permis", "Your licence number")} aria-label={tr("Numéro de votre permis", "Your licence number")} className="w-full rounded border px-3 py-2 sm:w-72" />
                  <label className="block text-sm"><input type="checkbox" name="license_ok" required className="me-2" />{tr("Je certifie que mon permis", "I certify that my licence")} {o.kind === "camion" ? "C " : ""}{tr("est valide et que je conduirai moi-même.", "is valid and that I will drive myself.")}</label>
                </>
              )}
<PayBy service="location" />
              <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Demander et bloquer", "Request and hold")} {fcfa(o.rental_fcfa + o.deposit_fcfa)}</button>
            </form>
          ) : null}
        </section>
      ))}
      <p className="text-xs text-navy/70">{tr("Annulation gratuite jusqu'à 24 h avant le premier jour, puis 50 % de la location. Transvia ne fournit pas encore d'assurance de location : vérifiez avec le loueur que l'assurance du véhicule vous couvre.", "Free cancellation up to 24 h before the first day, then 50% of the rental. Transvia does not provide rental insurance yet: check with the owner that the vehicle's insurance covers you.")}</p>
    </div>
  );
}
