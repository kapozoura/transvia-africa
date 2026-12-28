import type { Metadata } from "next";
import Link from "next/link";
import AdminNav from "@/components/AdminNav";
import { launchPoints, type LaunchState, type Point } from "@/lib/ouverture";
import { DONNEES_ESSAI } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { markLaunch } from "../equipe-actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Prêt à ouvrir — Transvia Africa" };

function Item({ p }: { p: Point }) {
  return (
    <li className="flex gap-3 border-t py-3">
      <span aria-hidden="true" className={`flex h-7 w-7 shrink-0 items-center justify-center rounded-full font-bold ${p.ok ? "bg-green-700 text-white" : p.must ? "bg-red-600 text-white" : "bg-amber text-navy"}`}>{p.ok ? "✓" : "!"}</span>
      <div className="min-w-0 flex-1 space-y-2">
        <p><b>{p.title}</b><span className="block text-navy/70">{p.text}</span>{p.note && <span className="block break-words">Note : {p.note}</span>}</p>
        {!p.ok && p.link && <Link href={p.link[0]} className="inline-block rounded bg-navy px-3 py-2 font-bold text-white">{p.link[1]}</Link>}
        {p.manual && (p.ok
          ? <form action={markLaunch}><input type="hidden" name="key" value={p.key} /><button name="done" value="non" className="font-semibold underline" type="submit">Remettre à faire</button></form>
          : <form action={markLaunch} className="flex flex-wrap gap-2"><input type="hidden" name="key" value={p.key} /><input name="note" maxLength={200} aria-label={`Note pour ${p.title}`} placeholder="Note (facultatif)" className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" /><button name="done" value="oui" className="rounded border border-navy px-3 py-2 font-bold" type="submit">C&apos;est fait</button></form>)}
      </div>
    </li>
  );
}

export default async function LaunchPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const [state, fin] = await Promise.all([supabase.rpc("launch_state"), supabase.rpc("fin_overview")]);
  const f = (fin.data ?? [])[0] as { gap_fcfa: number; entries_gap_fcfa: number } | undefined;
  const points = state.data ? launchPoints(state.data as LaunchState, f ? Number(f.gap_fcfa) === 0 && Number(f.entries_gap_fcfa) === 0 : null, DONNEES_ESSAI) : [];
  const block = points.filter((p) => p.must && !p.ok), advise = points.filter((p) => !p.must && !p.ok), done = points.filter((p) => p.ok);
  const must = points.filter((p) => p.must).length;
  const card = "rounded-xl bg-white p-4 text-sm shadow-sm";
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/ouverture" ok={searchParams.ok} error={searchParams.error ?? state.error?.message} />
      <h1 className="text-2xl font-extrabold">Prêt à ouvrir</h1>
      {points.length > 0 && (
        <>
          <section className={`space-y-2 rounded-xl p-4 ${block.length ? "bg-red-50 text-red-700" : "bg-green-50 text-green-700"}`}>
            <p className="text-lg font-extrabold">{block.length ? `Pas encore : ${block.length} point(s) bloquent l'ouverture` : "Rien ne bloque l'ouverture au public"}</p>
            <div className="h-3 overflow-hidden rounded-full bg-white" aria-hidden="true"><div className="h-full rounded-full bg-green-700" style={{ width: `${Math.round(((must - block.length) / must) * 100)}%` }} /></div>
            <p className="text-sm font-semibold">{must - block.length} sur {must} points obligatoires sont faits.</p>
          </section>
          {block.length > 0 && <section className={card}><h2 className="pb-2 text-base font-bold">À faire avant d&apos;ouvrir ({block.length})</h2><ul>{block.map((p) => <Item key={p.key} p={p} />)}</ul></section>}
          {advise.length > 0 && <section className={card}><h2 className="pb-2 text-base font-bold">Conseillé, sans bloquer ({advise.length})</h2><ul>{advise.map((p) => <Item key={p.key} p={p} />)}</ul></section>}
          {done.length > 0 && <section className={card}><h2 className="pb-2 text-base font-bold">Fait ({done.length})</h2><ul>{done.map((p) => <Item key={p.key} p={p} />)}</ul></section>}
          <p className="text-xs text-navy/70">Les points avec le bouton « C&apos;est fait » ne peuvent pas être vérifiés par le site : c&apos;est vous qui les confirmez. Les autres sont mesurés à chaque ouverture de cette page.</p>
        </>
      )}
    </div>
  );
}
