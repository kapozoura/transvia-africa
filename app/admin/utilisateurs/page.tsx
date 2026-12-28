import Link from "next/link";
import AdminNav from "@/components/AdminNav";
import { createClient } from "@/lib/supabase/server";
import { ROLE_LABELS, ROLE_STATUS, fmtDate } from "@/lib/roles";
import { renameUser, setBlocked, setRole } from "../securite/actions";

export const dynamic = "force-dynamic";
type User = { id: string; full_name: string; email: string; phone: string | null; city: string | null; status: string; blocked_reason: string | null; id_verified: boolean; staff: boolean; created_at: string; roles: { role: string; status: string }[]; confirmed_reports: number };

export default async function UtilisateursPage({ searchParams }: { searchParams: { q?: string; ok?: string; error?: string } }) {
  const q = (searchParams.q ?? "").slice(0, 80);
  const { data, error } = await createClient().rpc("sec_users", { p_query: q });
  const list = (data ?? []) as User[];
  return (
    <div className="space-y-4">
      <AdminNav current="/admin/utilisateurs" />
      <h1 className="text-2xl font-extrabold">Utilisateurs</h1>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {(searchParams.error || error) && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error ?? error?.message}</p>}
      <form className="flex flex-wrap gap-2"><input name="q" defaultValue={q} maxLength={80} aria-label="Rechercher" placeholder="Nom, e-mail ou téléphone" className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Rechercher</button></form>
      <p className="text-sm text-navy/70">{list.length === 50 ? "50 premiers résultats : précisez la recherche." : `${list.length} résultat(s).`}</p>
      {list.map((u) => (
        <section key={u.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <div className="flex flex-wrap justify-between gap-2">
            <p className="text-base font-bold"><Link href={`/admin/dossier/${u.id}`} className="underline">{u.full_name || "Sans nom"}</Link>{u.staff && <span className="ml-2 rounded bg-navy px-2 py-0.5 text-xs text-white">Équipe</span>}</p>
            {u.status === "bloque" && <span className="rounded bg-red-600 px-2 py-1 text-xs font-bold text-white">Compte bloqué</span>}
          </div>
          <p className="break-words">{u.email}{u.phone ? ` · ${u.phone}` : ""}{u.city ? ` · ${u.city}` : ""}</p>
          <p className="text-navy/70">Inscrit le {fmtDate(u.created_at)} · identité {u.id_verified ? "vérifiée" : "non vérifiée"} · {u.confirmed_reports} signalement(s) confirmé(s)</p>
          {u.blocked_reason && <p>Motif du blocage : {u.blocked_reason}</p>}
          {u.roles.map((r) => (
            <form key={r.role} action={setRole} className="flex flex-wrap items-center gap-2 border-t pt-2">
              <input type="hidden" name="profile" value={u.id} /><input type="hidden" name="role" value={r.role} /><input type="hidden" name="q" value={q} />
              <span className="font-semibold">{ROLE_LABELS[r.role] ?? r.role} : {ROLE_STATUS[r.status]}</span>
              {r.status === "actif" && <><input name="reason" required maxLength={300} aria-label="Motif de la suspension" placeholder="Motif" className="min-w-0 flex-1 basis-52 rounded border px-2 py-1" /><button name="decision" value="suspendu" className="rounded border border-red-600 px-3 py-1 font-bold text-red-700">Suspendre</button></>}
              {r.status === "suspendu" && <button name="decision" value="actif" className="rounded bg-green-700 px-3 py-1 font-bold text-white">Réactiver</button>}
            </form>
          ))}
          <details className="border-t pt-2"><summary className="cursor-pointer font-semibold">Corriger le nom</summary>
            <form action={renameUser} className="mt-2 flex flex-wrap items-center gap-2"><input type="hidden" name="profile" value={u.id} /><input type="hidden" name="q" value={q} />
              <input name="name" required minLength={2} maxLength={80} defaultValue={u.full_name} aria-label="Nouveau nom" className="min-w-0 flex-1 basis-52 rounded border px-2 py-1" /><input name="reason" required maxLength={300} aria-label="Motif du changement" placeholder="Motif (pièce vue, mariage…)" className="min-w-0 flex-1 basis-52 rounded border px-2 py-1" /><button className="rounded border px-3 py-1 font-bold" type="submit">Changer</button></form></details>
          {!u.staff && (
            <form action={setBlocked} className="flex flex-wrap items-center gap-2 border-t pt-2">
              <input type="hidden" name="profile" value={u.id} /><input type="hidden" name="q" value={q} />
              {u.status === "bloque" ? <button name="block" value="no" className="rounded bg-green-700 px-3 py-1 font-bold text-white">Débloquer le compte</button>
                : <><input name="reason" required maxLength={300} aria-label="Motif du blocage" placeholder="Motif du blocage (visible par la personne)" className="min-w-0 flex-1 basis-52 rounded border px-2 py-1" /><button name="block" value="yes" className="rounded bg-red-600 px-3 py-1 font-bold text-white">Bloquer le compte</button></>}
            </form>
          )}
        </section>
      ))}
    </div>
  );
}
