import type { Metadata } from "next";
import AdminNav from "@/components/AdminNav";
import { decideIdea } from "@/app/idees/actions";
import { IDEA_STATUS, IDEA_TOPICS, type Idea } from "@/lib/idees";
import { fmtDate } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Idées des clients — Transvia Africa" };

export default async function AdminIdeasPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const list = ((await createClient().rpc("idea_team_list")).data ?? []) as (Idea & { author: string })[];
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/idees" ok={searchParams.ok} error={searchParams.error} />
      <h1 className="text-2xl font-extrabold">Idées des clients ({list.length})</h1>
      <p className="text-sm text-navy/70">Avant de publier une idée, vérifiez qu&apos;elle ne contient ni nom, ni numéro. L&apos;auteur est prévenu de votre réponse.</p>
      {list.length === 0 && <p className="text-sm">Aucune idée pour le moment.</p>}
      {list.map((i) => (
        <form key={i.id} action={decideIdea} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <input type="hidden" name="id" value={i.id} />
          <p className="text-xs text-navy/70">{IDEA_TOPICS[i.topic]} · {i.author} · {fmtDate(i.created_at)} · {i.votes} vote(s)</p>
          <p className="whitespace-pre-wrap break-words font-semibold">{i.body}</p>
          <textarea name="answer" maxLength={600} rows={2} defaultValue={i.answer ?? ""} aria-label="Réponse" placeholder="Réponse au client (obligatoire si l'idée n'est pas retenue)" className="w-full rounded border px-3 py-2" />
          <div className="flex flex-wrap items-center gap-3"><select name="status" aria-label="État" defaultValue={i.status} className="rounded border px-2 py-2">{Object.entries(IDEA_STATUS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select><label><input type="checkbox" name="published" defaultChecked={i.published} className="mr-1" />Visible par les clients</label><button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">Enregistrer</button></div>
        </form>
      ))}
    </div>
  );
}
