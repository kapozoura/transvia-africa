import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import NotificationPermission from "@/components/NotificationPermission";
import { createClient } from "@/lib/supabase/server";
import { openNotification, readAll } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Notifications — Transvia Africa" };

export default async function NotificationsPage() {
  const { fr, tr, fmtDate } = getTr();
  const supabase = createClient();
  const { data, error } = await supabase.from("notifications").select("id, title, body, link, read_at, created_at").order("id", { ascending: false }).limit(50);
  const list = data ?? [];
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">Notifications</h1>
        {list.some((n) => !n.read_at) && <form action={readAll}><button className="text-sm font-semibold underline" type="submit">{tr("Tout marquer comme lu", "Mark all as read")}</button></form>}
      </div>
      <NotificationPermission />
      {!fr && <p className="text-sm text-navy/70">{tr("", "The messages below are written in French for now.")}</p>}
      {error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tr("Les notifications n'ont pas pu être chargées : réessayez dans un instant.", "Notifications could not be loaded: try again in a moment.")}</p>}
      {!error && list.length === 0 && <p className="rounded-xl bg-white p-4 text-sm shadow-sm">{tr("Rien pour le moment. Vos réservations, courses, colis et validations apparaîtront ici.", "Nothing for now. Your bookings, rides, parcels and approvals will appear here.")}</p>}
      <ul className="space-y-2">
        {list.map((n) => (
          <li key={n.id}>
            <form action={openNotification}>
              <input type="hidden" name="id" value={n.id} />
              <button type="submit" className={`block w-full rounded-xl p-4 text-start shadow-sm ${n.read_at ? "bg-white" : "bg-amber/20"}`}>
                <span className="block font-bold">{n.title}{!n.read_at && <span className="ms-2 rounded bg-amber px-2 py-0.5 text-xs">{tr("Nouveau", "New")}</span>}</span>
                {n.body && <span className="block break-words text-sm">{n.body}</span>}
                <span className="block text-xs text-navy/60">{fmtDate(n.created_at)}</span>
              </button>
            </form>
          </li>
        ))}
      </ul>
    </div>
  );
}
