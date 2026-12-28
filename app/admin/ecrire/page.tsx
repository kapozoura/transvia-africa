import type { Metadata } from "next";
import AdminNav from "@/components/AdminNav";
import { ROLE_LABELS, fmtDate } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { sendMessage } from "../equipe-actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Écrire aux utilisateurs — Transvia Africa" };
type Sent = { id: number; author: string; target: string; title: string; body: string; sent: number; read_count: number; created_at: string };

export default async function EcrirePage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { data, error } = await createClient().rpc("team_messages_list");
  const list = (data ?? []) as Sent[];
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/ecrire" ok={searchParams.ok} error={searchParams.error ?? error?.message} />
      <h1 className="text-2xl font-extrabold">Écrire aux utilisateurs</h1>
      <form action={sendMessage} className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <fieldset className="space-y-2">
          <legend className="font-semibold">Destinataire</legend>
          <label className="flex flex-wrap items-center gap-2"><input type="radio" name="target" value="personne" defaultChecked />Une personne<input name="email" type="email" aria-label="E-mail de la personne" placeholder="Son e-mail" className="min-w-0 flex-1 basis-52 rounded border px-2 py-1" /></label>
          <label className="flex flex-wrap items-center gap-2"><input type="radio" name="target" value="role" />Tous ceux qui ont ce rôle<select name="role" aria-label="Rôle" className="rounded border px-2 py-1">{Object.entries(ROLE_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
          <label className="flex items-center gap-2"><input type="radio" name="target" value="tous" />Tous les utilisateurs</label>
        </fieldset>
        <input name="title" required minLength={3} maxLength={80} aria-label="Titre" placeholder="Titre" className="w-full rounded border px-3 py-2" />
        <textarea name="body" required minLength={3} maxLength={300} rows={4} aria-label="Message" placeholder="Message (300 caractères au plus)" className="w-full rounded border px-3 py-2" />
        <button className="rounded bg-amber px-5 py-2 font-bold text-navy" type="submit">Envoyer</button>
        <p className="text-xs text-navy/70">Le message arrive dans les notifications du site, pas par e-mail ni SMS. Un message envoyé ne peut pas être repris.</p>
      </form>
      <section className="rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">Messages envoyés</h2>
        {list.length === 0 && <p className="mt-2 text-navy/70">Aucun message pour le moment.</p>}
        {list.map((m) => <div key={m.id} className="mt-2 break-words border-t pt-2"><p><b>{m.title}</b> · {m.target}</p><p>{m.body}</p><p className="text-navy/70">{m.author}, {fmtDate(m.created_at)} · {m.sent} destinataire(s), {m.read_count} lecture(s)</p></div>)}
      </section>
    </div>
  );
}
