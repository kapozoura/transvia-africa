"use client";

import { useState } from "react";
import { SLOTS, slotText, type Relay } from "@/lib/colis";
import { VTC_ZONES, fcfa } from "@/lib/roles";

type Values = { zone?: string; address?: string; landmark?: string | null; name?: string; phone?: string; date?: string; hour?: number };

// Adresse, contact et créneau de deux heures, pour une collecte ou une livraison.
export function HomeFields({ prefix, city, min, max, values = {}, contact }: { prefix: string; city: string; min: string; max: string; values?: Values; contact: string }) {
  const field = "mt-1 block w-full rounded border px-3 py-2 font-normal";
  return (
    <div className="grid gap-2 text-sm font-semibold sm:grid-cols-2">
      <label>Quartier{city === "Abidjan"
        ? <select name={`${prefix}_zone`} defaultValue={values.zone} className={field}>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select>
        : <input name={`${prefix}_zone`} required minLength={2} maxLength={60} defaultValue={values.zone} className={field} />}</label>
      <label>Adresse<input name={`${prefix}_address`} required minLength={5} maxLength={200} defaultValue={values.address} placeholder="Rue, immeuble, porte" className={field} /></label>
      <label className="sm:col-span-2">Repère (facultatif)<input name={`${prefix}_landmark`} maxLength={200} defaultValue={values.landmark ?? ""} placeholder="Portail bleu, face à la pharmacie" className={field} /></label>
      <label>Jour<input name={`${prefix}_date`} type="date" required min={min} max={max} defaultValue={values.date ?? min} className={field} /></label>
      <label>Créneau<select name={`${prefix}_hour`} defaultValue={values.hour ?? 10} className={field}>{SLOTS.map((h) => <option key={h} value={h}>{slotText(h)}</option>)}</select></label>
      <label>Personne sur place<input name={`${prefix}_name`} maxLength={60} defaultValue={values.name} placeholder={contact} className={field} /></label>
      <label>Son téléphone<input name={`${prefix}_phone`} type="tel" maxLength={22} defaultValue={values.phone} placeholder={contact} className={field} /></label>
    </div>
  );
}

export default function PlaceFields({ prefix, title, station, city, relays, fees, min, max, contact }: {
  prefix: string; title: string; station: string; city: string; relays: Relay[]; fees: { domicile: number; relais: number }; min: string; max: string; contact: string;
}) {
  const [mode, setMode] = useState("gare");
  const options: [string, string][] = [["gare", `${station} : gratuit`], ["domicile", `À domicile : ${fcfa(fees.domicile)}`], ["relais", `Point relais : ${fcfa(fees.relais)}`]];
  return (
    <fieldset className="space-y-2 rounded border p-3">
      <legend className="px-1 font-bold">{title}, {city}</legend>
      {options.map(([k, l]) => (
        <label key={k} className={`block text-sm ${k === "relais" && relays.length === 0 ? "text-navy/50" : ""}`}><input type="radio" name={`${prefix}_mode`} value={k} checked={mode === k} disabled={k === "relais" && relays.length === 0} onChange={() => setMode(k)} className="mr-2" />{l}{k === "relais" && relays.length === 0 ? " (aucun point relais ouvert dans cette ville)" : ""}</label>
      ))}
      {mode === "domicile" && <HomeFields prefix={prefix} city={city} min={min} max={max} contact={contact} />}
      {mode === "relais" && <select name={`${prefix}_relay`} aria-label="Point relais" className="w-full rounded border px-3 py-2 text-sm">{relays.map((r) => <option key={r.id} value={r.id}>{r.zone} : {r.name}, {r.address} ({r.hours})</option>)}</select>}
    </fieldset>
  );
}
