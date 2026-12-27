import type { Metadata } from "next";
import Link from "next/link";
import { getFavorites, type Favorite } from "@/lib/favoris";
import { getTr } from "@/lib/langue";
import { VTC_ZONES } from "@/lib/roles";
import { removeFavorite, saveFavorite } from "./actions";
import CityOptions from "@/components/CityOptions";
import { getPlaces } from "@/lib/pays";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Mes favoris — Transvia Africa" };

export default async function FavoritesPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx } = getTr();
  const [list, towns] = await Promise.all([getFavorites(), getPlaces()]);
  const people = list.filter((x) => x.kind === "personne"), places = list.filter((x) => x.kind === "adresse");
  const field = "mt-1 block w-full rounded border px-3 py-2 font-normal";
  const save = <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button>;
  const person = (x?: Favorite) => (
    <form action={saveFavorite} className="grid gap-2 text-sm font-semibold sm:grid-cols-2">
      <input type="hidden" name="kind" value="personne" />{x && <input type="hidden" name="id" value={x.id} />}
      <label>{tr("Nom", "Name")}<input name="name" required minLength={2} maxLength={60} defaultValue={x?.name} className={field} /></label>
      <label>{tr("Téléphone", "Phone")}<input name="phone" type="tel" maxLength={22} defaultValue={x?.phone ?? ""} className={field} /></label>
      <div>{save}</div>
    </form>
  );
  const place = (x?: Favorite) => (
    <form action={saveFavorite} className="grid gap-2 text-sm font-semibold sm:grid-cols-2">
      <input type="hidden" name="kind" value="adresse" />{x && <input type="hidden" name="id" value={x.id} />}
      <label>{tr("Nom de l'adresse", "Name of the address")}<input name="name" required minLength={2} maxLength={60} defaultValue={x?.name} placeholder={tr("Maison, Bureau…", "Home, Office…")} className={field} /></label>
      <label>{tr("Ville", "City")}<select name="city" defaultValue={x?.city ?? "Abidjan"} className={field}><CityOptions places={towns} /></select></label>
      <label>{tr("Quartier à Abidjan", "Area in Abidjan")}<select name="zone" defaultValue={x?.city === "Abidjan" ? x.zone ?? "" : ""} className={field}>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select></label>
      <label>{tr("Quartier dans une autre ville", "Area in another city")}<input name="zone_other" maxLength={60} defaultValue={x && x.city !== "Abidjan" ? x.zone ?? "" : ""} className={field} /></label>
      <label>{tr("Adresse", "Address")}<input name="address" required minLength={5} maxLength={200} defaultValue={x?.address ?? ""} placeholder={tr("Rue, immeuble, porte", "Street, building, door")} className={field} /></label>
      <label>{tr("Repère (facultatif)", "Landmark (optional)")}<input name="landmark" maxLength={200} defaultValue={x?.landmark ?? ""} className={field} /></label>
      <div>{save}</div>
    </form>
  );
  const row = (x: Favorite, detail: string, form: React.ReactNode) => (
    <div key={x.id} className="space-y-2 border-t pt-2 text-sm">
      <div className="flex flex-wrap items-center justify-between gap-2"><p className="min-w-0 break-words"><b>{x.name}</b>{detail ? ` · ${detail}` : ""}</p>
        <form action={removeFavorite}><input type="hidden" name="id" value={x.id} /><button className="font-semibold underline" type="submit">{tr("Retirer", "Remove")}</button></form></div>
      <details><summary className="cursor-pointer font-semibold underline">{tr("Modifier", "Edit")}</summary><div className="mt-2">{form}</div></details>
    </div>
  );
  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">{tr("Mes favoris", "My favourites")}</h1>
      <p className="text-sm text-navy/70">{tr("Vos favoris remplissent les formulaires en un geste : voyageurs, destinataires, adresses de collecte et de livraison, VTC. Vous seul les voyez.", "Your favourites fill in forms in one tap: travellers, recipients, collection and delivery addresses, city rides. Only you can see them.")}</p>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{tr("Personnes", "People")} ({people.length})</h2>
        {people.map((x) => row(x, x.phone ?? "", person(x)))}
        <details open={people.length === 0}><summary className="cursor-pointer text-sm font-bold">{tr("Ajouter une personne", "Add a person")}</summary><div className="mt-2">{person()}</div></details>
      </section>
      <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{tr("Adresses", "Addresses")} ({places.length})</h2>
        {places.map((x) => row(x, `${x.address}, ${x.zone}, ${x.city}`, place(x)))}
        <details open={places.length === 0}><summary className="cursor-pointer text-sm font-bold">{tr("Ajouter une adresse", "Add an address")}</summary><div className="mt-2">{place()}</div></details>
      </section>
      <Link href="/compte" className="text-sm font-semibold underline">{tr("Mon compte", "My account")}</Link>
    </div>
  );
}
