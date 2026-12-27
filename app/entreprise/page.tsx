import type { Metadata } from "next";
import Link from "next/link";
import { CORP_ROLES, REQUEST_STATUS, type Account, type CorpRequest, type CorpTotal, type Member } from "@/lib/corp";
import { monthRange } from "@/lib/csv";
import { SERVICE_LABELS, sum } from "@/lib/pilotage";
import { dayPlus, fcfa, fmtDate } from "@/lib/roles";
import PinField from "@/components/PinField";
import { createClient } from "@/lib/supabase/server";
import { answerCompany, askFret, cancelRequest, decide, inviteMember, removeMember, saveCompany, saveRules, setCap, setRole, confirmApproval } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Compte entreprise — Transvia Africa" };
const card = "rounded-xl bg-white p-4 text-sm shadow-sm", dark = "rounded bg-navy px-3 py-2 font-bold text-white", light = "rounded border px-3 py-2 font-bold";

function Totals({ title, rows, by }: { title: string; rows: CorpTotal[]; by: (r: CorpTotal) => string }) {
  const groups = [...new Set(rows.map(by))].map((k) => ({ k, g: rows.filter((r) => by(r) === k) })).sort((a, b) => sum(b.g, (r) => r.cost_fcfa) - sum(a.g, (r) => r.cost_fcfa));
  return <div><h3 className="font-semibold">{title}</h3>{groups.map(({ k, g }) => <p key={k} className="flex justify-between gap-3 border-t py-1"><span>{k} · {sum(g, (r) => r.orders)} achat(s)</span><b className="tabular-nums">{fcfa(sum(g, (r) => r.cost_fcfa))}</b></p>)}</div>;
}

export default async function CompanyPage({ searchParams }: { searchParams: { c?: string; mois?: string; ok?: string; error?: string } }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const month = monthRange(searchParams.mois ?? "") ? searchParams.mois! : dayPlus(0).slice(0, 7);
  const range = monthRange(month)!;
  const [accountRows, requestRows] = await Promise.all([supabase.rpc("corp_accounts"), supabase.rpc("corp_requests_list")]);
  const accounts = (accountRows.data ?? []) as Account[];
  const requests = (requestRows.data ?? []) as CorpRequest[];
  const active = accounts.filter((a) => a.status === "actif");
  const mine = active.find((a) => a.my_role === "proprietaire");
  const shown = active.find((a) => a.id === searchParams.c) ?? active[0];
  const boss = shown && shown.my_role !== "collaborateur";
  const [people, totals] = await Promise.all([
    mine ? supabase.rpc("corp_people").then((r) => (r.data ?? []) as Member[]) : ([] as Member[]),
    shown ? supabase.rpc("corp_totals", { p_company: shown.id, p_from: range.from, p_to: range.to }).then((r) => (r.data ?? []) as CorpTotal[]) : ([] as CorpTotal[]),
  ]);
  const todo = requests.filter((r) => r.can_decide), others = requests.filter((r) => !r.can_decide);
  const fretAsk = active.filter((a) => a.my_role !== "proprietaire" && a.threshold_fcfa !== null && a.services.includes("fret"));
  const loadError = accountRows.error ?? requestRows.error;
  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">Compte entreprise</h1>
      <p className="text-sm text-navy/70">Vos collaborateurs voyagent et expédient au compte de l&apos;entreprise, dans les limites que vous fixez. Tout est payé par le Wallet du propriétaire, et tout remboursement y revient.</p>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {(searchParams.error || loadError) && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error ?? "Certaines informations n'ont pas pu être chargées : rechargez la page."}</p>}

      {accounts.filter((a) => a.my_role !== "proprietaire").map((a) => (
        <div key={a.id} className={`${card} flex flex-wrap items-center justify-between gap-2`}>
          {a.status === "invite" ? (
            <><p><b>{a.name}</b> vous invite, jusqu&apos;à {fcfa(a.cap_fcfa)} par mois. L&apos;entreprise verra les trajets et les envois qu&apos;elle paie pour vous.</p>
              <form action={answerCompany} className="flex gap-2"><input type="hidden" name="company" value={a.id} /><button name="answer" value="oui" className="rounded bg-green-600 px-3 py-2 font-bold text-white">Accepter</button><button name="answer" value="non" className={light}>Refuser</button></form></>
          ) : (
            <><p><b>{a.name}</b> · {CORP_ROLES[a.my_role]} · ce mois-ci : {fcfa(a.spent_fcfa)} sur {fcfa(a.cap_fcfa)}<br />Au moment de réserver, choisissez cette entreprise dans « Payé par ». Services : {a.services.map((s) => SERVICE_LABELS[s]).join(", ") || "aucun"}.</p>
              <form action={removeMember}><input type="hidden" name="company" value={a.id} /><input type="hidden" name="profile" value={user!.id} /><button className="font-semibold underline" type="submit">Quitter</button></form></>
          )}
        </div>
      ))}

      {todo.length > 0 && (
        <section className={`${card} space-y-2`}>
          <h2 className="text-base font-bold">Accords à donner ({todo.length})</h2>
          {todo.map((r) => (
            <div key={r.id} className="space-y-2 border-t pt-2">
              <p><b>{r.who}</b> · {r.label} · <b>{fcfa(r.amount_fcfa)}</b>{r.reason ? <><br />Motif : {r.reason}</> : ""}<br /><span className="text-navy/60">{r.company}, demandé le {fmtDate(r.created_at)}</span></p>
              <form action={decide} className="flex flex-wrap gap-2"><input type="hidden" name="request" value={r.id} /><input name="note" maxLength={200} aria-label="Message ou motif du refus" placeholder="Message (obligatoire pour refuser)" className="min-w-0 flex-1 rounded border px-2 py-2" />
                <button name="answer" value="oui" className="rounded bg-green-600 px-3 py-2 font-bold text-white">Accorder</button><button name="answer" value="non" className={light}>Refuser</button></form>
            </div>
          ))}
        </section>
      )}

      {shown && (
        <section className={`${card} space-y-3`}>
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h2 className="text-base font-bold">{boss ? "Dépenses" : "Mes dépenses"} — {shown.name}</h2>
            <form className="flex flex-wrap items-center gap-2">
              {active.length > 1 ? <select name="c" aria-label="Entreprise" defaultValue={shown.id} className="rounded border px-2 py-1">{active.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}</select> : null}
              <input name="mois" type="month" required aria-label="Mois" defaultValue={month} pattern="20[0-9]{2}-[0-9]{2}" className="rounded border px-2 py-1" /><button className="rounded border px-3 py-1 font-bold" type="submit">Voir</button>
            </form>
          </div>
          <p>Total du mois, remboursements déduits : <b className="text-lg">{fcfa(sum(totals, (r) => r.cost_fcfa))}</b></p>
          {boss && <p>Mois en cours : {fcfa(shown.total_fcfa)}{shown.budget_fcfa === null ? ", sans budget global" : ` sur un budget de ${fcfa(shown.budget_fcfa)}`}{shown.balance_fcfa === null ? "" : ` · solde du Wallet : ${fcfa(shown.balance_fcfa)}`}</p>}
          {totals.length > 0 && <div className="grid gap-4 sm:grid-cols-2"><Totals title="Par service" rows={totals} by={(r) => SERVICE_LABELS[r.service] ?? r.service} />{boss && <Totals title="Par personne" rows={totals} by={(r) => r.who} />}</div>}
          <div className="flex flex-wrap gap-2"><Link href={`/entreprise/releve?c=${shown.id}&mois=${month}`} className={dark}>Relevé à imprimer</Link><a href={`/entreprise/export?c=${shown.id}&mois=${month}`} className={light}>Télécharger pour Excel</a></div>
        </section>
      )}

      {fretAsk.length > 0 && (
        <details className={card}>
          <summary className="cursor-pointer font-bold">Demander un accord pour du Fret</summary>
          <form action={askFret} className="mt-3 flex flex-wrap gap-2">
            <select name="company" aria-label="Entreprise" className="rounded border px-2 py-2">{fretAsk.map((a) => <option key={a.id} value={a.id}>{a.name} (au-dessus de {fcfa(a.threshold_fcfa)})</option>)}</select>
            <input name="amount" type="number" required min={1000} max={100000000} aria-label="Montant maximum en FCFA" placeholder="Montant maximum FCFA" className="w-52 rounded border px-2 py-2" />
            <input name="reason" required minLength={3} maxLength={200} aria-label="Marchandise et trajet" placeholder="Marchandise et trajet" className="min-w-0 flex-1 rounded border px-2 py-2" />
            <button className={dark} type="submit">Demander</button>
          </form>
          <p className="mt-2 text-xs text-navy/60">Une fois l&apos;accord donné, vous avez 48 h pour publier l&apos;expédition ou choisir une offre depuis la page Fret.</p>
        </details>
      )}

      {others.length > 0 && (
        <section className={`${card} space-y-2`}>
          <h2 className="text-base font-bold">Demandes d&apos;accord</h2>
          {others.map((r) => (
            <div key={r.id} className="flex flex-wrap items-center justify-between gap-2 border-t pt-2">
              <p>{r.mine ? "" : `${r.who} · `}{r.label} · <b>{fcfa(r.amount_fcfa)}</b> · {REQUEST_STATUS[r.status]}{r.note ? ` : ${r.note}` : ""}<br /><span className="text-navy/60">{r.company}, {fmtDate(r.created_at)}</span></p>
              {r.mine && ["attente", "accordee"].includes(r.status) && (
                <div className="flex flex-wrap gap-2">
                  {r.usable && <form action={confirmApproval} className="flex flex-wrap items-center gap-2"><input type="hidden" name="request" value={r.id} /><PinField /><button className="rounded bg-amber px-3 py-2 font-bold text-navy" type="submit">Confirmer et réserver</button></form>}
                  {r.service === "fret" && r.status === "accordee" && <Link href="/fret" className="rounded bg-amber px-3 py-2 font-bold text-navy">Expédier</Link>}
                  <form action={cancelRequest}><input type="hidden" name="request" value={r.id} /><button className={light} type="submit">Annuler</button></form>
                </div>
              )}
            </div>
          ))}
        </section>
      )}

      <form action={saveCompany} className={`${card} space-y-2`}>
        <h2 className="text-base font-bold">{mine ? "Mon entreprise" : "Créer mon entreprise"}</h2>
        {!mine && <p>Vous en serez le propriétaire : les achats de vos collaborateurs seront payés par votre Wallet.</p>}
        <div className="flex flex-wrap gap-2">
          <input name="name" required minLength={2} maxLength={80} defaultValue={mine?.name ?? ""} aria-label="Nom de l'entreprise" placeholder="Nom de l'entreprise" className="min-w-0 flex-1 rounded border px-3 py-2" />
          <input name="rccm" maxLength={40} defaultValue={mine?.rccm ?? ""} aria-label="Numéro RCCM" placeholder="Numéro RCCM (facultatif)" className="rounded border px-3 py-2" />
          <button className={dark} type="submit">Enregistrer</button>
        </div>
      </form>

      {mine && (
        <>
          <form action={saveRules} className={`${card} space-y-3`}>
            <h2 className="text-base font-bold">Règles de dépense des collaborateurs</h2>
            <div className="grid gap-3 sm:grid-cols-2">
              <label className="font-semibold">Budget de l&apos;entreprise par mois (FCFA)<input name="budget" type="number" min={0} max={10000000000} defaultValue={mine.budget_fcfa ?? ""} placeholder="Vide : pas de limite" className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
              <label className="font-semibold">Accord obligatoire au-dessus de (FCFA)<input name="threshold" type="number" min={0} max={1000000000} defaultValue={mine.threshold_fcfa ?? ""} placeholder="Vide : jamais" className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
            </div>
            <fieldset><legend className="font-semibold">Services pris en charge</legend><div className="mt-1 flex flex-wrap gap-x-4 gap-y-2">{Object.entries(SERVICE_LABELS).map(([k, l]) => <label key={k}><input type="checkbox" name="service" value={k} defaultChecked={mine.services.includes(k)} className="mr-1" />{l}</label>)}</div></fieldset>
            <button className={dark} type="submit">Enregistrer les règles</button>
            <p className="text-xs text-navy/60">Ces règles ne vous limitent pas vous-même. Pour la location, la caution bloquée compte dans les dépenses jusqu&apos;à son retour.</p>
          </form>
          <section className={`${card} space-y-2`}>
            <h2 className="text-base font-bold">Collaborateurs ({people.length})</h2>
            <p className="text-navy/70">Un responsable donne les accords et voit toutes les dépenses. Il ne change ni les règles ni l&apos;équipe.</p>
            {people.map((p) => (
              <div key={p.profile_id} className="space-y-1 border-t pt-2">
                <p><b>{p.full_name}</b> · {p.email}{p.status === "invite" ? " · invitation envoyée" : ` · ${fcfa(p.spent_fcfa)} ce mois-ci`}</p>
                <div className="flex flex-wrap items-center gap-3">
                  <form action={setCap} className="flex flex-wrap items-center gap-2"><input type="hidden" name="profile" value={p.profile_id} /><label>Plafond par mois <input name="cap" type="number" required min={0} max={1000000000} defaultValue={p.cap_fcfa} className="w-32 rounded border px-2 py-1" /></label><button className="rounded border px-3 py-1 font-bold" type="submit">Changer</button></form>
                  <form action={setRole} className="flex flex-wrap items-center gap-2"><input type="hidden" name="profile" value={p.profile_id} /><select name="role" aria-label={`Fonction de ${p.full_name}`} defaultValue={p.role} className="rounded border px-2 py-1"><option value="collaborateur">Collaborateur</option><option value="responsable">Responsable</option></select><button className="rounded border px-3 py-1 font-bold" type="submit">Changer</button></form>
                  <form action={removeMember}><input type="hidden" name="company" value={mine.id} /><input type="hidden" name="profile" value={p.profile_id} /><button className="font-semibold underline" type="submit">Retirer</button></form>
                </div>
              </div>
            ))}
            <form action={inviteMember} className="flex flex-wrap items-center gap-2 border-t pt-3">
              <input name="email" type="email" required aria-label="E-mail du collaborateur" placeholder="E-mail Transvia du collaborateur" className="min-w-0 flex-1 rounded border px-2 py-2" />
              <input name="cap" type="number" required min={0} max={1000000000} aria-label="Plafond mensuel en FCFA" placeholder="Plafond mensuel FCFA" className="w-48 rounded border px-2 py-2" />
              <button className="rounded bg-amber px-3 py-2 font-bold text-navy" type="submit">Inviter</button>
            </form>
          </section>
        </>
      )}
    </div>
  );
}
