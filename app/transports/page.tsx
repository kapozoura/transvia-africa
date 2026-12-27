import { getTr } from "@/lib/langue";
import Link from "next/link";
import { ServiceBadge } from "@/components/Icon";
import { SERVICES } from "@/lib/services";
import { createClient } from "@/lib/supabase/server";
import AutoRefresh from "@/components/AutoRefresh";
import { TP_MODE_LABELS, VTC_ZONES, configured } from "@/lib/roles";
import { toggleFavorite } from "./actions";

export const dynamic = "force-dynamic";

type Passage = { line_id: string; code: string; mode: string; official: boolean; operator: string; stop_name: string; toward: string; frequency_min: number; fare_fcfa: number; next_at: string[] | null };
type Plan = { minutes: number; fare_fcfa: number; code1: string; board1: string; alight1: string; toward1: string; next1: string | null;
  code2: string | null; board2: string; alight2: string; toward2: string; transfer_zone: string };
type SP = { zone?: string; from?: string; to?: string; ok?: string; error?: string };

const OTHERS = ["vtc", "covoiturage", "autocar"];

export default async function TransportsPage({ searchParams }: { searchParams: SP }) {
  const { tr, tx, fmtNext, fcfa } = getTr();
  if (!configured()) return <p>{tr("Base de données non configurée.", "Database not configured.")}</p>;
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
        <h1 className="text-2xl font-extrabold">{tr("Transports publics", "Public transport")}</h1>
        <div className="flex flex-wrap gap-3 text-sm font-semibold">
          <Link href="/transports/titres" className="underline">{tr("Mes titres", "My tickets")}</Link>
          <Link href="/transports/controle" className="underline">{tr("Contrôle", "Ticket control")}</Link>
          <Link href="/transports/operateur" className="underline">{tr("Espace opérateur", "Operator area")}</Link>
        </div>
      </div>
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {(alerts ?? []).map((a) => (
        <p key={a.id} className={`rounded p-3 text-sm font-semibold ${a.disruption ? "bg-red-50 text-red-700" : "bg-amber/20"}`}>
          {tr("Ligne", "Line")} {((Array.isArray(a.tp_lines) ? a.tp_lines[0] : a.tp_lines) as { code?: string } | null)?.code} · {a.disruption ? tr("Perturbation", "Disruption") : "Information"} : {a.message}
        </p>
      ))}

      <form className="grid gap-3 rounded-xl bg-white p-4 shadow-sm sm:grid-cols-3">
        <h2 className="font-bold sm:col-span-3">{tr("Trouver un itinéraire", "Find a route")}</h2>
        <input type="hidden" name="zone" value={zone} />
        <label className="text-sm font-semibold">{tr("Départ", "From")}{zones("from", from, tr("Choisir un quartier", "Choose an area"))}</label>
        <label className="text-sm font-semibold">{tr("Arrivée", "To")}{zones("to", to, tr("Choisir un quartier", "Choose an area"))}</label>
        <button className="self-end rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Voir les options", "See the options")}</button>
      </form>
      {planning && plans.length === 0 && (
        <p className="rounded-xl bg-white p-4 text-sm shadow-sm">{from === to ? tr("Choisissez deux quartiers différents.", "Choose two different areas.") : <>{tr("Aucune ligne ne relie", "No line connects")} {from} {tr("à", "with")} {to} {tr("pour le moment.", "for now.")} <Link href={`/vtc?from=${encodeURIComponent(from)}&to=${encodeURIComponent(to)}`} className="font-bold underline">{tr("Y aller en VTC", "Take a city ride")}</Link></>}</p>
      )}
      {plans.map((p, i) => (
        <section key={i} className="space-y-1 rounded-xl bg-white p-4 shadow-sm">
          <p className="font-bold">{tr("Environ", "About")} {p.minutes} min · {fcfa(p.fare_fcfa)}</p>
          <ol className="space-y-1 text-sm">
            <li><b>{tr("Ligne", "Line")} {p.code1}</b> {tr("vers", "towards")} {p.toward1} {tr(": de", ": from")} {p.board1} {tr("à", "to")} {p.alight1}{p.next1 ? ` ${tr("· prochain passage", "· next one")} ${fmtNext(p.next1)}` : ""}</li>
            {p.code2 && <li>{tr("Changez à", "Change at")} {p.transfer_zone}{tr(", puis", ", then")} <b>{tr("ligne", "line")} {p.code2}</b> {tr("vers", "towards")} {p.toward2} {tr(": de", ": from")} {p.board2} {tr("à", "to")} {p.alight2}</li>}
          </ol>
        </section>
      ))}
      {plans.length > 0 && <p className="text-xs text-navy/70">{tr("Durée estimée, attente moyenne comprise. Il faut un ticket par ligne.", "Estimated time, average waiting included. You need one ticket per line.")}</p>}

      <section className="space-y-3">
        <h2 className="font-bold">{tr("Prochains passages", "Next departures")}</h2>
        <form className="flex items-end gap-2">
          <label className="flex-1 text-sm font-semibold">{tr("Quartier", "Area")}{zones("zone", zone)}</label>
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Afficher", "Show")}</button>
        </form>
        {passages.length === 0 && <p className="rounded-xl bg-white p-4 text-sm shadow-sm">{tr("Aucune ligne publiée à", "No line published in")} {zone} {tr("pour le moment. Les horaires apparaissent dès qu'un opérateur partenaire les publie.", "for now. Timetables appear as soon as a partner operator publishes them.")}</p>}
        {passages.length === 0 && (
          <div className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <p className="font-bold">{tr("En attendant, vous pouvez vous déplacer avec :", "In the meantime, you can travel with:")}</p>
            {OTHERS.map((k) => { const s = SERVICES.find((x) => x.key === k)!; return <Link key={k} href={k === "vtc" ? `/vtc?from=${encodeURIComponent(zone)}` : `/recherche?type=voyage`} className="flex items-center gap-3 rounded border p-2 hover:border-amber"><ServiceBadge name={s.key} color={s.color} size={32} /><span><b className="block">{tr(s.fr, s.en)}</b>{k === "vtc" ? tr("Dans Abidjan, tout de suite ou à l'heure choisie", "Within Abidjan, now or at a chosen time") : k === "covoiturage" ? tr("Vers une autre ville, avec un conducteur vérifié", "To another city, with a checked driver") : tr("Vers une autre ville, avec une compagnie", "To another city, with a coach company")}</span></Link>; })}
          </div>
        )}
        {passages.map((p) => (
          <div key={p.line_id + p.stop_name + p.toward} className="space-y-1 rounded-xl bg-white p-4 shadow-sm">
            <div className="flex flex-wrap items-start justify-between gap-2">
              <p className="font-bold">{tx(TP_MODE_LABELS[p.mode])} {p.code} {tr("vers", "towards")} {p.toward}</p>
              <p className="font-extrabold">{p.next_at?.[0] ? fmtNext(p.next_at[0]) : tr("Pas de service", "No service")}</p>
            </div>
            <p className="text-sm text-navy/70">{tr("Arrêt", "Stop")} {p.stop_name} · {p.operator} {tr("· toutes les", "· every")} {p.frequency_min} min · {fcfa(p.fare_fcfa)}{(p.next_at?.length ?? 0) > 1 ? ` ${tr("· puis", "· then")} ${p.next_at!.slice(1).map(fmtNext).join(", ")}` : ""}</p>
            {!p.official && <p className="text-sm font-semibold text-amber-700">{tr("Ligne communautaire, non officielle : horaires indicatifs", "Community line, not official: times are indicative")}</p>}
            <div className="flex flex-wrap gap-4 text-sm font-semibold">
              <Link href={`/transports/titres?line=${p.line_id}`} className="underline">{tr("Acheter un ticket", "Buy a ticket")}</Link>
              {user && <form action={toggleFavorite}><input type="hidden" name="line" value={p.line_id} /><input type="hidden" name="zone" value={zone} /><button type="submit" className="underline">{fav.has(p.line_id) ? tr("Retirer des favoris", "Remove from favourites") : tr("Ajouter aux favoris", "Add to favourites")}</button></form>}
            </div>
          </div>
        ))}
        <p className="text-xs text-navy/70">{tr("Horaires théoriques communiqués par les opérateurs, sans position en temps réel des véhicules.", "Planned times given by the operators, without live vehicle positions.")}</p>
      </section>
    </div>
  );
}
