import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import { notFound } from "next/navigation";
import AutoRefresh from "@/components/AutoRefresh";
import CarpoolNav from "@/components/CarpoolNav";
import { createClient } from "@/lib/supabase/server";
import { sendMessage } from "../../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Conversation — Transvia Africa" };

type Message = { id: number; from_driver: boolean; body: string; created_at: string; read_at: string | null };
type Thread = { trip_id: string; passenger_id: string; as_driver: boolean; other_name: string; label: string; departs_at: string };

export default async function ThreadPage({ params, searchParams }: { params: { trip: string }; searchParams: { p?: string; error?: string } }) {
  const { tr, fmtDate } = getTr();
  const uuid = /^[0-9a-f-]{36}$/;
  if (!uuid.test(params.trip)) notFound();
  const passenger = uuid.test(searchParams.p ?? "") ? searchParams.p! : null;
  const supabase = createClient();
  const [{ data: rows }, { data: threads }, { data: own }] = await Promise.all([
    supabase.rpc("carpool_thread", { p_trip: params.trip, p_passenger: passenger }), supabase.rpc("carpool_threads"), supabase.rpc("carpool_search", { p_trip: params.trip }),
  ]);
  const messages = ((rows ?? []) as Message[]).reverse();
  const thread = ((threads ?? []) as Thread[]).find((t) => t.trip_id === params.trip && (!passenger || t.passenger_id === passenger));
  const trip = ((own ?? []) as { origin: string; destination: string; departs_at: string; driver_name: string; mine: boolean }[])[0];
  const asDriver = thread ? thread.as_driver : Boolean(trip?.mine);
  const observer = Boolean(passenger) && !thread && !asDriver; // équipe, après un signalement
  return (
    <div className="mx-auto max-w-xl space-y-4">
      <AutoRefresh seconds={15} />
      <h1 className="text-2xl font-extrabold">{thread?.other_name || (!asDriver && trip?.driver_name) || "Conversation"}</h1>
      <CarpoolNav current="" error={searchParams.error} />
      <p className="text-sm">{thread ? `${thread.label}, ${fmtDate(thread.departs_at)}` : trip ? `${trip.origin} → ${trip.destination}, ${fmtDate(trip.departs_at)}` : ""}</p>
      <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        {messages.length === 0 && <p>{tr("Aucun message.", "No message.")}</p>}
        {messages.map((m) => {
          const mine = m.from_driver === asDriver && !observer;
          return <div key={m.id} className={`max-w-[85%] rounded-xl p-3 ${mine ? "ms-auto bg-amber/20" : "bg-sand"}`}><p className="whitespace-pre-wrap break-words">{m.body}</p><p className="mt-1 text-xs text-navy/70">{observer ? (m.from_driver ? tr("Conducteur · ", "Driver · ") : tr("Passager · ", "Passenger · ")) : ""}{fmtDate(m.created_at)}{mine && m.read_at ? tr(" · lu", " · read") : ""}</p></div>;
        })}
      </section>
      {!observer && (
        <form action={sendMessage} className="flex gap-2">
          <input type="hidden" name="trip" value={params.trip} />{asDriver && passenger && <input type="hidden" name="passenger" value={passenger} />}
          <textarea name="body" required maxLength={500} rows={2} aria-label={tr("Votre message", "Your message")} placeholder={tr("Votre message", "Your message")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" />
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Envoyer", "Send")}</button>
        </form>
      )}
      <p className="text-xs text-navy/70">{tr("Payez toujours par Transvia : hors du site, aucun remboursement n'est possible. Les numéros sont bloqués avant la confirmation. L'équipe ne lit une conversation que si un problème est signalé.", "Always pay through Transvia: outside the site, no refund is possible. Phone numbers are blocked before confirmation. The team only reads a conversation if a problem is reported.")}</p>
    </div>
  );
}
