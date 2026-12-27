import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import AutoRefresh from "@/components/AutoRefresh";
import { QUEUE_TOPICS, type Board } from "@/lib/file";
import { getTr } from "@/lib/langue";
import { createClient } from "@/lib/supabase/server";
import { leaveQueue, takeNumber } from "../../autocar/file/actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "File d'attente — Transvia Africa", robots: { index: false } };
type Mine = { number: number; topic: string; status: string; desk: string | null; ahead: number };

// Visible sans compte : des numéros et des guichets, jamais de noms.
export default async function QueuePublicPage({ params, searchParams }: { params: { id: string }; searchParams: { ecran?: string; ok?: string; error?: string } }) {
  const { tr, tx } = getTr();
  const supabase = createClient();
  const [{ data }, { data: { user } }] = await Promise.all([supabase.rpc("queue_board", { p_queue: params.id }), supabase.auth.getUser()]);
  const b = ((data ?? []) as Board[])[0];
  if (!b) notFound();
  const last = b.called[0], screen = searchParams.ecran === "1";
  if (screen) return (
    <div className="space-y-6 text-center">
      <AutoRefresh seconds={5} />
      <h1 className="text-2xl font-extrabold">{b.company} · {b.city}</h1>
      <section aria-live="polite" className="rounded-xl bg-navy p-8 text-white"><p className="text-2xl">{tr("Numéro appelé", "Number called")}</p><p className="text-[7rem] font-extrabold leading-none tabular-nums sm:text-[11rem]">{last?.number ?? "—"}</p>{last && <p className="text-4xl font-extrabold">{tr("Guichet", "Desk")} {last.desk}</p>}</section>
      {b.called.length > 1 && <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">{b.called.slice(1).map((c) => <p key={c.number} className="rounded-xl bg-white p-4 shadow-sm"><b className="block text-4xl tabular-nums">{c.number}</b>{tr("Guichet", "Desk")} {c.desk}</p>)}</div>}
      <p className="text-xl font-semibold">{b.waiting} {tr("en attente", "waiting")}</p>
    </div>
  );
  const mine = user ? (((await supabase.rpc("queue_my_ticket", { p_queue: params.id })).data ?? []) as Mine[])[0] : undefined;
  return (
    <div className="mx-auto max-w-md space-y-4 text-center">
      <AutoRefresh seconds={10} />
      <h1 className="text-2xl font-extrabold">{tr("File d'attente", "Queue")}</h1>
      <p className="font-semibold">{b.company} · {b.city}</p>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {mine && (
        <section aria-live="polite" className={`space-y-2 rounded-xl p-5 shadow-sm ${mine.status === "appele" ? "bg-green-700 text-white" : "bg-white"}`}>
          <p>{tr("Votre numéro", "Your number")}</p><p className="text-7xl font-extrabold tabular-nums">{mine.number}</p>
          {mine.status === "appele" ? <p className="text-2xl font-extrabold">{tr("C'est votre tour : guichet", "It is your turn: desk")} {mine.desk}</p> : <><p className="text-lg font-bold">{mine.ahead === 0 ? tr("Vous êtes le prochain", "You are next") : `${mine.ahead} ${tr("personne(s) avant vous", "person(s) ahead of you")}`}</p>
            <form action={leaveQueue}><input type="hidden" name="queue" value={params.id} /><button className="text-sm font-semibold underline" type="submit">{tr("Quitter la file", "Leave the queue")}</button></form></>}
        </section>
      )}
      <section className="rounded-xl bg-white p-4 shadow-sm">
        <p className="text-sm">{b.waiting} {tr("en attente", "waiting")}</p>
        {b.called.length === 0 ? <p className="text-navy/70">{tr("Aucun numéro appelé pour l'instant.", "No number called yet.")}</p> : b.called.map((c) => <p key={c.number} className="flex justify-between border-t py-2"><b className="tabular-nums">{c.number}</b><span>{tr("Guichet", "Desk")} {c.desk}</span></p>)}
      </section>
      {!mine && !b.open && <p className="rounded-xl bg-amber/20 p-4 font-semibold">{tr("La file d'attente est fermée.", "The queue is closed.")}</p>}
      {!mine && b.open && (user ? (
        <form action={takeNumber} className="space-y-3 rounded-xl bg-white p-4 shadow-sm"><input type="hidden" name="queue" value={params.id} />
          <p className="font-bold">{tr("Prendre un numéro pour :", "Take a number for:")}</p>
          <div className="grid grid-cols-2 gap-2">{Object.entries(QUEUE_TOPICS).map(([k, l]) => <button key={k} name="motif" value={k} className="rounded bg-amber px-3 py-3 font-bold text-navy">{tx(l)}</button>)}</div>
        </form>
      ) : <div className="space-y-2 rounded-xl bg-white p-4 shadow-sm"><Link href={`/auth?next=/file/${params.id}`} className="block rounded bg-amber px-4 py-3 font-bold text-navy">{tr("Se connecter pour prendre un numéro", "Sign in to take a number")}</Link><p className="text-sm text-navy/70">{tr("Sans compte, demandez un numéro à l'agent de la gare.", "Without an account, ask the station agent for a number.")}</p></div>)}
      <p className="text-xs text-navy/70">{tr("Restez près de la gare : la page se met à jour toute seule et une notification vous prévient.", "Stay near the station: the page updates by itself and a notification will tell you.")}</p>
    </div>
  );
}
