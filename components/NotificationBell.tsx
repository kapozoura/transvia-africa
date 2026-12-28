"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import Icon from "@/components/Icon";
import { useTr } from "@/components/Langue";
import { reportError } from "@/lib/panne";
import { subscribed } from "@/lib/push";
import { createClient } from "@/lib/supabase/client";

type Notif = { id: number; title: string; body: string; link: string };
const EVERY = 20000;

// Compteur dans l'en-tête : vérifie toutes les 20 s, et tout de suite au retour sur l'onglet.
export default function NotificationBell({ initial, latest, label }: { initial: number; latest: number; label: string }) {
  const { lang, tr } = useTr();
  const router = useRouter();
  const [count, setCount] = useState(initial);
  const [toast, setToast] = useState<Notif | null>(null);
  const last = useRef(latest);

  useEffect(() => {
    setCount(initial);
    last.current = Math.max(last.current, latest);
  }, [initial, latest]);

  // Pastille sur l'icône de l'application installée.
  useEffect(() => {
    if ("setAppBadge" in navigator) (count > 0 ? navigator.setAppBadge(count) : navigator.clearAppBadge()).catch(() => undefined);
  }, [count]);

  useEffect(() => {
    const supabase = createClient();
    let stopped = false;
    async function check() {
      // Déconnecté dans un autre onglet : rien à demander.
      if (!(await supabase.auth.getSession()).data.session) return;
      const { data, count: unread, error } = await supabase.from("notifications").select("id, title, body, link", { count: "exact" }).is("read_at", null).order("id", { ascending: false }).limit(1);
      if (stopped) return;
      if (error) { reportError("lecture", error.message); return; }
      setCount(unread ?? 0);
      const newest = data?.[0] as Notif | undefined;
      if (!newest || newest.id <= last.current) return;
      last.current = newest.id;
      setToast(newest);
      router.refresh(); // la page ouverte montre aussitôt le nouvel état
      // Avec les alertes de l'appareil, c'est le service d'alerte qui prévient : pas deux fois.
      if (document.hidden && !(await subscribed().catch(() => false)) && "Notification" in window && Notification.permission === "granted" && "serviceWorker" in navigator) {
        const registration = await navigator.serviceWorker.register("/sw.js").then(() => navigator.serviceWorker.ready).catch(() => null);
        await registration?.showNotification(newest.title, { body: newest.body, tag: newest.link, data: { link: `/notifications/${newest.id}` } });
      }
    }
    const visible = () => { if (!document.hidden) void check(); };
    const timer = setInterval(() => void check(), EVERY);
    // Une alerte vient d'arriver : on n'attend pas les 20 secondes.
    const pushed = (e: MessageEvent) => { if (e.data === "alerte") void check(); };
    navigator.serviceWorker?.addEventListener("message", pushed);
    document.addEventListener("visibilitychange", visible);
    return () => { stopped = true; clearInterval(timer); navigator.serviceWorker?.removeEventListener("message", pushed); document.removeEventListener("visibilitychange", visible); };
  }, [router]);

  useEffect(() => {
    if (!toast) return;
    const timer = setTimeout(() => setToast(null), 10000);
    return () => clearTimeout(timer);
  }, [toast]);

  return (
    <>
      <Link href="/notifications" className="relative flex items-center hover:text-amber">
        <span className="sm:hidden"><Icon name="alertes" size={22} /></span><span className="sr-only sm:not-sr-only">{label}</span>{count > 0 && <span className="absolute -end-2 -top-2 rounded-full bg-amber px-1.5 text-xs font-bold text-navy sm:static sm:ms-1 sm:px-2 sm:py-0.5">{count > 99 ? "99+" : count}</span>}
      </Link>
      <div role="status" className="fixed inset-x-4 bottom-20 z-50 sm:bottom-4 mx-auto max-w-md">
        {toast && (
          <div className="flex items-start justify-between gap-3 rounded-xl bg-navy p-4 text-white shadow-lg ring-1 ring-white/20">
            <button type="button" className="min-w-0 text-start" onClick={() => { setToast(null); router.push("/notifications"); }}>
              <span className="block font-bold">{lang === "fr" ? toast.title : tr("", "New notification")}</span>
              <span className="block break-words text-sm text-white/80">{lang === "fr" ? toast.body : ""}</span>
            </button>
            <button type="button" aria-label={tr("Fermer", "Close")} className="px-2 text-xl leading-none" onClick={() => setToast(null)}>×</button>
          </div>
        )}
      </div>
    </>
  );
}
