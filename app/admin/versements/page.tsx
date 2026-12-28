import type { Metadata } from "next";
import AdminNav from "@/components/AdminNav";
import MoveList, { type Move } from "@/components/MoveList";
import { fcfa } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { pay } from "../equipe-actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Versements — Transvia Africa" };

export default async function VersementsPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const [budget, moves] = await Promise.all([supabase.rpc("fin_budget_left"), supabase.rpc("fin_moves_list", { p_limit: 50 })]);
  const left = Number(budget.data ?? 0);
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/versements" ok={searchParams.ok} error={searchParams.error ?? budget.error?.message ?? moves.error?.message} />
      <h1 className="text-2xl font-extrabold">Versements de l&apos;équipe</h1>
      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <p>Budget disponible : <b className="text-lg">{fcfa(left)}</b></p>
        {left <= 0 && <p className="rounded bg-amber/20 p-3 font-semibold">Le budget est vide : la Finance ou le Fondateur doit d&apos;abord le doter depuis la page Finance.</p>}
        <form action={pay} className="space-y-2">
          <div className="flex flex-wrap gap-2">
            <select name="sense" aria-label="Opération" className="rounded border px-2 py-2"><option value="versement">Verser</option><option value="reprise">Reprendre (erreur)</option></select>
            <input name="amount" type="number" required min={1} max={10000000} aria-label="Montant en FCFA" placeholder="Montant FCFA" className="w-36 rounded border px-2 py-2" />
            <input name="email" type="email" required aria-label="E-mail de la personne" placeholder="E-mail de la personne" className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />
          </div>
          <input name="reason" required maxLength={200} aria-label="Motif" placeholder="Motif (visible par la personne)" className="w-full rounded border px-3 py-2" />
          <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">Confirmer</button>
        </form>
        <p className="text-xs text-navy/70">L&apos;argent arrive tout de suite sur le Wallet. Chaque écriture porte votre nom et ne peut pas être effacée. Personne ne peut se verser d&apos;argent à soi-même.</p>
      </section>
      <section className="rounded-xl bg-white p-4 shadow-sm"><h2 className="mb-2 font-bold">Dernières écritures</h2><MoveList moves={(moves.data ?? []) as Move[]} /></section>
    </div>
  );
}
