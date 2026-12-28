"use client";

import { useState } from "react";
import { useTr } from "@/components/Langue";
import SpotMap from "@/components/SpotMap";
import { inCity, inZone, VILLES, ZONES, type Point } from "@/lib/carte";

// Point exact et repère d'un côté de la course. La carte ne se charge que si la personne l'ouvre.
// city : lieu dans une ville (colis, covoiturage), sans repère écrit, sauf si asks ; title : son titre.
export default function SpotPick({ side, zone, spot, note = "", city, title, asks = !city, mine = side === "depart" }: { side: "depart" | "arrivee"; zone: string; spot?: Point | null; note?: string; city?: string; title?: string; asks?: boolean; mine?: boolean }) {
  const { tr } = useTr();
  const start = side === "depart";
  const centre = ZONES[zone] ?? VILLES[city ?? ""] ?? VILLES.Abidjan;
  const [open, setOpen] = useState(false);
  const [point, setPoint] = useState<Point | null>(spot ?? null);
  const [view, setView] = useState<Point>(spot ?? centre);
  const [say, setSay] = useState("");
  const far = !!point && !(city ? inCity(city, point) : inZone(zone, point));
  function locate() {
    if (!navigator.geolocation) return setSay(tr("Position indisponible sur cet appareil.", "Location not available on this device."));
    setSay(tr("Recherche de votre position…", "Finding your location…"));
    navigator.geolocation.getCurrentPosition(({ coords }) => {
      const p = { lat: coords.latitude, lon: coords.longitude };
      setPoint(p); setView(p); setOpen(true);
      setSay(coords.accuracy > 100 ? tr("Position approchée : vérifiez le repère sur la carte.", "Approximate location: check the pin on the map.") : "");
    }, (e) => { setOpen(true); setSay(e.code === 1 ? tr("Position refusée : autorisez-la pour ce site dans les réglages du navigateur, ou placez le repère sur la carte.", "Location refused: allow it for this site in your browser settings, or place the pin on the map.") : tr("Position non trouvée : placez le repère sur la carte.", "Location not found: place the pin on the map.")); }, { enableHighAccuracy: true, timeout: 15000 });
  }
  const link = "font-semibold underline";
  return (
    <fieldset className="space-y-2 rounded border p-3 text-sm">
      <legend className="px-1 font-semibold">{title ?? <>{start ? tr("Où vous prendre :", "Where to pick you up in") : tr("Où vous déposer :", "Where to drop you in")} {zone} {tr("(facultatif)", "(optional)")}</>}</legend>
      <input type="hidden" name={`${side}_lat`} value={point && !far ? point.lat.toFixed(6) : ""} /><input type="hidden" name={`${side}_lon`} value={point && !far ? point.lon.toFixed(6) : ""} />
      {asks && <input name={`${side}_note`} defaultValue={note} maxLength={140} aria-label={tr("Repère", "Landmark")} placeholder={tr("Repère : portail bleu, en face de la pharmacie…", "Landmark: blue gate, opposite the pharmacy…")} className="w-full rounded border px-3 py-2" />}
      <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
        {!open && <button type="button" className={link} onClick={() => { setOpen(true); }}>{point ? tr("Voir le point sur la carte", "See the point on the map") : tr("Choisir sur la carte", "Choose on the map")}</button>}
        {mine && <button type="button" className={link} onClick={locate}>{tr("Ma position", "My location")}</button>}
        {point && <button type="button" className={link} onClick={() => { setPoint(null); setView(centre); setSay(""); }}>{tr("Retirer le point", "Remove the point")}</button>}
        {point && !far && <span className="font-semibold text-green-700">{tr("Point choisi ✓", "Point chosen ✓")}</span>}
      </div>
      {open && <><SpotMap at={view} zoom={ZONES[zone] || spot ? 15 : 13} label={tr("Carte : déplacez-la pour placer le repère", "Map: move it to place the pin")} onMove={(p) => { setPoint(p); setView(p); setSay(""); }} /><p className="text-xs text-navy/70">{tr("Déplacez la carte : le repère du milieu marque l'endroit.", "Move the map: the pin in the middle marks the place.")}</p></>}
      {far && <p role="alert" className="rounded bg-red-50 p-2 font-semibold text-red-700">{city ? tr("Ce point est trop loin de la ville : rapprochez-le.", "This point is too far from the city: move it closer.") : tr("Ce point est trop loin du quartier choisi : rapprochez-le, ou changez de quartier.", "This point is too far from the chosen area: move it closer, or change the area.")}</p>}
      {say && <p role="status">{say}</p>}
    </fieldset>
  );
}
