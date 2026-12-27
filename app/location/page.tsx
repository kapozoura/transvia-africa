import Link from "next/link";
import PayBy from "@/components/PayBy";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";
import { CITIES, RENTAL_KIND_LABELS, dayPlus, fcfa, fmtDay } from "@/lib/roles";
import { requestRental } from "./actions";

export const dynamic = "force-dynamic";

type SP = { city?: string; start?: string; end?: string; kind?: string; driver?: string; ok?: string; error?: string };
type Offer = { id: string; kind: string; model: string; area: string; description: string; professional: boolean; mine: boolean; price_day_fcfa: number;
  driver_fee_day_fcfa: number | null; days: number; rental_fcfa: number; deposit_fcfa: number; stars: number | null; ratings: number };

export default async function LocationPage({ searchParams }: { searchParams: SP }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const city = searchParams.city || "Abidjan";
  const start = searchParams.start || dayPlus(1);
  const end = searchParams.end || dayPlus(2);
  const kind = searchParams.kind || "";
  const driver = searchParams.driver === "1";
  const [{ data, error }, { data: me }] = await Promise.all([
    supabase.rpc("rental_search", { p_city: city, p_start: start, p_end: end, p_kind: kind || null, p_with_driver: driver }),
    supabase.from("profiles").select("id_verified").eq("id", user!.id).maybeSingle(),
  ]);
  const offers = (data ?? []) as Offer[];
  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">Louer un véhicule</h1>
        <div className="flex flex-wrap gap-3 text-sm font-semibold">
          <Link href="/location/mes-locations" className="underline">Mes locations</Link>
          <Link href="/location/loueur" className="underline">Mettre mon véhicule en location</Link>
        </div>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {!me?.id_verified && (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">Pour louer, votre identité doit être vérifiée une fois : envoyez votre pièce depuis <Link href="/compte" className="underline">Mon compte</Link>.</p>
      )}

      <form className="grid gap-3 rounded-xl bg-white p-4 shadow-sm sm:grid-cols-3">
        <label className="text-sm font-semibold">Ville
          <select name="city" defaultValue={city} className="mt-1 w-full rounded border px-2 py-2">{CITIES.map((c) => <option key={c}>{c}</option>)}</select>
        </label>
        <label className="text-sm font-semibold">Du
          <input name="start" type="date" required min={dayPlus(0)} defaultValue={start} className="mt-1 w-full rounded border px-2 py-2" />
        </label>
        <label className="text-sm font-semibold">Au (inclus)
          <input name="end" type="date" required min={dayPlus(0)} defaultValue={end} className="mt-1 w-full rounded border px-2 py-2" />
        </label>
        <label className="text-sm font-semibold">Véhicule
          <select name="kind" defaultValue={kind} className="mt-1 w-full rounded border px-2 py-2">
            <option value="">Tous</option>{Object.entries(RENTAL_KIND_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}
          </select>
        </label>
        <label className="text-sm font-semibold">Conduite
          <select name="driver" defaultValue={driver ? "1" : ""} className="mt-1 w-full rounded border px-2 py-2"><option value="">Sans chauffeur</option><option value="1">Avec chauffeur</option></select>
        </label>
        <button className="self-end rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Rechercher</button>
      </form>

      {error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{frError(error)}</p>}
      {!error && offers.length === 0 && <p className="text-sm text-navy/60">Aucun véhicule disponible à {city} du {fmtDay(start)} au {fmtDay(end)}. Essayez d&apos;autres dates ou un autre mode.</p>}
      {offers.map((o) => (
        <section key={o.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          <div className="flex flex-wrap items-start justify-between gap-2">
            <div>
              <p className="font-bold">{o.model}</p>
              <p className="text-sm text-navy/70">{RENTAL_KIND_LABELS[o.kind]} · {o.area} · {o.professional ? "Loueur professionnel" : "Particulier"} · {o.ratings > 0 ? `${o.stars}/5 (${o.ratings} avis)` : "Pas encore noté"}</p>
            </div>
            <p className="font-extrabold">{fcfa(o.rental_fcfa)} <span className="text-sm font-normal">pour {o.days} jour{o.days > 1 ? "s" : ""}</span></p>
          </div>
          {o.description && <p className="text-sm">{o.description}</p>}
          <p className="text-sm text-navy/70">{fcfa(o.price_day_fcfa)} par jour{driver ? ` + chauffeur ${fcfa(o.driver_fee_day_fcfa)} par jour · sans caution` : o.deposit_fcfa > 0 ? ` · caution ${fcfa(o.deposit_fcfa)}, rendue après un retour sans problème` : " · sans caution"}</p>
          {o.mine ? <p className="text-sm font-bold text-amber-700">Votre annonce</p> : me?.id_verified ? (
            <form action={requestRental} className="space-y-2">
              <input type="hidden" name="vehicle" value={o.id} /><input type="hidden" name="start" value={start} /><input type="hidden" name="end" value={end} />
              <input type="hidden" name="city" value={city} /><input type="hidden" name="kind" value={kind} />
              <input type="hidden" name="with_driver" value={driver ? "1" : "0"} /><input type="hidden" name="expected" value={o.rental_fcfa + o.deposit_fcfa} />
              {!driver && (
                <>
                  <input name="license" required minLength={5} placeholder="Numéro de votre permis" aria-label="Numéro de votre permis" className="w-full rounded border px-3 py-2 sm:w-72" />
                  <label className="block text-sm"><input type="checkbox" name="license_ok" required className="mr-2" />Je certifie que mon permis {o.kind === "camion" ? "C " : ""}est valide et que je conduirai moi-même.</label>
                </>
              )}
<PayBy service="location" />
              <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">Demander et bloquer {fcfa(o.rental_fcfa + o.deposit_fcfa)}</button>
            </form>
          ) : null}
        </section>
      ))}
      <p className="text-xs text-navy/60">Annulation gratuite jusqu&apos;à 24 h avant le premier jour, puis 50 % de la location. Transvia ne fournit pas encore d&apos;assurance de location : vérifiez avec le loueur que l&apos;assurance du véhicule vous couvre.</p>
    </div>
  );
}
