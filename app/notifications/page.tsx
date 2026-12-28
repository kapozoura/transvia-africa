import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import NotificationPermission from "@/components/NotificationPermission";
import { createClient } from "@/lib/supabase/server";
import { openNotification, readAll } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Notifications — Transvia Africa" };

export default async function NotificationsPage() {
  const { note, noteTitle, tr, fmtDate } = getTr();
  const supabase = createClient();
  const [{ data: push }, { data, error }] = await Promise.all([supabase.rpc("push_state"), supabase.from("notifications").select("id, title, body, link, read_at, created_at").order("id", { ascending: false }).limit(50)]);
  const list = data ?? [];
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{tr("Notifications", "Notifications")}</h1>
        {list.some((n) => !n.read_at) && <form action={readAll}><button className="text-sm font-semibold underline" type="submit">{tr("Tout marquer comme lu", "Mark all as read")}</button></form>}
      </div>
      <NotificationPermission quiet={(push as { night_quiet: boolean } | null)?.night_quiet ?? true} />
      {error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tr("Les notifications n'ont pas pu être chargées : réessayez dans un instant.", "Notifications could not be loaded: try again in a moment.")}</p>}
      {!error && list.length === 0 && <p className="rounded-xl bg-white p-4 text-sm shadow-sm">{tr("Rien pour le moment. Vos réservations, courses, colis et validations apparaîtront ici.", "Nothing for now. Your bookings, rides, parcels and approvals will appear here.")}</p>}
      <ul className="space-y-2">
        {list.map((n) => (
          <li key={n.id}>
            <form action={openNotification}>
              <input type="hidden" name="id" value={n.id} />
              <button type="submit" className={`block w-full rounded-xl p-4 text-start shadow-sm ${n.read_at ? "bg-white" : "bg-amber/20"}`}>
                <span className="block font-bold">{noteTitle(n.title)}{!n.read_at && <span className="ms-2 rounded bg-amber px-2 py-0.5 text-xs">{tr("Nouveau", "New")}</span>}</span>
                {n.body && <span className="block break-words text-sm">{note(n.body, n.title)}</span>}
                <span className="block text-xs text-navy/70">{fmtDate(n.created_at)}</span>
              </button>
            </form>
          </li>
        ))}
      </ul>
    </div>
  );
}
