"use client";

import { useEffect, useState } from "react";
import { useTr } from "@/components/Langue";
import SpotMap, { type Mark } from "@/components/SpotMap";
import { crowKm, fitZoom, type Point } from "@/lib/carte";
import { createClient } from "@/lib/supabase/client";

type Where = { lat: number; lon: number; accuracy_m: number | null; age_s: number };

// Le chauffeur, le coursier ou l'autocar sur la carte. goal : lieu exact à atteindre s'il est connu. Sans position partagée, rien ne s'affiche.
export default function RideLive({ ride, token, goal, stage, kind = "vtc" }: { ride?: string; token?: string; goal?: Point | null; stage: "approche" | "arrive" | "route"; kind?: "vtc" | "colis" | "autocar" }) {
  const { tr } = useTr();
  const [at, setAt] = useState<Where | null>(null);
  const [open, setOpen] = useState(true);
  useEffect(() => {
    // Forfait économisé : sur une connexion lente, la carte attend qu'on la demande.
    const link = (navigator as Navigator & { connection?: { saveData?: boolean; effectiveType?: string } }).connection;
    if (link?.saveData || /2g/.test(link?.effectiveType ?? "")) setOpen(false);
  }, []);
  useEffect(() => {
    const db = createClient();
    let dead = false, busy = false;
    const look = async () => {
      if (document.hidden || busy) return;
      busy = true;
      const { data, error } = kind !== "vtc" ? await (token ? db.rpc("live_where_shared", { p_kind: kind, p_token: token }) : db.rpc("live_where", { p_kind: kind, p_id: ride })) : token ? await db.rpc("vtc_where_shared", { p_token: token }) : await db.rpc("vtc_where", { p_ride: ride });
      busy = false;
      if (!dead && !error) setAt(((data ?? []) as Where[])[0] ?? null);
    };
    void look();
    const timer = setInterval(() => void look(), kind === "autocar" ? 30000 : 8000);
    const back = () => void look();
    document.addEventListener("visibilitychange", back);
    return () => { dead = true; clearInterval(timer); document.removeEventListener("visibilitychange", back); };
  }, [ride, token, kind]);
  if (!at) return null;
  const bus = kind === "autocar", old = at.age_s > (bus ? 240 : 75), min = Math.round(at.age_s / 60);
  // Même base que les tarifs : distance à vol d'oiseau × 1,3, à 15 km/h en ville. Pas de temps annoncé pour l'autocar : l'heure d'arrivée prévue est déjà affichée.
  const km = goal ? crowKm(at, goal) * 1.3 : null;
  const marks: Mark[] = [{ at, kind: bus ? "autocar" : kind === "colis" ? "coursier" : "voiture" }, ...(goal && !bus ? [{ at: goal, kind: "lieu" as const }] : [])];
  const middle = goal && !bus ? { lat: (at.lat + goal.lat) / 2, lon: (at.lon + goal.lon) / 2 } : at;
  return (
    <div className="space-y-2 rounded bg-sand p-3 text-sm">
      <p role="status" className="font-semibold">
        {old ? `${tr("Dernière position connue", "Last known position")} · ${min} min` : bus ? tr("Autocar en direct", "Coach, live") : kind === "colis" ? tr("Le coursier en direct", "The courier, live") : stage === "route" ? tr("Trajet en direct", "Live trip") : tr("Votre chauffeur en direct", "Your driver, live")}
        {!old && km !== null && stage !== "arrive" && <span className="font-normal"> · {km < 0.3 ? tr("tout près", "very close") : `${km < 10 ? km.toFixed(1) : Math.round(km)} km${bus ? "" : `, ${tr("environ", "about")} ${Math.max(1, Math.round(km * 4))} min`}`}{bus && km >= 0.3 ? ` ${tr("jusqu'à l'arrivée", "to go")}` : ""}</span>}
      </p>
      {old && <p className="text-xs text-navy/70">{bus ? tr("Le réseau est peut-être absent sur cette partie de la route. La position reprendra dès que possible.", "There may be no network on this part of the road. The position resumes as soon as possible.") : kind === "colis" ? tr("Le coursier a peut-être ouvert son application de navigation. La position reprendra quand il reviendra sur Transvia.", "The courier may have opened their navigation app. The position resumes when they return to Transvia.") : tr("Le chauffeur a peut-être ouvert son application de navigation. La position reprendra quand il reviendra sur Transvia.", "The driver may have opened their navigation app. The position resumes when they return to Transvia.")}</p>}
      <button type="button" className="font-semibold underline" onClick={() => setOpen(!open)}>{open ? tr("Fermer la carte", "Close the map") : tr("Voir sur la carte", "See on the map")}</button>
      {open && <SpotMap at={middle} zoom={bus ? 11 : goal ? fitZoom(at, goal) : 15} marks={marks} label={bus ? tr("Carte : position de l'autocar", "Map: coach position") : kind === "colis" ? tr("Carte : position du coursier", "Map: courier's position") : tr("Carte : position du chauffeur", "Map: driver's position")} />}
    </div>
  );
}
