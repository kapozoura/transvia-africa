import Icon from "@/components/Icon";
import { getT } from "@/lib/i18n";
import { dayPlus } from "@/lib/roles";
import CityOptions from "@/components/CityOptions";
import { getPlaces } from "@/lib/pays";

// Recherche d'un trajet entre villes, ouverte à tous.
export default async function SearchForm({ from = "Abidjan", to = "Bouaké", day = "" }: { from?: string; to?: string; day?: string }) {
  const t = getT(), places = await getPlaces();
  const field = "mt-1 block w-full rounded border px-3 py-2 font-normal text-navy";
  return (
    <form action="/recherche" className="grid gap-3 rounded-xl bg-white p-4 text-sm font-semibold text-navy shadow-sm sm:grid-cols-2 lg:grid-cols-[1fr_1fr_1fr_auto] sm:items-end">
      <label>{t("Départ", "From")}<select name="de" defaultValue={from} className={field}><CityOptions places={places} /></select></label>
      <label>{t("Arrivée", "To")}<select name="a" defaultValue={to} className={field}><CityOptions places={places} /></select></label>
      <label>{t("Jour (facultatif)", "Day (optional)")}<input name="jour" type="date" min={dayPlus(0)} defaultValue={day} className={field} /></label>
      <button className="flex items-center justify-center gap-2 rounded bg-amber px-5 py-2 text-base font-bold" type="submit"><Icon name="recherche" size={20} />{t("Rechercher", "Search")}</button>
    </form>
  );
}
