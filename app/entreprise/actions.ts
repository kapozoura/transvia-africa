"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { fcfa } from "@/lib/roles";
import { unlockPin } from "@/lib/pin";
import { createClient } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
const num = (f: FormData, k: string) => (str(f, k) === "" ? null : Math.round(Number(str(f, k).replace(/\s/g, ""))));

async function call(fn: string, args: Record<string, unknown>, ok: string | ((data: unknown) => string)) {
  const { data, error } = await createClient().rpc(fn, args);
  revalidatePath("/entreprise", "layout");
  redirect(`/entreprise?${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : typeof ok === "string" ? ok : ok(data))}`);
}
export async function saveCompany(f: FormData) { await call("fret_company_save", { p_name: str(f, "name"), p_rccm: str(f, "rccm") }, "Entreprise enregistrée."); }
export async function saveRules(f: FormData) { await call("corp_rules", { p_budget: num(f, "budget"), p_threshold: num(f, "threshold"), p_services: f.getAll("service").map(String) }, "Règles enregistrées."); }
export async function inviteMember(f: FormData) { await call("fret_company_invite", { p_email: str(f, "email"), p_cap: num(f, "cap") }, "Invitation envoyée."); }
export async function answerCompany(f: FormData) { const y = str(f, "answer") === "oui"; await call("fret_company_answer", { p_company: str(f, "company"), p_accept: y }, y ? "C'est fait : choisissez l'entreprise dans « Payé par » au moment de réserver." : "Invitation refusée."); }
export async function setCap(f: FormData) { await call("fret_company_cap", { p_profile: str(f, "profile"), p_cap: num(f, "cap") }, "Plafond enregistré."); }
export async function setRole(f: FormData) { await call("corp_member_role", { p_profile: str(f, "profile"), p_role: str(f, "role") }, "Fonction enregistrée."); }
export async function removeMember(f: FormData) { await call("fret_company_remove", { p_company: str(f, "company"), p_profile: str(f, "profile") }, "C'est fait. Ce qui est déjà réservé continue."); }
export async function askFret(f: FormData) { await call("corp_ask_fret", { p_company: str(f, "company"), p_amount: num(f, "amount"), p_reason: str(f, "reason") }, "Demande envoyée. Vous serez prévenu de la réponse."); }
export async function decide(f: FormData) { const y = str(f, "answer") === "oui"; await call("corp_decide", { p_request: str(f, "request"), p_accept: y, p_note: str(f, "note") || null }, y ? "Accord donné : la personne a 48 h pour confirmer." : "Demande refusée."); }
export async function confirmApproval(f: FormData) {
  const wrong = await unlockPin(f);
  if (wrong) redirect(`/entreprise?error=${encodeURIComponent(wrong)}`);
  await call("corp_use", { p_request: str(f, "request") }, (d) => { const r = d as { label: string; amount: number }; return `C'est réservé : ${r.label}, ${fcfa(r.amount)} payés par votre entreprise.`; });
}
export async function askCredit(f: FormData) { await call("corp_credit_ask", { p_amount: num(f, "amount"), p_reason: str(f, "reason") }, "Demande envoyée. Vous serez prévenu de la réponse."); }
export async function payInvoice(f: FormData) {
  const path = `/entreprise/facture/${encodeURIComponent(str(f, "invoice"))}`;
  const wrong = await unlockPin(f);
  if (wrong) redirect(`${path}?error=${encodeURIComponent(wrong)}`);
  const { error } = await createClient().rpc("corp_invoice_pay", { p_invoice: str(f, "invoice") });
  revalidatePath("/entreprise", "layout");
  redirect(`${path}?${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : "Facture payée. Merci.")}`);
}
export async function cancelRequest(f: FormData) { await call("corp_request_cancel", { p_request: str(f, "request") }, "Demande annulée."); }
