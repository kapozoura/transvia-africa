import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import AutoRefresh from "@/components/AutoRefresh";
import { TP_MODE_LABELS, VTC_ZONES, configured, fcfa, fmtNext } from "@/lib/roles";
import { toggleFavorite } from "./actions";

export const dynamic = "force-dynamic";

type Passage = { line_id: string; code: string; mode: string; official: boolean; operator: string; stop_name: string; toward: string; frequency_min: number; fare_fcfa: number; next_at: string[] | null };
type Plan = { minutes: number; fare_fcfa: number; code1: string; board1: string; alight1: string; toward1: string; next1: string | null;
  code2: string | null; board2: string; alight2: string; toward2: string; transfer_zone: string };
type SP = { zone?: string; from?: string; to?: string; ok?: string; error?: string };

export default async function TransportsPage({ searchParams }: { searchParams: SP }) {
  if (!configured()) return <p>Base de données non configurée.</p>;
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const zone = searchParams.zone || "Plateau";
  const from = searchParams.from || "";
  const to = searchParams.to || "";
  const planning = from !== "" && to !== "";
  const [{ data: pass }, { data: plan }, { data: alerts }, { data: favs }] = await Promise.all([
    supabase.rpc("tp_passages", { p_zone: zone }),
    planning ? supabase.rpc("tp_plan", { p_from: from, p_to: to }) : Promise.resolve({ data: [] }),
    supabase.from("tp_alerts").select("id, disruption, message, tp_lines(code)").order("created_at", { ascending: false }).limit(20),
    user ? supabase.from("tp_favorites").select("line_id") : Promise.resolve({ data: [] }),
  ]);
  const fav = new Set(((favs ?? []) as { line_id: string }[]).map((f) => f.line_id));
  const passages = ((pass ?? []) as Passage[]).slice().sort((a, b) => Number(fav.has(b.line_id)) - Number(fav.has(a.line_id)));
  const plans = (plan ?? []) as Plan[];
  const zones = (name: string, value: string, empty?: string) => (
    <select name={name} defaultValue={value} required className="mt-1 w-full rounded border px-2 py-2">
      {empty && <option value="">{empty}</option>}{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}
    </select>
  );
  return (
    <div className="space-y-5">
      <AutoRefresh seconds={30} />
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">Transports publics</h1>
        <div className="flex flex-wrap gap-3 text-sm font-semibold">
          <Link href="/transports/titres" className="underline">Mes titres</Link>
          <Link href="/transports/controle" className="underline">Contrôle</Link>
          <Link href="/transports/operateur" className="underline">Espace opérateur</Link>
        </div>
      </div>
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {(alerts ?? []).map((a) => (
        <p key={a.id} className={`rounded p-3 text-sm font-semibold ${a.disruption ? "bg-red-50 text-red-700" : "bg-amber/20"}`}>
          Ligne {((Array.isArray(a.tp_lines) ? a.tp_lines[0] : a.tp_lines) as { code?: string } | null)?.code} · {a.disruption ? "Perturbation" : "Information"} : {a.message}
        </p>
      ))}

      <form className="grid gap-3 rounded-xl bg-white p-4 shadow-sm sm:grid-cols-3">
        <h2 className="font-bold sm:col-span-3">Trouver un itinéraire</h2>
        <input type="hidden" name="zone" value={zone} />
        <label className="text-sm font-semibold">Départ{zones("from", from, "Choisir un quartier")}</label>
        <label className="text-sm font-semibold">Arrivée{zones("to", to, "Choisir un quartier")}</label>
        <button className="self-end rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Voir les options</button>
      </form>
      {planning && plans.length === 0 && (
        <p className="rounded-xl bg-white p-4 text-sm shadow-sm">{from === to ? "Choisissez deux quartiers différents." : <>Aucune ligne ne relie {from} à {to} pour le moment. <Link href={`/vtc?from=${encodeURIComponent(from)}&to=${encodeURIComponent(to)}`} className="font-bold underline">Y aller en VTC</Link></>}</p>
      )}
      {plans.map((p, i) => (
        <section key={i} className="space-y-1 rounded-xl bg-white p-4 shadow-sm">
          <p className="font-bold">Environ {p.minutes} min · {fcfa(p.fare_fcfa)}</p>
          <ol className="space-y-1 text-sm">
            <li><b>Ligne {p.code1}</b> vers {p.toward1} : de {p.board1} à {p.alight1}{p.next1 ? ` · prochain passage ${fmtNext(p.next1)}` : ""}</li>
            {p.code2 && <li>Changez à {p.transfer_zone}, puis <b>ligne {p.code2}</b> vers {p.toward2} : de {p.board2} à {p.alight2}</li>}
          </ol>
        </section>
      ))}
      {plans.length > 0 && <p className="text-xs text-navy/60">Durée estimée, attente moyenne comprise. Il faut un ticket par ligne.</p>}

      <section className="space-y-3">
        <h2 className="font-bold">Prochains passages</h2>
        <form className="flex items-end gap-2">
          <label className="flex-1 text-sm font-semibold">Quartier{zones("zone", zone)}</label>
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Afficher</button>
        </form>
        {passages.length === 0 && <p className="rounded-xl bg-white p-4 text-sm shadow-sm">Aucune ligne publiée à {zone} pour le moment. Les horaires apparaissent dès qu&apos;un opérateur partenaire les publie.</p>}
        {passages.map((p) => (
          <div key={p.line_id + p.stop_name + p.toward} className="space-y-1 rounded-xl bg-white p-4 shadow-sm">
            <div className="flex flex-wrap items-start justify-between gap-2">
              <p className="font-bold">{TP_MODE_LABELS[p.mode]} {p.code} vers {p.toward}</p>
              <p className="font-extrabold">{p.next_at?.[0] ? fmtNext(p.next_at[0]) : "Pas de service"}</p>
            </div>
            <p className="text-sm text-navy/70">Arrêt {p.stop_name} · {p.operator} · toutes les {p.frequency_min} min · {fcfa(p.fare_fcfa)}{(p.next_at?.length ?? 0) > 1 ? ` · puis ${p.next_at!.slice(1).map(fmtNext).join(", ")}` : ""}</p>
            {!p.official && <p className="text-sm font-semibold text-amber-700">Ligne communautaire, non officielle : horaires indicatifs</p>}
            <div className="flex flex-wrap gap-4 text-sm font-semibold">
              <Link href={`/transports/titres?line=${p.line_id}`} className="underline">Acheter un ticket</Link>
              {user && <form action={toggleFavorite}><input type="hidden" name="line" value={p.line_id} /><input type="hidden" name="zone" value={zone} /><button type="submit" className="underline">{fav.has(p.line_id) ? "Retirer des favoris" : "Ajouter aux favoris"}</button></form>}
            </div>
          </div>
        ))}
        <p className="text-xs text-navy/60">Horaires théoriques communiqués par les opérateurs, sans position en temps réel des véhicules.</p>
      </section>
    </div>
  );
}
