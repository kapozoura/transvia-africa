import type { Metadata } from "next";
import { IDEA_STATUS, IDEA_TOPICS, type Idea } from "@/lib/idees";
import { getTr } from "@/lib/langue";
import { createClient } from "@/lib/supabase/server";
import { sendIdea, voteIdea } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Boîte à idées — Transvia Africa" };

export default async function IdeasPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx } = getTr();
  const list = ((await createClient().rpc("idea_list")).data ?? []) as (Idea & { mine: boolean; voted: boolean })[];
  const mine = list.filter((i) => i.mine), others = list.filter((i) => !i.mine);
  const card = (i: Idea & { mine: boolean; voted: boolean }) => (
    <div key={i.id} className="space-y-1 rounded-xl bg-white p-4 text-sm shadow-sm">
      <p className="text-xs text-navy/70">{tx(IDEA_TOPICS[i.topic])} · <b>{tx(IDEA_STATUS[i.status])}</b>{i.mine && !i.published ? ` · ${tr("visible par vous seul", "only you can see it")}` : ""}</p>
      <p className="whitespace-pre-wrap break-words">{i.body}</p>
      {i.answer && <p className="rounded bg-sand p-2"><b>Transvia :</b> {i.answer}</p>}
      {i.mine ? (i.published && <p className="text-xs">{i.votes} {tr("vote(s)", "vote(s)")}</p>) : <form action={voteIdea}><input type="hidden" name="id" value={i.id} /><button aria-pressed={i.voted} className={`rounded border px-3 py-2 font-bold ${i.voted ? "border-navy bg-navy text-white" : ""}`} type="submit">▲ {i.votes} · {i.voted ? tr("Vous votez pour", "You voted") : tr("Je vote pour", "Vote for it")}</button></form>}
    </div>
  );
  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">{tr("Boîte à idées", "Ideas box")}</h1>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <form action={sendIdea} className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">{tr("Que faut-il améliorer ?", "What should we improve?")}</h2>
        <label className="block font-semibold">{tr("Sujet", "Topic")}<select name="topic" className="mt-1 block w-full rounded border px-2 py-2 font-normal">{Object.entries(IDEA_TOPICS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select></label>
        <label className="block font-semibold">{tr("Votre idée", "Your idea")}<textarea name="body" required minLength={10} maxLength={600} rows={4} className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
        <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Envoyer", "Send")}</button>
        <p className="text-xs text-navy/60">{tr("L'équipe lit chaque idée. Si elle la publie, les autres clients peuvent voter, sans voir votre nom. Un problème sur un voyage ? Utilisez plutôt la page Aide.", "The team reads every idea. If it is published, other customers can vote, without seeing your name. A problem with a trip? Use the Help page instead.")}</p>
      </form>
      {mine.length > 0 && <section className="space-y-3"><h2 className="font-bold">{tr("Mes idées", "My ideas")}</h2>{mine.map(card)}</section>}
      {others.length > 0 && <section className="space-y-3"><h2 className="font-bold">{tr("Idées des clients", "Customers' ideas")}</h2>{others.map(card)}</section>}
    </div>
  );
}
