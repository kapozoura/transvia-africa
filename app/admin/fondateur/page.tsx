import type { Metadata } from "next";
import Link from "next/link";
import AdminNav from "@/components/AdminNav";
import { num } from "@/lib/fret";
import { STAFF_LABELS, sum, type ServiceRow } from "@/lib/pilotage";
import { dayPlus, fcfa, fmtDate } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { setAccess } from "../equipe-actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Espace Fondateur — Transvia Africa" };
type Member = { id: string; full_name: string; email: string; staff_role: string; me: boolean; last_action: string | null };
const WHAT: Record<string, string> = {
  fondateur: "Voit et fait tout, donne les accès", admin: "Validations, litiges, utilisateurs, messages, versements dans la limite du budget", finance: "Tableaux de bord, comptabilité, dotation du budget. Ne voit pas les dossiers et ne paie personne", croissance: "Tableaux de bord, campagnes et codes promo, à faire valider par le Fondateur",
};

const DUTIES: Record<string, string> = { fondateur: "Direction, accès de l'équipe, validation des campagnes", admin: "Services, validations, litiges, utilisateurs", finance: "Comptabilité et budget de l'équipe", croissance: "Campagnes et codes promo" };
function Box({ role, members }: { role: string; members: Member[] }) {
  const list = members.filter((m) => m.staff_role === role);
  return (
    <div className={`h-full rounded border-2 p-3 text-center ${list.length > 0 ? "border-navy" : "border-dashed border-navy/30"}`}>
      <p className="font-extrabold">{STAFF_LABELS[role]}</p>
      <p className="text-xs text-navy/70">{DUTIES[role]}</p>
      {list.length > 0 ? <ul className="mt-2 space-y-1">{list.map((m) => <li key={m.id} className="break-words font-semibold">{m.full_name || m.email}{m.me ? " (vous)" : ""}</li>)}</ul> : <p className="mt-2 text-navy/70">Poste vide</p>}
    </div>
  );
}

export default async function FondateurPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const month = `${dayPlus(0).slice(0, 7)}-01`;
  const before = new Date(Date.parse(month) - 864e5).toISOString().slice(0, 10);
  const [team, fin, now, last, people] = await Promise.all([
    supabase.rpc("team_list"), supabase.rpc("fin_overview"), supabase.rpc("pil_services", { p_from: month, p_to: dayPlus(0) }), supabase.rpc("pil_services", { p_from: `${before.slice(0, 7)}-01`, p_to: before }), supabase.rpc("pil_people", { p_from: month, p_to: dayPlus(0) }),
  ]);
  const members = (team.data ?? []) as Member[];
  const f = (fin.data ?? [])[0] as { wallets_fcfa: number; held_fcfa: number; result_fcfa: number; budget_fcfa: number; gap_fcfa: number; entries_gap_fcfa: number } | undefined;
  const a = (now.data ?? []) as ServiceRow[], b = (last.data ?? []) as ServiceRow[];
  const p = (people.data ?? [])[0] as { accounts: number; new_accounts: number } | undefined;
  const good = f && Number(f.gap_fcfa) === 0 && Number(f.entries_gap_fcfa) === 0;
  const tiles: [string, string, string][] = [
    ["Volume payé ce mois", fcfa(sum(a, (r) => r.volume_fcfa)), `mois dernier entier : ${fcfa(sum(b, (r) => r.volume_fcfa))}`], ["Marge ce mois", fcfa(sum(a, (r) => r.margin_fcfa)), `mois dernier entier : ${fcfa(sum(b, (r) => r.margin_fcfa))}`],
    ["Opérations ce mois", num(sum(a, (r) => r.orders)), `mois dernier entier : ${num(sum(b, (r) => r.orders))}`], ["Comptes", num(p?.accounts ?? 0), `${num(p?.new_accounts ?? 0)} nouveau(x) ce mois`],
    ["Résultat depuis le début", fcfa(f?.result_fcfa), "marge moins versements, avantages et frais"], ["Argent des clients et partenaires", fcfa(Number(f?.wallets_fcfa ?? 0) + Number(f?.held_fcfa ?? 0)), `dont ${fcfa(f?.held_fcfa)} gardés`],
  ];
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/fondateur" ok={searchParams.ok} error={searchParams.error ?? [team, fin, now, last, people].find((r) => r.error)?.error?.message} />
      <h1 className="text-2xl font-extrabold">Espace Fondateur</h1>
      <Link href="/admin/ouverture" className="block rounded-xl bg-amber/20 p-4 text-sm font-semibold underline">Prêt à ouvrir : ce qui bloque encore l&apos;ouverture au public</Link>
      <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">{tiles.map(([l, v, n]) => <div key={l} className="rounded-xl bg-white p-3 shadow-sm"><p className="text-xs text-navy/70">{l}</p><p className="mt-1 text-lg font-extrabold">{v}</p><p className="text-xs text-navy/70">{n}</p></div>)}</div>
      {f && <p className={`rounded-xl p-4 text-sm font-semibold ${good ? "bg-green-50 text-green-700" : "bg-red-50 text-red-700"}`}>{good ? "✓ Comptabilité juste : chaque franc est retrouvé." : "⚠ Écart dans la comptabilité."} <Link href="/admin/finance" className="underline">Voir la Finance</Link></p>}
      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">Organigramme</h2>
        <div className="mx-auto max-w-xs"><Box role="fondateur" members={members} /></div>
        <div aria-hidden="true" className="mx-auto h-4 w-px bg-navy/30" />
        <ul className="grid gap-3 border-t border-navy/30 pt-4 sm:grid-cols-3">{["admin", "finance", "croissance"].map((r) => <li key={r}><Box role={r} members={members} /></li>)}</ul>
        <p className="text-xs text-navy/70">Un poste vide est tenu par le Fondateur. Les accès se changent juste en dessous.</p>
      </section>
      <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">Mon équipe ({members.length})</h2>
        {members.map((m) => (
          <div key={m.id} className="space-y-1 border-t pt-2">
            <p className="break-words"><b>{m.full_name || m.email}</b>{m.me ? " (vous)" : ""} · <span className="rounded bg-navy px-2 py-0.5 text-xs font-bold text-white">{STAFF_LABELS[m.staff_role]}</span> · {m.email}</p>
            <p className="text-navy/70">{m.last_action ? `Dernière action : ${fmtDate(m.last_action)}` : "Aucune action enregistrée"}</p>
            {!m.me && (
              <form action={setAccess} className="flex flex-wrap gap-2"><input type="hidden" name="email" value={m.email} />
                <select name="role" aria-label={`Accès de ${m.full_name || m.email}`} defaultValue={m.staff_role} className="rounded border px-2 py-1">{Object.entries(STAFF_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}<option value="">Retirer de l&apos;équipe</option></select>
                <button className="rounded border px-3 py-1 font-bold" type="submit">Changer</button></form>
            )}
          </div>
        ))}
        <form action={setAccess} className="flex flex-wrap gap-2 border-t pt-3">
          <input name="email" type="email" required aria-label="E-mail du nouveau membre" placeholder="E-mail d'un compte Transvia" className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />
          <select name="role" aria-label="Accès" defaultValue="admin" className="rounded border px-2 py-2">{Object.entries(STAFF_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
          <button className="rounded bg-amber px-3 py-2 font-bold text-navy" type="submit">Donner l&apos;accès</button>
        </form>
        <ul className="border-t pt-3 text-navy/70">{Object.entries(WHAT).map(([k, t]) => <li key={k}><b>{STAFF_LABELS[k]}</b> : {t}.</li>)}</ul>
      </section>
    </div>
  );
}
