import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import AutoRefresh from "@/components/AutoRefresh";
import CarpoolNav from "@/components/CarpoolNav";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Messages de covoiturage — Transvia Africa" };

type Thread = { trip_id: string; passenger_id: string; as_driver: boolean; other_name: string; label: string; departs_at: string; last_body: string; last_at: string; unread: number };

export default async function ThreadsPage() {
  const { tr, fmtDate } = getTr();
  const threads = ((await createClient().rpc("carpool_threads")).data ?? []) as Thread[];
  return (
    <div className="space-y-4">
      <AutoRefresh seconds={30} />
      <h1 className="text-2xl font-extrabold">{tr("Messages", "Messages")}</h1>
      <CarpoolNav current="/covoiturage/messages" />
      {threads.length === 0 && <p className="text-sm">{tr("Aucune conversation. Ouvrez un trajet pour poser une question au conducteur.", "No conversation. Open a trip to ask the driver a question.")}</p>}
      {threads.map((t) => (
        <Link key={t.trip_id + t.passenger_id} href={`/covoiturage/messages/${t.trip_id}${t.as_driver ? `?p=${t.passenger_id}` : ""}`} className="block rounded-xl bg-white p-4 text-sm shadow-sm">
          <span className="font-bold">{t.other_name || tr("Utilisateur", "User")}{t.as_driver ? tr(" (passager)", " (passenger)") : tr(" (conducteur)", " (driver)")}{t.unread > 0 && <span className="ms-2 rounded-full bg-red-600 px-2 py-0.5 text-xs text-white">{t.unread}</span>}</span>
          <span className="block text-navy/70">{t.label}, {fmtDate(t.departs_at)}</span>
          <span className="block truncate">{t.last_body}</span>
        </Link>
      ))}
    </div>
  );
}
