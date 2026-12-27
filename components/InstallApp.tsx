"use client";

import { useEffect, useState } from "react";
import { useTr } from "@/components/Langue";

type InstallEvent = Event & { prompt: () => Promise<void> };

// Bouton d'installation (Android, ordinateur) ou explication (iPhone). Rien si l'application est déjà installée.
export default function InstallApp() {
  const { tr } = useTr();
  const [event, setEvent] = useState<InstallEvent | null>(null);
  const [ios, setIos] = useState(false);
  useEffect(() => {
    if (window.matchMedia("(display-mode: standalone)").matches) return;
    setIos(/iPhone|iPad/.test(navigator.userAgent));
    const ready = (e: Event) => { e.preventDefault(); setEvent(e as InstallEvent); };
    const done = () => setEvent(null);
    window.addEventListener("beforeinstallprompt", ready);
    window.addEventListener("appinstalled", done);
    return () => { window.removeEventListener("beforeinstallprompt", ready); window.removeEventListener("appinstalled", done); };
  }, []);
  if (!event && !ios) return null;
  return (
    <section className="flex flex-wrap items-center justify-between gap-3 rounded-xl bg-white p-4 text-sm shadow-sm">
      <div className="min-w-0 flex-1"><p className="font-bold">{tr("Installer Transvia sur cet appareil", "Install Transvia on this device")}</p>
        <p className="text-navy/70">{event ? tr("Transvia s'ouvre depuis l'écran d'accueil, comme une application.", "It opens from your home screen, like an app.") : tr("Dans Safari, touchez Partager, puis « Sur l'écran d'accueil ».", "In Safari, tap Share, then Add to Home Screen.")}</p></div>
      {event && <button type="button" className="rounded bg-amber px-4 py-2 font-bold text-navy" onClick={async () => { await event.prompt(); setEvent(null); }}>{tr("Installer", "Install")}</button>}
    </section>
  );
}
