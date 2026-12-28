import { getTr } from "@/lib/langue";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import WishButton from "@/components/WishButton";
import CityOptions from "@/components/CityOptions";
import { getPlaces } from "@/lib/pays";


export const dynamic = "force-dynamic";

type Dep = {
  id: string; company_name: string; origin: string; destination: string; departs_at: string; arrives_at: string;
  delay_min: number; price_fcfa: number; seats_left: number; vehicle_model: string;
};

export default async function AutocarPage({ searchParams }: { searchParams: { from?: string; to?: string; ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fcfa } = getTr();
  const places = await getPlaces();
  const { data } = await createClient().rpc("bus_search", {
    p_origin: searchParams.from || null, p_destination: searchParams.to || null, p_day: null,
  });
  const land = (city: string) => places.find((p) => p.cities.includes(city))?.code;
  const crosses = (a: string, b: string) => land(a) !== land(b);
  const deps = (data ?? []) as Dep[];
  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{tr("Autocar", "Coach")}</h1>
        <div className="flex flex-wrap gap-3 text-sm font-semibold">
          <Link href="/autocar/billets" className="underline">{tr("Mes billets", "My tickets")}</Link>
          <Link href="/autocar/compagnie" className="underline">{tr("Espace compagnie", "Company area")}</Link>
          <Link href="/autocar/chauffeur" className="underline">{tr("Espace chauffeur", "Driver area")}</Link>
        </div>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <form className="flex flex-wrap gap-2 rounded-xl bg-white p-4 shadow-sm">
        <select name="from" aria-label={tr("Départ", "From")} defaultValue={searchParams.from ?? ""} className="rounded border px-2 py-2">
          <option value="">{tr("Départ (toutes)", "From (any city)")}</option><CityOptions places={places} />
        </select>
        <select name="to" aria-label={tr("Arrivée", "To")} defaultValue={searchParams.to ?? ""} className="rounded border px-2 py-2">
          <option value="">{tr("Arrivée (toutes)", "To (any city)")}</option><CityOptions places={places} />
        </select>
        <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Rechercher", "Search")}</button>
      </form>
      {deps.length === 0 && <p className="text-sm text-navy/70">{tr("Aucun départ disponible pour le moment.", "No departure available for now.")}</p>}
      {deps.length === 0 && searchParams.from && searchParams.to && searchParams.from !== searchParams.to && <WishButton from={searchParams.from} to={searchParams.to} />}
      <div className="space-y-3">
        {deps.map((d) => (
          <div key={d.id} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 shadow-sm">
            <div>
              <p className="font-bold">{d.origin} → {d.destination}{crosses(d.origin, d.destination) && <span className="ms-2 rounded bg-navy px-2 py-1 text-xs text-white">{tr("International", "International")}</span>} <span className="text-sm font-normal">· {d.company_name}</span></p>
              <p className="text-sm text-navy/70">{fmtDate(d.departs_at)} → {fmtDate(d.arrives_at)} · {d.vehicle_model}</p>
              {d.delay_min > 0 && <p className="text-sm font-bold text-red-700">{tr("Retard annoncé : +", "Delay announced: +")}{d.delay_min} min</p>}
              <p className="text-xs text-navy/70">{d.seats_left} {tr("place(s) restante(s)", "seat(s) left")}</p>
            </div>
            <div className="text-end">
              <p className="text-lg font-extrabold">{fcfa(d.price_fcfa)}</p>
              <Link href={`/autocar/${d.id}`} className="mt-1 inline-block rounded bg-amber px-3 py-1 font-bold text-navy">{tr("Choisir mes sièges", "Choose my seats")}</Link>
            </div>
          </div>
        ))}
      </div>
      <p className="text-xs text-navy/70">{tr("Siège fenêtre +500 FCFA, bagage supplémentaire 2 000 FCFA, 4 sièges maximum. Annulation : 100 % à plus de 24 h du départ, 50 % entre 6 h et 24 h, 0 % en dessous.", "Window seat +500 FCFA, extra bag 2,000 FCFA, 4 seats maximum. Cancellation: 100% back more than 24 h before departure, 50% between 6 h and 24 h, nothing after that.")}</p>
    </div>
  );
}
