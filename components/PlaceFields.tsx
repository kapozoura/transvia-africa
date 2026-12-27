"use client";

import { useState } from "react";
import { useTr } from "@/components/Langue";
import FavPick from "@/components/FavPick";
import type { Favorite } from "@/lib/favoris";
import { SLOTS, slotText, type Relay } from "@/lib/colis";
import { VTC_ZONES, fcfa } from "@/lib/roles";

type Values = { zone?: string; address?: string; landmark?: string | null; name?: string; phone?: string; date?: string; hour?: number };

// Adresse, contact et créneau de deux heures, pour une collecte ou une livraison.
export function HomeFields({ prefix, city, min, max, values = {}, contact, places = [] }: { prefix: string; city: string; min: string; max: string; values?: Values; contact: string; places?: Favorite[] }) {
  const { lang, tr } = useTr();
  const field = "mt-1 block w-full rounded border px-3 py-2 font-normal";
  // Seuls les créneaux que la base accepte sont proposés, et le premier possible est choisi d'office.
  const hoursOf = (d: string) => SLOTS.filter((h) => { const t = Date.parse(`${d}T${String(h).padStart(2, "0")}:00:00Z`); return t >= Date.parse(min) && t <= Date.parse(max); });
  const days = Array.from({ length: 40 }, (_, i) => new Date(Date.parse(min) + i * 86400000).toISOString().slice(0, 10)).filter((d) => d <= max.slice(0, 10) && hoursOf(d).length > 0);
  const [date, setDate] = useState(values.date && days.includes(values.date) ? values.date : days[0] ?? "");
  const hours = date ? hoursOf(date) : [];
  if (days.length === 0) return <p className="rounded bg-amber/20 p-2 text-sm font-semibold">{tr("Il est trop tard pour une collecte à domicile avant ce départ : déposez le colis en gare ou choisissez un autre départ.", "It is too late for a home collection before this departure: drop the parcel at the station or choose another departure.")}</p>;
  return (
    <div className="grid gap-2 text-sm font-semibold sm:grid-cols-2">
      {places.some((p) => p.city === city) && <div className="sm:col-span-2"><FavPick label={tr("Mes adresses", "My addresses")} items={places.filter((p) => p.city === city).map((p) => ({ id: p.id, label: p.name, values: { [`${prefix}_zone`]: p.zone ?? "", [`${prefix}_address`]: p.address ?? "", [`${prefix}_landmark`]: p.landmark ?? "" } }))} /></div>}
      <label>{tr("Quartier", "Area")}{city === "Abidjan"
        ? <select name={`${prefix}_zone`} defaultValue={values.zone} className={field}>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select>
        : <input name={`${prefix}_zone`} required minLength={2} maxLength={60} defaultValue={values.zone} className={field} />}</label>
      <label>{tr("Adresse", "Address")}<input name={`${prefix}_address`} required minLength={5} maxLength={200} defaultValue={values.address} placeholder={tr("Rue, immeuble, porte", "Street, building, door")} className={field} /></label>
      <label className="sm:col-span-2">{tr("Repère (facultatif)", "Landmark (optional)")}<input name={`${prefix}_landmark`} maxLength={200} defaultValue={values.landmark ?? ""} placeholder={tr("Portail bleu, face à la pharmacie", "Blue gate, opposite the pharmacy")} className={field} /></label>
      <label>{tr("Jour", "Day")}<input name={`${prefix}_date`} type="date" required min={days[0]} max={days[days.length - 1]} value={date} onChange={(e) => setDate(e.target.value)} className={field} /></label>
      <label>{tr("Créneau", "Time slot")}<select name={`${prefix}_hour`} key={date} defaultValue={values.hour && hours.includes(values.hour) ? values.hour : hours[0]} required className={field}>{hours.map((h) => <option key={h} value={h}>{lang === "fr" ? slotText(h) : `${h}:00–${h + 2}:00`}</option>)}</select></label>
      <label>{tr("Personne sur place", "Person on site")}<input name={`${prefix}_name`} maxLength={60} defaultValue={values.name} placeholder={contact} className={field} /></label>
      <label>{tr("Son téléphone", "Their phone")}<input name={`${prefix}_phone`} type="tel" maxLength={22} defaultValue={values.phone} placeholder={contact} className={field} /></label>
    </div>
  );
}

export default function PlaceFields({ prefix, title, station, city, relays, fees, min, max, contact, places = [] }: {
  prefix: string; title: string; station: string; city: string; relays: Relay[]; fees: { domicile: number; relais: number }; min: string; max: string; contact: string; places?: Favorite[];
}) {
  const { tr } = useTr();
  const [mode, setMode] = useState("gare");
  const options: [string, string][] = [["gare", `${station}${tr(" : gratuit", ": free")}`], ["domicile", `${tr("À domicile :", "At home:")} ${fcfa(fees.domicile)}`], ["relais", `${tr("Point relais :", "Pick-up point:")} ${fcfa(fees.relais)}`]];
  return (
    <fieldset className="space-y-2 rounded border p-3">
      <legend className="px-1 font-bold">{title}, {city}</legend>
      {options.map(([k, l]) => (
        <label key={k} className={`block text-sm ${k === "relais" && relays.length === 0 ? "text-navy/70" : ""}`}><input type="radio" name={`${prefix}_mode`} value={k} checked={mode === k} disabled={k === "relais" && relays.length === 0} onChange={() => setMode(k)} className="me-2" />{l}{k === "relais" && relays.length === 0 ? tr(" (aucun point relais ouvert dans cette ville)", " (no pick-up point open in this city)") : ""}</label>
      ))}
      {mode === "domicile" && <HomeFields prefix={prefix} city={city} min={min} max={max} contact={contact} places={places} />}
      {mode === "relais" && <select name={`${prefix}_relay`} aria-label={tr("Point relais", "Pick-up point")} className="w-full rounded border px-3 py-2 text-sm">{relays.map((r) => <option key={r.id} value={r.id}>{r.zone} : {r.name}, {r.address} ({r.hours})</option>)}</select>}
    </fieldset>
  );
}
