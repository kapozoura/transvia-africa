import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import { CORP_ROLES, REQUEST_STATUS, type Account, type CorpRequest, type CorpTotal, type Member } from "@/lib/corp";
import { monthRange } from "@/lib/csv";
import { SERVICE_LABELS, sum } from "@/lib/pilotage";
import { dayPlus } from "@/lib/roles";
import PinField from "@/components/PinField";
import { createClient } from "@/lib/supabase/server";
import { answerCompany, askCredit, askFret, cancelRequest, decide, inviteMember, removeMember, saveCompany, saveRules, setCap, setRole, confirmApproval } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Compte entreprise — Transvia Africa" };
type Credit = { status: string; asked: number; limit: number; left: number; note: string | null; open: number; invoices: { id: string; number: string; month: string; due_on: string; paid_at: string | null; late: boolean; amount: number }[] };
const card = "rounded-xl bg-white p-4 text-sm shadow-sm", dark = "rounded bg-navy px-3 py-2 font-bold text-white", light = "rounded border px-3 py-2 font-bold";

function Totals({ title, rows, by }: { title: string; rows: CorpTotal[]; by: (r: CorpTotal) => string }) {
  const { tr, fcfa } = getTr();
  const groups = [...new Set(rows.map(by))].map((k) => ({ k, g: rows.filter((r) => by(r) === k) })).sort((a, b) => sum(b.g, (r) => r.cost_fcfa) - sum(a.g, (r) => r.cost_fcfa));
  return <div><h3 className="font-semibold">{title}</h3>{groups.map(({ k, g }) => <p key={k} className="flex justify-between gap-3 border-t py-1"><span>{k} · {sum(g, (r) => r.orders)} {tr("achat(s)", "purchase(s)")}</span><b className="tabular-nums">{fcfa(sum(g, (r) => r.cost_fcfa))}</b></p>)}</div>;
}

export default async function CompanyPage({ searchParams }: { searchParams: { c?: string; mois?: string; ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fmtDay, fcfa } = getTr();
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
  const credit = boss ? ((await supabase.rpc("corp_credit_state", { p_company: shown.id })).data as Credit | null) : null;
  const late = credit?.invoices.some((i) => i.late);
  const todo = requests.filter((r) => r.can_decide), others = requests.filter((r) => !r.can_decide);
  const fretAsk = active.filter((a) => a.my_role !== "proprietaire" && a.threshold_fcfa !== null && a.services.includes("fret"));
  const loadError = accountRows.error ?? requestRows.error;
  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">{tr("Compte entreprise", "Company account")}</h1>
      <p className="text-sm text-navy/70">{tr("Vos collaborateurs voyagent et expédient au compte de l'entreprise, dans les limites que vous fixez. Tout est payé par le Wallet du propriétaire, et tout remboursement y revient.", "Your staff travel and ship on the company's account, within the limits you set. Everything is paid from the owner's Wallet, and every refund goes back to it.")}</p>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {(searchParams.error || loadError) && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error ? tx(searchParams.error) : tr("Certaines informations n'ont pas pu être chargées : rechargez la page.", "Some information could not be loaded: reload the page.")}</p>}

      {accounts.filter((a) => a.my_role !== "proprietaire").map((a) => (
        <div key={a.id} className={`${card} flex flex-wrap items-center justify-between gap-2`}>
          {a.status === "invite" ? (
            <><p><b>{a.name}</b> {tr("vous invite, jusqu'à", "invites you, up to")} {fcfa(a.cap_fcfa)} {tr("par mois. L'entreprise verra les trajets et les envois qu'elle paie pour vous.", "per month. The company will see the trips and shipments it pays for you.")}</p>
              <form action={answerCompany} className="flex gap-2"><input type="hidden" name="company" value={a.id} /><button name="answer" value="oui" className="rounded bg-green-700 px-3 py-2 font-bold text-white">{tr("Accepter", "Accept")}</button><button name="answer" value="non" className={light}>{tr("Refuser", "Decline")}</button></form></>
          ) : (
            <><p><b>{a.name}</b> · {tx(CORP_ROLES[a.my_role])} {tr("· ce mois-ci :", "· this month:")} {fcfa(a.spent_fcfa)} {tr("sur", "out of")} {fcfa(a.cap_fcfa)}<br />{tr("Au moment de réserver, choisissez cette entreprise dans « Payé par ». Services :", "When booking, choose this company under “Paid by”. Services:")} {a.services.map((s) => tx(SERVICE_LABELS[s])).join(", ") || "aucun"}.</p>
              <form action={removeMember}><input type="hidden" name="company" value={a.id} /><input type="hidden" name="profile" value={user!.id} /><button className="font-semibold underline" type="submit">{tr("Quitter", "Leave")}</button></form></>
          )}
        </div>
      ))}

      {todo.length > 0 && (
        <section className={`${card} space-y-2`}>
          <h2 className="text-base font-bold">{tr("Accords à donner (", "Approvals to give (")}{todo.length})</h2>
          {todo.map((r) => (
            <div key={r.id} className="space-y-2 border-t pt-2">
              <p><b>{r.who}</b> · {r.label} · <b>{fcfa(r.amount_fcfa)}</b>{r.reason ? <><br />{tr("Motif :", "Reason:")} {r.reason}</> : ""}<br /><span className="text-navy/70">{r.company}{tr(", demandé le", ", requested on")} {fmtDate(r.created_at)}</span></p>
              <form action={decide} className="flex flex-wrap gap-2"><input type="hidden" name="request" value={r.id} /><input name="note" maxLength={200} aria-label={tr("Message ou motif du refus", "Message or reason for declining")} placeholder={tr("Message (obligatoire pour refuser)", "Message (required to decline)")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />
                <button name="answer" value="oui" className="rounded bg-green-700 px-3 py-2 font-bold text-white">{tr("Accorder", "Approve")}</button><button name="answer" value="non" className={light}>{tr("Refuser", "Decline")}</button></form>
            </div>
          ))}
        </section>
      )}

      {shown && (
        <section className={`${card} space-y-3`}>
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h2 className="text-base font-bold">{boss ? tr("Dépenses", "Spending") : tr("Mes dépenses", "My spending")} — {shown.name}</h2>
            <form className="flex flex-wrap items-center gap-2">
              {active.length > 1 ? <select name="c" aria-label={tr("Entreprise", "Company")} defaultValue={shown.id} className="rounded border px-2 py-1">{active.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}</select> : null}
              <input name="mois" type="month" required aria-label={tr("Mois", "Month")} defaultValue={month} pattern="20[0-9]{2}-[0-9]{2}" className="rounded border px-2 py-1" /><button className="rounded border px-3 py-1 font-bold" type="submit">{tr("Voir", "View")}</button>
            </form>
          </div>
          <p>{tr("Total du mois, remboursements déduits :", "Total for the month, refunds deducted:")} <b className="text-lg">{fcfa(sum(totals, (r) => r.cost_fcfa))}</b></p>
          {boss && <p>{tr("Mois en cours :", "Current month:")} {fcfa(shown.total_fcfa)}{shown.budget_fcfa === null ? tr(", sans budget global", ", with no overall budget") : ` ${tr("sur un budget de", "out of a budget of")} ${fcfa(shown.budget_fcfa)}`}{shown.balance_fcfa === null ? "" : ` ${tr("· solde du Wallet :", "· Wallet balance:")} ${fcfa(shown.balance_fcfa)}`}</p>}
          {totals.length > 0 && <div className="grid gap-4 sm:grid-cols-2"><Totals title={tr("Par service", "By service")} rows={totals} by={(r) => tx(SERVICE_LABELS[r.service]) ?? r.service} />{boss && <Totals title={tr("Par personne", "By person")} rows={totals} by={(r) => r.who} />}</div>}
          <div className="flex flex-wrap gap-2"><Link href={`/entreprise/releve?c=${shown.id}&mois=${month}`} className={dark}>{tr("Relevé à imprimer", "Statement to print")}</Link><a href={`/entreprise/export?c=${shown.id}&mois=${month}`} className={light}>{tr("Télécharger pour Excel", "Download for Excel")}</a></div>
        </section>
      )}

      {shown && boss && (credit || shown.id === mine?.id) && (
        <section className={`${card} space-y-3`}>
          <h2 className="text-base font-bold">{tr("Payer en fin de mois", "Pay at the end of the month")}</h2>
          {credit?.status === "actif" ? (
            <>
              <p>{tr("Les achats de l'entreprise vont sur une facture mensuelle, à payer sous 15 jours.", "The company's purchases go on a monthly invoice, payable within 15 days.")} {tr("Reste disponible :", "Still available:")} <b>{fcfa(credit.left)}</b> {tr("sur", "out of")} {fcfa(credit.limit)}. {tr("À facturer :", "To be invoiced:")} <b>{fcfa(credit.open)}</b>.</p>
              {late && <p role="alert" className="rounded bg-red-50 p-3 font-semibold text-red-700">{tr("Une facture est en retard : les achats sont payés par le Wallet jusqu'à son paiement.", "An invoice is overdue: purchases are paid from the Wallet until it is paid.")}</p>}
              <p className="text-xs text-navy/70">{tr("Quand le plafond est atteint, l'achat est payé par le Wallet du propriétaire. Le Fret reste toujours payé par le Wallet.", "When the limit is reached, the purchase is paid from the owner's Wallet. Freight is always paid from the Wallet.")}</p>
            </>
          ) : <p>{credit?.status === "demande" ? `${tr("Demande à l'étude :", "Request under review:")} ${fcfa(credit.asked)}.` : credit ? `${credit.status === "refuse" ? tr("Demande refusée.", "Request declined.") : tr("Facturation suspendue.", "Invoicing suspended.")}${credit.note ? ` ${credit.note}` : ""}` : tr("Au lieu de recharger le Wallet avant chaque achat, recevez une seule facture par mois. Transvia fixe un plafond après étude.", "Instead of topping up the Wallet before each purchase, get a single invoice per month. Transvia sets a limit after review.")}</p>}
          {credit?.invoices.map((i) => <p key={i.id} className="flex flex-wrap justify-between gap-2 border-t pt-2"><Link href={`/entreprise/facture/${i.id}`} className="font-bold underline">{i.number}</Link><span className={i.late ? "font-bold text-red-700" : ""}>{fcfa(i.amount)} · {i.paid_at ? tr("payée", "paid") : i.late ? tr("en retard", "overdue") : `${tr("à payer au plus tard le", "to be paid by")} ${fmtDay(i.due_on)}`}</span></p>)}
          {shown.id === mine?.id && credit?.status !== "demande" && (
            <details open={!credit}><summary className="cursor-pointer font-semibold">{credit?.status === "actif" ? tr("Demander un autre plafond", "Request another limit") : tr("Faire une demande", "Make a request")}</summary>
              <form action={askCredit} className="mt-2 flex flex-wrap gap-2"><input name="amount" type="number" required min={10000} max={50000000} aria-label={tr("Plafond souhaité en FCFA", "Limit wanted in FCFA")} placeholder={tr("Plafond souhaité FCFA", "Limit wanted FCFA")} className="w-52 rounded border px-2 py-2" /><input name="reason" required minLength={5} maxLength={300} aria-label={tr("Votre besoin", "Your need")} placeholder={tr("Votre besoin : qui voyage, combien de fois", "Your need: who travels, how often")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" /><button className={dark} type="submit">{tr("Demander", "Request")}</button></form></details>
          )}
        </section>
      )}

      {fretAsk.length > 0 && (
        <details className={card}>
          <summary className="cursor-pointer font-bold">{tr("Demander un accord pour du Fret", "Request approval for Freight")}</summary>
          <form action={askFret} className="mt-3 flex flex-wrap gap-2">
            <select name="company" aria-label={tr("Entreprise", "Company")} className="rounded border px-2 py-2">{fretAsk.map((a) => <option key={a.id} value={a.id}>{a.name} {tr("(au-dessus de", "(above")} {fcfa(a.threshold_fcfa)})</option>)}</select>
            <input name="amount" type="number" required min={1000} max={100000000} aria-label={tr("Montant maximum en FCFA", "Maximum amount in FCFA")} placeholder={tr("Montant maximum FCFA", "Maximum amount FCFA")} className="w-52 rounded border px-2 py-2" />
            <input name="reason" required minLength={3} maxLength={200} aria-label={tr("Marchandise et trajet", "Goods and route")} placeholder={tr("Marchandise et trajet", "Goods and route")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />
            <button className={dark} type="submit">{tr("Demander", "Request")}</button>
          </form>
          <p className="mt-2 text-xs text-navy/70">{tr("Une fois l'accord donné, vous avez 48 h pour publier l'expédition ou choisir une offre depuis la page Fret.", "Once approved, you have 48 h to publish the shipment or choose an offer from the Freight page.")}</p>
        </details>
      )}

      {others.length > 0 && (
        <section className={`${card} space-y-2`}>
          <h2 className="text-base font-bold">{tr("Demandes d'accord", "Approval requests")}</h2>
          {others.map((r) => (
            <div key={r.id} className="flex flex-wrap items-center justify-between gap-2 border-t pt-2">
              <p>{r.mine ? "" : `${r.who} · `}{r.label} · <b>{fcfa(r.amount_fcfa)}</b> · {tx(REQUEST_STATUS[r.status])}{r.note ? ` : ${r.note}` : ""}<br /><span className="text-navy/70">{r.company}, {fmtDate(r.created_at)}</span></p>
              {r.mine && ["attente", "accordee"].includes(r.status) && (
                <div className="flex flex-wrap gap-2">
                  {r.usable && <form action={confirmApproval} className="flex flex-wrap items-center gap-2"><input type="hidden" name="request" value={r.id} /><PinField /><button className="rounded bg-amber px-3 py-2 font-bold text-navy" type="submit">{tr("Confirmer et réserver", "Confirm and book")}</button></form>}
                  {r.service === "fret" && r.status === "accordee" && <Link href="/fret" className="rounded bg-amber px-3 py-2 font-bold text-navy">{tr("Expédier", "Ship")}</Link>}
                  <form action={cancelRequest}><input type="hidden" name="request" value={r.id} /><button className={light} type="submit">{tr("Annuler", "Cancel")}</button></form>
                </div>
              )}
            </div>
          ))}
        </section>
      )}

      <form action={saveCompany} className={`${card} space-y-2`}>
        <h2 className="text-base font-bold">{mine ? tr("Mon entreprise", "My company") : tr("Créer mon entreprise", "Create my company")}</h2>
        {!mine && <p>{tr("Vous en serez le propriétaire : les achats de vos collaborateurs seront payés par votre Wallet.", "You will be its owner: your staff's purchases will be paid from your Wallet.")}</p>}
        <div className="flex flex-wrap gap-2">
          <input name="name" required minLength={2} maxLength={80} defaultValue={mine?.name ?? ""} aria-label={tr("Nom de l'entreprise", "Company name")} placeholder={tr("Nom de l'entreprise", "Company name")} className="min-w-[12rem] flex-1 rounded border px-3 py-2" />
          <input name="rccm" maxLength={40} defaultValue={mine?.rccm ?? ""} aria-label={tr("Numéro RCCM", "RCCM number")} placeholder={tr("Numéro RCCM (facultatif)", "RCCM number (optional)")} className="rounded border px-3 py-2" />
          <button className={dark} type="submit">{tr("Enregistrer", "Save")}</button>
        </div>
      </form>

      {mine && (
        <>
          <form action={saveRules} className={`${card} space-y-3`}>
            <h2 className="text-base font-bold">{tr("Règles de dépense des collaborateurs", "Staff spending rules")}</h2>
            <div className="grid gap-3 sm:grid-cols-2">
              <label className="font-semibold">{tr("Budget de l'entreprise par mois (FCFA)", "Company budget per month (FCFA)")}<input name="budget" type="number" min={0} max={10000000000} defaultValue={mine.budget_fcfa ?? ""} placeholder={tr("Vide : pas de limite", "Empty: no limit")} className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
              <label className="font-semibold">{tr("Accord obligatoire au-dessus de (FCFA)", "Approval required above (FCFA)")}<input name="threshold" type="number" min={0} max={1000000000} defaultValue={mine.threshold_fcfa ?? ""} placeholder={tr("Vide : jamais", "Empty: never")} className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
            </div>
            <fieldset><legend className="font-semibold">{tr("Services pris en charge", "Services covered")}</legend><div className="mt-1 flex flex-wrap gap-x-4 gap-y-2">{Object.entries(SERVICE_LABELS).map(([k, l]) => <label key={k}><input type="checkbox" name="service" value={k} defaultChecked={mine.services.includes(k)} className="me-1" />{tx(l)}</label>)}</div></fieldset>
            <button className={dark} type="submit">{tr("Enregistrer les règles", "Save the rules")}</button>
            <p className="text-xs text-navy/70">{tr("Ces règles ne vous limitent pas vous-même. Pour la location, la caution bloquée compte dans les dépenses jusqu'à son retour.", "These rules do not limit you. For rentals, the deposit held counts as spending until it is returned.")}</p>
          </form>
          <section className={`${card} space-y-2`}>
            <h2 className="text-base font-bold">{tr("Collaborateurs (", "Staff (")}{people.length})</h2>
            <p className="text-navy/70">{tr("Un responsable donne les accords et voit toutes les dépenses. Il ne change ni les règles ni l'équipe.", "A supervisor gives approvals and sees all spending. They cannot change the rules or the team.")}</p>
            {people.map((p) => (
              <div key={p.profile_id} className="space-y-1 border-t pt-2">
                <p><b>{p.full_name}</b> · {p.email}{p.status === "invite" ? tr(" · invitation envoyée", " · invitation sent") : ` · ${fcfa(p.spent_fcfa)} ${tr("ce mois-ci", "this month")}`}</p>
                <div className="flex flex-wrap items-center gap-3">
                  <form action={setCap} className="flex flex-wrap items-center gap-2"><input type="hidden" name="profile" value={p.profile_id} /><label>{tr("Plafond par mois", "Limit per month")} <input name="cap" type="number" required min={0} max={1000000000} defaultValue={p.cap_fcfa} className="w-32 rounded border px-2 py-1" /></label><button className="rounded border px-3 py-1 font-bold" type="submit">{tr("Changer", "Change")}</button></form>
                  <form action={setRole} className="flex flex-wrap items-center gap-2"><input type="hidden" name="profile" value={p.profile_id} /><select name="role" aria-label={`${tr("Fonction de", "Role of")} ${p.full_name}`} defaultValue={p.role} className="rounded border px-2 py-1"><option value="collaborateur">{tr("Collaborateur", "Staff member")}</option><option value="responsable">{tr("Responsable", "Supervisor")}</option></select><button className="rounded border px-3 py-1 font-bold" type="submit">{tr("Changer", "Change")}</button></form>
                  <form action={removeMember}><input type="hidden" name="company" value={mine.id} /><input type="hidden" name="profile" value={p.profile_id} /><button className="font-semibold underline" type="submit">{tr("Retirer", "Remove")}</button></form>
                </div>
              </div>
            ))}
            <form action={inviteMember} className="flex flex-wrap items-center gap-2 border-t pt-3">
              <input name="email" type="email" required aria-label={tr("E-mail du collaborateur", "Staff member's e-mail")} placeholder={tr("E-mail Transvia du collaborateur", "Staff member's Transvia e-mail")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />
              <input name="cap" type="number" required min={0} max={1000000000} aria-label={tr("Plafond mensuel en FCFA", "Monthly limit in FCFA")} placeholder={tr("Plafond mensuel FCFA", "Monthly limit FCFA")} className="w-48 rounded border px-2 py-2" />
              <button className="rounded bg-amber px-3 py-2 font-bold text-navy" type="submit">{tr("Inviter", "Invite")}</button>
            </form>
          </section>
        </>
      )}
    </div>
  );
}
