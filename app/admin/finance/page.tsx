import type { Metadata } from "next";
import Link from "next/link";
import AdminNav from "@/components/AdminNav";
import MoveList, { type Move } from "@/components/MoveList";
import PeriodForm from "@/components/PeriodForm";
import { num } from "@/lib/fret";
import { ENTRY_LABELS, SERVICE_LABELS, period } from "@/lib/pilotage";
import { fcfa, fmtDate } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { fund, setCredit } from "../equipe-actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Finance — Transvia Africa" };
type Overview = { recharged_fcfa: number; team_paid_fcfa: number; wallets_fcfa: number; held_fcfa: number; margin_fcfa: number; result_fcfa: number; budget_fcfa: number; insurance_fcfa: number; gap_fcfa: number; entries_gap_fcfa: number; advantages_fcfa: number; credit_fcfa: number; cash_fcfa: number; withdrawn_fcfa: number; fees_fcfa: number; leaving_fcfa: number; held: { service: string; held: number; orders: number; margin: number }[] };
type Credit = { company_id: string; name: string; rccm: string | null; owner: string; email: string; status: string; asked_fcfa: number; limit_fcfa: number; used_fcfa: number; late_fcfa: number; reason: string | null; note: string | null; asked_at: string; spent_90: number; mine: boolean };
const CREDIT_STATUS: Record<string, string> = { demande: "Demande à étudier", actif: "Accordé", refuse: "Refusé", suspendu: "Suspendu" };
type Entry = { id: number; created_at: string; who: string; email: string; kind: string; label: string; amount_fcfa: number; balance_after: number; author: string | null };

export default async function FinancePage({ searchParams }: { searchParams: { du?: string; au?: string; type?: string; q?: string; apres?: string; ok?: string; error?: string } }) {
  const supabase = createClient();
  const { from, to } = period(searchParams);
  const type = searchParams.type && ENTRY_LABELS[searchParams.type] ? searchParams.type : "";
  const q = (searchParams.q ?? "").slice(0, 80);
  const after = Math.max(Number(searchParams.apres) || 0, 0);
  const [ov, flows, journal, moves, top, credits] = await Promise.all([
    supabase.rpc("fin_overview"), supabase.rpc("fin_flows", { p_from: from, p_to: to }), supabase.rpc("fin_journal", { p_from: from, p_to: to, p_kind: type || null, p_query: q, p_after: after, p_limit: 51 }), supabase.rpc("fin_moves_list", { p_limit: 15 }), supabase.rpc("fin_top_wallets"), supabase.rpc("corp_credit_list"),
  ]);
  const o = (ov.data ?? [])[0] as Overview | undefined;
  const all = (journal.data ?? []) as Entry[];
  const entries = all.slice(0, 50);
  const good = o && Number(o.gap_fcfa) === 0 && Number(o.entries_gap_fcfa) === 0;
  const filter = { du: from, au: to, type, q };
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/finance" ok={searchParams.ok} error={searchParams.error ?? [ov, flows, journal, moves, top, credits].find((r) => r.error)?.error?.message} />
      <h1 className="text-2xl font-extrabold">Finance</h1>
      {o && (
        <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">Où est l&apos;argent, depuis le début</h2>
          <div className="grid gap-4 sm:grid-cols-2">
            <div><p className="font-semibold">Entrées</p>{([["Recharges des utilisateurs", o.recharged_fcfa], ["Retraits des utilisateurs", -Number(o.withdrawn_fcfa)], ["Versements de l'équipe", o.team_paid_fcfa], ["Avantages offerts (points, parrainage, codes)", o.advantages_fcfa], ["Achats d'entreprises avancés, à encaisser", o.credit_fcfa]] as [string, number][]).map(([l, v]) => <p key={l} className="flex justify-between gap-2 border-t py-1"><span>{l}</span><span className="tabular-nums">{fcfa(v)}</span></p>)}
              <p className="flex justify-between gap-2 border-t-2 border-navy py-1 font-bold"><span>Total</span><span className="tabular-nums">{fcfa(Number(o.recharged_fcfa) - Number(o.withdrawn_fcfa) + Number(o.team_paid_fcfa) + Number(o.advantages_fcfa) + Number(o.credit_fcfa))}</span></p></div>
            <div><p className="font-semibold">Où il se trouve</p>{([["Sur les Wallets (dû aux utilisateurs)", o.wallets_fcfa], ["Gardé, opérations en cours", o.held_fcfa], ["Marge de Transvia", o.margin_fcfa]] as [string, number][]).map(([l, v]) => <p key={l} className="flex justify-between gap-2 border-t py-1"><span>{l}</span><span className="tabular-nums">{fcfa(v)}</span></p>)}
              <p className="flex justify-between gap-2 border-t-2 border-navy py-1 font-bold"><span>Total</span><span className="tabular-nums">{fcfa(Number(o.wallets_fcfa) + Number(o.held_fcfa) + Number(o.margin_fcfa))}</span></p></div>
          </div>
          <p className={`rounded p-3 font-semibold ${good ? "bg-green-50 text-green-700" : "bg-red-50 text-red-700"}`}>{good ? "✓ Contrôle : les deux totaux sont égaux et chaque solde correspond au journal." : `⚠ Écart de ${fcfa(o.gap_fcfa)} entre les deux totaux, ${fcfa(o.entries_gap_fcfa)} entre les Wallets et le journal : à examiner avant toute autre opération.`}</p>
          <p>Résultat de Transvia : <b>{fcfa(o.result_fcfa)}</b> (marge moins versements de l&apos;équipe, avantages offerts et {fcfa(o.fees_fcfa)} de frais des opérateurs de paiement). La marge comprend {fcfa(o.insurance_fcfa)} de garantie colis, à garder de côté pour les indemnisations.</p>
          {Number(o.leaving_fcfa) > 0 && <p>Retraits pas encore partis : <b>{fcfa(o.leaving_fcfa)}</b>, déjà retirés des Wallets mais encore chez Transvia.</p>}
          <p><Link href="/admin/paiements" className="font-semibold underline">Voir les recharges et retraits</Link></p>
          {Number(o.cash_fcfa) > 0 && <p>Espèces encaissées par les compagnies au guichet, hors Transvia : <b>{fcfa(o.cash_fcfa)}</b>. Seule la commission passe par les Wallets.</p>}
          <div className="overflow-x-auto"><table className="w-full text-right tabular-nums"><thead className="text-xs text-navy/70"><tr><th scope="col" className="py-1 text-left">Service</th><th scope="col">Opérations en cours</th><th scope="col">Argent gardé</th><th scope="col">Marge</th></tr></thead>
            <tbody>{o.held.map((h) => <tr key={h.service} className="border-t"><th scope="row" className="py-1 text-left font-semibold">{SERVICE_LABELS[h.service]}</th><td>{num(h.orders)}</td><td>{fcfa(h.held)}</td><td>{fcfa(h.margin)}</td></tr>)}</tbody></table></div>
        </section>
      )}

      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">Budget de l&apos;équipe : {fcfa(o?.budget_fcfa)}</h2>
        <p className="text-navy/70">L&apos;Admin paie des utilisateurs (geste commercial, correction) dans la limite de ce budget.</p>
        <form action={fund} className="flex flex-wrap gap-2">
          <select name="sense" aria-label="Opération" className="rounded border px-2 py-2"><option value="dotation">Ajouter</option><option value="reprise">Retirer</option></select>
          <input name="amount" type="number" required min={1} max={100000000} aria-label="Montant en FCFA" placeholder="Montant FCFA" className="w-40 rounded border px-2 py-2" />
          <input name="reason" required minLength={3} maxLength={200} aria-label="Motif" placeholder="Motif" className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />
          <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">Confirmer</button>
        </form>
        <MoveList moves={(moves.data ?? []) as Move[]} />
      </section>

      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">Facturation des entreprises en fin de mois</h2>
        <p className="text-navy/70">Transvia avance les achats de l&apos;entreprise, puis lui envoie une facture le 1er du mois, à payer sous 15 jours. Une facture en retard bloque les avances.</p>
        {((credits.data ?? []) as Credit[]).length === 0 && <p className="text-navy/70">Aucune demande.</p>}
        {((credits.data ?? []) as Credit[]).map((c) => (
          <div key={c.company_id} className="space-y-2 border-t pt-3">
            <p><b>{c.name}</b>{c.rccm ? ` · RCCM ${c.rccm}` : ""} · {CREDIT_STATUS[c.status]}<br />{c.owner} · {c.email}<br />Demandé : <b>{fcfa(c.asked_fcfa)}</b> le {fmtDate(c.asked_at)}. Motif : {c.reason}<br />Plafond : {fcfa(c.limit_fcfa)} · dû aujourd&apos;hui : <b>{fcfa(c.used_fcfa)}</b>{Number(c.late_fcfa) > 0 && <b className="text-red-700"> · en retard : {fcfa(c.late_fcfa)}</b>} · achats sur 90 jours : {fcfa(c.spent_90)}{c.note ? <><br />Note : {c.note}</> : ""}</p>
            {c.mine ? <p className="text-navy/70">C&apos;est votre entreprise : une autre personne de la Finance doit décider.</p> : (
              <form action={setCredit} className="flex flex-wrap gap-2"><input type="hidden" name="company" value={c.company_id} />
                <input name="limit" type="number" min={1} max={50000000} defaultValue={Number(c.limit_fcfa) || Number(c.asked_fcfa)} aria-label={`Plafond pour ${c.name}`} className="w-40 rounded border px-2 py-2" />
                <input name="note" maxLength={300} aria-label="Message à l'entreprise" placeholder="Message (obligatoire pour refuser)" className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />
                <button name="answer" value="oui" className="rounded bg-green-700 px-3 py-2 font-bold text-white">{c.status === "actif" ? "Changer" : "Accorder"}</button><button name="answer" value="non" className="rounded border px-3 py-2 font-bold">{c.status === "actif" ? "Suspendre" : "Refuser"}</button></form>
            )}
          </div>
        ))}
      </section>

      <h2 className="text-xl font-extrabold">Journal des mouvements</h2>
      <PeriodForm path="/admin/finance" from={from} to={to} keep={{ type, q }}>
        <select name="type" aria-label="Type de mouvement" defaultValue={type} className="rounded border px-2 py-1"><option value="">Tous les mouvements</option>{Object.entries(ENTRY_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
        <input name="q" defaultValue={q} maxLength={80} aria-label="Rechercher" placeholder="Nom, e-mail ou référence" className="min-w-0 flex-1 basis-52 rounded border px-2 py-1" />
      </PeriodForm>
      <section className="rounded-xl bg-white p-4 text-sm shadow-sm">
        <div className="flex flex-wrap items-start justify-between gap-2">
          <ul>{((flows.data ?? []) as { kind: string; entries: number; amount_fcfa: number }[]).map((f) => <li key={f.kind}>{ENTRY_LABELS[f.kind] ?? f.kind} : <b className="tabular-nums">{fcfa(f.amount_fcfa)}</b> ({num(f.entries)})</li>)}</ul>
          <a href={`/admin/finance/export?${new URLSearchParams(filter)}`} className="rounded bg-navy px-3 py-1 font-bold text-white">Télécharger</a>
        </div>
        {entries.length === 0 && <p className="mt-2 text-navy/70">Aucun mouvement.</p>}
        <ul className="mt-2">{entries.map((e) => (
          <li key={e.id} className="flex flex-wrap justify-between gap-2 border-t py-2">
            <span className="min-w-0 break-words"><b>{e.who || e.email}</b> · {e.label}<span className="block text-navy/70">n° {e.id} · {fmtDate(e.created_at)}{e.author ? ` · par ${e.author}` : ""}</span></span>
            <span className="text-right tabular-nums"><b>{e.amount_fcfa > 0 ? "+" : ""}{fcfa(e.amount_fcfa)}</b><span className="block text-navy/70">solde {fcfa(e.balance_after)}</span></span>
          </li>))}</ul>
        <div className="mt-2 flex gap-3">{after > 0 && <Link href={`/admin/finance?${new URLSearchParams(filter)}`} className="font-semibold underline">Début</Link>}{all.length > 50 && <Link href={`/admin/finance?${new URLSearchParams({ ...filter, apres: String(entries[49].id) })}`} className="font-semibold underline">Page suivante</Link>}</div>
      </section>
      <section className="rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">Les 10 plus gros Wallets</h2>
        {((top.data ?? []) as { who: string; email: string; balance_fcfa: number }[]).map((w) => <p key={w.email} className="mt-1 flex flex-wrap justify-between gap-2 border-t pt-1"><span className="break-words">{w.who || w.email}</span><b className="tabular-nums">{fcfa(w.balance_fcfa)}</b></p>)}
      </section>
    </div>
  );
}
