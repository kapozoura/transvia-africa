import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import AutoRefresh from "@/components/AutoRefresh";
import { getTr } from "@/lib/langue";
import { createClient } from "@/lib/supabase/server";
import { sendRideMessage } from "../../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Conversation VTC — Transvia Africa" };
type Message = { id: number; from_driver: boolean; body: string; created_at: string; read_at: string | null };
type Talk = { as_driver: boolean; other_name: string; label: string; at: string; open: boolean };

export default async function RideThreadPage({ params, searchParams }: { params: { ride: string }; searchParams: { error?: string } }) {
  const { tr, tx, fmtDate } = getTr();
  if (!/^[0-9a-f-]{36}$/.test(params.ride)) notFound();
  const supabase = createClient();
  const [{ data: rows }, { data: talks }] = await Promise.all([supabase.rpc("vtc_thread", { p_ride: params.ride }), supabase.rpc("vtc_talks", { p_rides: [params.ride] })]);
  const talk = ((talks ?? []) as Talk[])[0];
  const messages = ((rows ?? []) as Message[]).reverse();
  if (!talk && messages.length === 0 && !(await supabase.rpc("is_moderator")).data) notFound(); // ni client, ni chauffeur, ni équipe
  const quick = talk?.as_driver ? [tr("Je suis en route.", "I am on my way."), tr("Je suis arrivé.", "I have arrived."), tr("Je vous attends devant.", "I am waiting outside.")] : [tr("Je suis prêt.", "I am ready."), tr("J'arrive dans 5 minutes.", "I will be there in 5 minutes."), tr("Où êtes-vous ?", "Where are you?")];
  return (
    <div className="mx-auto max-w-xl space-y-4">
      <AutoRefresh seconds={10} />
      <Link href={talk?.as_driver ? "/vtc/chauffeur" : talk ? "/vtc" : "/admin/securite"} className="text-sm font-semibold underline">{tr("← Retour", "← Back")}</Link>
      <h1 className="text-2xl font-extrabold">{talk?.other_name || "Conversation"}</h1>
      {talk && <p className="text-sm">{talk.label}, {fmtDate(talk.at)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        {messages.length === 0 && <p>{tr("Aucun message.", "No message.")}</p>}
        {messages.map((m) => {
          const mine = Boolean(talk) && m.from_driver === talk.as_driver;
          return <div key={m.id} className={`max-w-[85%] rounded-xl p-3 ${mine ? "ms-auto bg-amber/20" : "bg-sand"}`}><p className="whitespace-pre-wrap break-words">{m.body}</p><p className="mt-1 text-xs text-navy/70">{talk ? "" : m.from_driver ? tr("Conducteur · ", "Driver · ") : tr("Passager · ", "Passenger · ")}{fmtDate(m.created_at)}{mine && m.read_at ? tr(" · lu", " · read") : ""}</p></div>;
        })}
      </section>
      {talk?.open && (
        <>
          <div className="flex flex-wrap gap-2">{quick.map((q) => <form key={q} action={sendRideMessage}><input type="hidden" name="ride" value={params.ride} /><button name="body" value={q} className="rounded-full border bg-white px-3 py-2 text-sm font-semibold" type="submit">{q}</button></form>)}</div>
          <form action={sendRideMessage} className="flex gap-2">
            <input type="hidden" name="ride" value={params.ride} />
            <textarea name="body" required maxLength={500} rows={2} aria-label={tr("Votre message", "Your message")} placeholder={tr("Votre message", "Your message")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" />
            <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Envoyer", "Send")}</button>
          </form>
        </>
      )}
      {talk && !talk.open && <p className="text-sm font-semibold">{tr("Cette conversation est fermée.", "This conversation is closed.")}</p>}
      <p className="text-xs text-navy/70">{tr("Les numéros de téléphone sont bloqués. Ne donnez jamais le code de prise en charge par message. La conversation se ferme 24 h après la course ; l'équipe ne la lit que si un problème est signalé.", "Phone numbers are blocked. Never give the pick-up code by message. The conversation closes 24 h after the ride; the team only reads it if a problem is reported.")}</p>
    </div>
  );
}
