"use client";

import { useEffect } from "react";

// Prépare l'application installable. Les billets gardés sur l'appareil sont effacés dès que personne n'est connecté.
export default function PwaSetup({ signedIn }: { signedIn: boolean }) {
  useEffect(() => {
    if (!("serviceWorker" in navigator)) return;
    navigator.serviceWorker.register("/sw.js").catch(() => undefined);
    if (!signedIn && "caches" in window) void caches.delete("tv-billets");
  }, [signedIn]);
  return null;
}
