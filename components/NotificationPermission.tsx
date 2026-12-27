"use client";

import { useEffect, useState } from "react";

// Propose les alertes de l'appareil ; rien ne s'affiche si le navigateur ne les gère pas.
export default function NotificationPermission({ en = false }: { en?: boolean }) {
  const [state, setState] = useState<NotificationPermission | null>(null);
  useEffect(() => {
    if ("Notification" in window && "serviceWorker" in navigator) setState(Notification.permission);
  }, []);
  if (!state) return null;
  if (state === "granted") return <p className="text-sm text-navy/70">{en ? "Alerts are on for this device while Transvia stays open, even in the background." : "Alertes activées sur cet appareil, tant que Transvia reste ouvert, même en arrière-plan."}</p>;
  if (state === "denied") return <p className="text-sm text-navy/70">{en ? "Alerts are blocked on this device: allow notifications for this site in your browser settings." : "Alertes bloquées sur cet appareil : autorisez les notifications de ce site dans les réglages du navigateur."}</p>;
  return (
    <div className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
      <p>{en ? "Get an alert on this device when Transvia is open in another tab." : "Recevez une alerte sur cet appareil quand Transvia est ouvert dans un autre onglet."}</p>
      <button type="button" className="rounded bg-amber px-4 py-2 font-bold text-navy" onClick={async () => setState(await Notification.requestPermission())}>{en ? "Turn on alerts" : "Activer les alertes"}</button>
    </div>
  );
}
