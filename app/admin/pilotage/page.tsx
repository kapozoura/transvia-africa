import type { Metadata } from "next";
import Link from "next/link";
import AdminNav from "@/components/AdminNav";
import DayChart, { type Point } from "@/components/DayChart";
import PeriodForm from "@/components/PeriodForm";
import { num } from "@/lib/fret";
import { SERVICE_LABELS, period, sum, type DayRow, type ServiceRow } from "@/lib/pilotage";
import { ROLE_LABELS, fcfa, fmtDay } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Tableaux de bord — Transvia Africa" };
type People = { accounts: number; new_accounts: number; verified: number; buyers: number; back: number; blocked: number; roles: { role: string; active: number; waiting: number }[] };
type CountryRow = { code: string; name: string; open: boolean; accounts: number; partners: number; orders: number; volume_fcfa: number; margin_fcfa: number; cancelled: number; services: { service: string; orders: number; volume: number }[] };
type Alert = { kind: string; email: string; full_name: string; detail: string };
const ALERTS: Record<string, string> = { telephone: "Téléphone partagé", annulations: "Annulations répétées", recharges: "Recharges répétées", litiges: "Litiges confirmés" };

// Au-delà de deux mois, une barre par semaine pour rester lisible.
function points(days: DayRow[], f: (d: DayRow) => number, note?: (n: number) => string): Point[] {
  const size = days.length > 62 ? 7 : 1;
  return Array.from({ length: Math.ceil(days.length / size) }, (_, i) => days.slice(i * size, (i + 1) * size)).map((g) => ({
    label: size === 1 ? fmtDay(g[0].day) : `${fmtDay(g[0].day)} (semaine)`, value: sum(g, f), note: note?.(sum(g, (d) => d.orders)),
  }));
}

export default async function PilotagePage({ searchParams }: { searchParams: { du?: string; au?: string; service?: string } }) {
  const supabase = createClient();
  const { from, to } = period(searchParams);
  const service = searchParams.service && SERVICE_LABELS[searchParams.service] ? searchParams.service : "";
  const args = { p_from: from, p_to: to };
  const role = (await supabase.rpc("pil_role")).data as string | null;
  const seesAlerts = role === "admin" || role === "fondateur";
  const [services, days, routes, people, countries, alerts] = await Promise.all([
    supabase.rpc("pil_services", args), supabase.rpc("pil_days", { ...args, p_service: service || null }), supabase.rpc("pil_routes", { ...args, p_service: service || null }), supabase.rpc("pil_people", args), supabase.rpc("pil_countries", args),
    seesAlerts ? supabase.rpc("pil_alerts") : null,
  ]);
  const failed = [services, days, routes, people, countries, alerts].find((r) => r?.error)?.error;
  const rows = (services.data ?? []) as ServiceRow[];
  const shown = service ? rows.filter((r) => r.service === service) : rows;
  const p = (people.data ?? [])[0] as People | undefined;
  const list = (alerts?.data ?? []) as Alert[];
  const every = (countries.data ?? []) as CountryRow[], lands = every.filter((c) => c.open || c.accounts + c.orders + c.partners > 0), unknown = p && every.length ? p.accounts - sum(every, (c) => c.accounts) : 0;
  const daily = (days.data ?? []) as DayRow[];
  const closed = sum(shown, (r) => r.done + r.cancelled);
  const tiles: [string, string][] = [["Opérations payées", num(sum(shown, (r) => r.orders))], ["Volume payé par les clients", fcfa(sum(shown, (r) => r.volume_fcfa))], ["Marge de Transvia", fcfa(sum(shown, (r) => r.margin_fcfa))],
    ["Annulées, sur les opérations finies", closed ? `${Math.round((sum(shown, (r) => r.cancelled) / closed) * 100)} %` : "—"], ["En cours maintenant", num(sum(shown, (r) => r.running))], ["Clients", p ? `${num(p.buyers)}, dont ${num(p.back)} déjà venus` : "—"]];
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/pilotage" error={failed ? `Certains chiffres n'ont pas pu être chargés : ${failed.message}` : undefined} />
      <h1 className="text-2xl font-extrabold">Tableaux de bord{service ? ` — ${SERVICE_LABELS[service]}` : ""}</h1>
      <PeriodForm path="/admin/pilotage" from={from} to={to} keep={{ service }}>
        <select name="service" aria-label="Service" defaultValue={service} className="rounded border px-2 py-1"><option value="">Tous les services</option>{Object.entries(SERVICE_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
      </PeriodForm>
      <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">{tiles.map(([l, v]) => <div key={l} className="rounded-xl bg-white p-3 shadow-sm"><p className="text-xs text-navy/70">{l}</p><p className="mt-1 text-lg font-extrabold">{v}</p></div>)}</div>
      {daily.length > 0 && <DayChart title="Volume payé par les clients" unit="FCFA" points={points(daily, (d) => d.volume_fcfa, (n) => `${num(n)} opération(s)`)} />}
      {daily.length > 0 && <DayChart title="Marge de Transvia" unit="FCFA" points={points(daily, (d) => d.margin_fcfa)} />}

      <section className="rounded-xl bg-white p-4 text-sm shadow-sm">
        <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-base font-bold">Par service</h2><a href={`/admin/pilotage/export?du=${from}&au=${to}`} className="rounded bg-navy px-3 py-1 font-bold text-white">Télécharger</a></div>
        <div className="mt-2 overflow-x-auto">
          <table className="w-full min-w-[640px] text-right tabular-nums">
            <thead className="text-xs text-navy/70"><tr>{["Service", "Payées", "Volume", "Finies", "Annulées", "En cours", "Remboursé", "Partenaires", "Marge"].map((h, i) => <th key={h} scope="col" className={`py-1 font-semibold ${i ? "pl-3" : "text-left"}`}>{h}</th>)}</tr></thead>
            <tbody>
              {rows.map((r) => <tr key={r.service} className={`border-t ${r.service === service ? "bg-sand font-semibold" : ""}`}><th scope="row" className="py-1 text-left font-semibold"><Link href={`/admin/pilotage?du=${from}&au=${to}&service=${r.service}`} className="underline">{SERVICE_LABELS[r.service]}</Link></th>
                {[r.orders, r.volume_fcfa, r.done, r.cancelled, r.running, r.refunded_fcfa, r.partners_fcfa, r.margin_fcfa].map((v, i) => <td key={i} className="py-1 pl-3">{num(v)}</td>)}</tr>)}
              <tr className="border-t-2 border-navy font-bold"><th scope="row" className="py-1 text-left">Total</th>{([(r) => r.orders, (r) => r.volume_fcfa, (r) => r.done, (r) => r.cancelled, (r) => r.running, (r) => r.refunded_fcfa, (r) => r.partners_fcfa, (r) => r.margin_fcfa] as ((r: ServiceRow) => number)[]).map((f, i) => <td key={i} className="py-1 pl-3">{num(sum(rows, f))}</td>)}</tr>
            </tbody>
          </table>
        </div>
        <p className="mt-2 text-xs text-navy/60">Montants en FCFA. « Payées » et « Volume » comptent le jour du paiement ; le reste compte le jour où l&apos;opération se termine. Les cautions de location ne sont pas dans le volume.</p>
      </section>

      <section className="rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">Par pays</h2>
        {lands.map((c) => (
          <div key={c.code} className="mt-2 border-t pt-2">
            <p className="flex flex-wrap justify-between gap-2"><span><b>{c.name}</b>{c.open ? "" : " · fermé"} · {num(c.accounts)} compte(s), {num(c.partners)} partenaire(s)</span><span className="tabular-nums">{num(c.orders)} opération(s) · {fcfa(c.volume_fcfa)} · marge {fcfa(c.margin_fcfa)}{c.cancelled ? ` · ${num(c.cancelled)} annulée(s)` : ""}</span></p>
            {c.services.length > 0 && <p className="text-xs text-navy/70">{c.services.map((x) => `${SERVICE_LABELS[x.service]} ${num(x.orders)}`).join(" · ")}</p>}
          </div>
        ))}
        <p className="mt-2 text-xs text-navy/60">Le pays est celui de la ville de départ. Un compte compte dans le pays de la ville écrite dans son profil{unknown > 0 ? ` ; ${num(unknown)} compte(s) sans ville reconnue` : ""}. Les pays fermés et sans activité ne sont pas affichés.</p>
      </section>

      <section className="rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">Trajets les plus demandés</h2>
        {(routes.data ?? []).length === 0 && <p className="mt-2 text-navy/60">Rien sur cette période.</p>}
        {((routes.data ?? []) as { service: string; route: string; orders: number; volume_fcfa: number; cancelled: number }[]).map((r) => <p key={r.service + r.route} className="mt-2 flex flex-wrap justify-between gap-2 border-t pt-2"><span><b>{r.route}</b> · {SERVICE_LABELS[r.service]}</span><span className="tabular-nums">{num(r.orders)} opération(s) · {fcfa(r.volume_fcfa)}{r.cancelled ? ` · ${num(r.cancelled)} annulée(s)` : ""}</span></p>)}
      </section>

      {p && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">Comptes et partenaires</h2>
          <p>{num(p.accounts)} compte(s), dont <b>{num(p.new_accounts)} nouveau(x)</b> sur la période · {num(p.verified)} identité(s) vérifiée(s) · {num(p.blocked)} bloqué(s)</p>
          <ul className="grid gap-x-6 sm:grid-cols-2">{p.roles.map((r) => <li key={r.role} className="flex justify-between gap-2 border-t py-1"><span>{ROLE_LABELS[r.role] ?? r.role}</span><span className="tabular-nums">{num(r.active)} actif(s){r.waiting ? `, ${num(r.waiting)} en attente` : ""}</span></li>)}</ul>
        </section>
      )}
      {seesAlerts && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">Situations à regarder ({list.length})</h2>
          <p className="text-navy/60">Ce ne sont pas des preuves : vérifiez avant de décider.</p>
          {list.map((a, i) => <p key={i} className="border-t pt-2"><b>{ALERTS[a.kind] ?? a.kind}</b> · <Link href={`/admin/utilisateurs?q=${encodeURIComponent(a.email)}`} className="underline">{a.full_name || a.email}</Link> · {a.detail}</p>)}
        </section>
      )}
    </div>
  );
}
