import AdminNav from "@/components/AdminNav";
import { createClient } from "@/lib/supabase/server";
import { fmtDate } from "@/lib/roles";

export const dynamic = "force-dynamic";
const name = (x: unknown) => ((Array.isArray(x) ? x[0] : x) as { full_name?: string } | null)?.full_name;

export default async function JournalPage() {
  const { data, error } = await createClient().from("admin_log").select("id, action, detail, created_at, actor:profiles!actor_id(full_name), target:profiles!target_profile_id(full_name)").order("id", { ascending: false }).limit(100);
  return (
    <div className="space-y-4">
      <AdminNav current="/admin/journal" />
      <h1 className="text-2xl font-extrabold">Journal de l&apos;équipe</h1>
      <p className="text-sm text-navy/70">Les 100 dernières actions. Personne ne peut les modifier depuis le site.</p>
      {error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">Le journal n&apos;a pas pu être chargé : {error.message}</p>}
      <ul className="divide-y rounded-xl bg-white text-sm shadow-sm">
        {(data ?? []).map((l) => <li key={l.id} className="break-words p-3"><b>{l.action}</b>{name(l.target) ? ` · ${name(l.target)}` : ""}<span className="block text-navy/70">{name(l.actor) || "Équipe"}, {fmtDate(l.created_at)}{l.detail ? ` · ${l.detail}` : ""}</span></li>)}
        {!error && (data ?? []).length === 0 && <li className="p-3">Aucune action pour le moment.</li>}
      </ul>
    </div>
  );
}
