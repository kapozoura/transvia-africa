"use client";

import { useState } from "react";
import { useTr } from "@/components/Langue";
import SpotMap from "@/components/SpotMap";
import { googleLink, wazeLink, type Spot } from "@/lib/carte";

// Ce que voit le chauffeur : repère, itinéraire dans son application habituelle, carte s'il l'ouvre.
export default function SpotView({ spot, title }: { spot?: Pick<Spot, "side" | "note" | "lat" | "lon">; title?: string }) {
  const { tr } = useTr();
  const [open, setOpen] = useState(false);
  if (!spot) return null;
  const p = spot.lat != null && spot.lon != null ? { lat: spot.lat, lon: spot.lon } : null;
  const start = spot.side === "depart";
  const go = "rounded bg-navy px-3 py-2 font-bold text-white";
  return (
    <div className="space-y-2 rounded bg-sand p-3 text-sm">
      <p><b>{title ?? (start ? tr("Point de départ :", "Pick-up point:") : tr("Point d'arrivée :", "Drop-off point:"))}</b> {spot.note || tr("placé sur la carte", "placed on the map")}</p>
      {p && <div className="flex flex-wrap items-center gap-2"><a href={googleLink(p)} target="_blank" rel="noreferrer" className={go}>Google Maps</a><a href={wazeLink(p)} target="_blank" rel="noreferrer" className={go}>Waze</a><button type="button" className="font-semibold underline" onClick={() => setOpen(!open)}>{open ? tr("Fermer la carte", "Close the map") : tr("Voir sur la carte", "See on the map")}</button></div>}
      {p && open && <SpotMap at={p} zoom={16} label={start ? tr("Carte du point de départ", "Map of the pick-up point") : tr("Carte du point d'arrivée", "Map of the drop-off point")} />}
    </div>
  );
}
