"use client";

import { useEffect } from "react";
import { useTr } from "@/components/Langue";
import { forgetVisit, turnOn } from "@/lib/push";

// Prépare l'application installable et garde les alertes de l'appareil à jour. Les billets gardés sur l'appareil sont effacés dès que personne n'est connecté.
export default function PwaSetup({ signedIn }: { signedIn: boolean }) {
  const { lang } = useTr();
  useEffect(() => {
    if (!("serviceWorker" in navigator)) return;
    navigator.serviceWorker.register("/sw.js").catch(() => undefined);
    if (signedIn) { void turnOn(lang, true); return; }
    forgetVisit();
    if ("caches" in window) void caches.delete("tv-billets");
    if ("clearAppBadge" in navigator) navigator.clearAppBadge().catch(() => undefined);
  }, [signedIn, lang]);
  return null;
}
