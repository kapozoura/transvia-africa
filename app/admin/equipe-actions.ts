"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { STAFF_LABELS } from "@/lib/pilotage";
import { fcfa } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
const num = (f: FormData, k: string) => Math.round(Number(str(f, k).replace(/\s/g, "")));

async function call(path: string, fn: string, args: Record<string, unknown>, ok: (data: unknown) => string) {
  const { data, error } = await createClient().rpc(fn, args);
  revalidatePath("/admin", "layout");
  redirect(`${path}?${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : ok(data))}`);
}
const signed = (f: FormData) => Math.abs(num(f, "amount")) * (str(f, "sense") === "reprise" ? -1 : 1);

export async function fund(f: FormData) { await call("/admin/finance", "fin_fund", { p_amount: signed(f), p_reason: str(f, "reason") }, (n) => `C'est fait. Budget de l'équipe : ${fcfa(Number(n))}.`); }
export async function setCredit(f: FormData) { const n = str(f, "answer") === "non" ? 0 : num(f, "limit"); await call("/admin/finance", "corp_credit_set", { p_company: str(f, "company"), p_limit: n, p_note: str(f, "note") || null }, () => (n > 0 ? `Plafond de ${fcfa(n)} accordé, l'entreprise est prévenue.` : "C'est fait, l'entreprise est prévenue.")); }
export async function pay(f: FormData) { const n = signed(f); await call("/admin/versements", "fin_pay", { p_email: str(f, "email"), p_amount: n, p_reason: str(f, "reason") }, (who) => (n > 0 ? `${fcfa(n)} versés à ${who}.` : `${fcfa(-n)} repris à ${who}.`)); }
export async function setAccess(f: FormData) { const r = str(f, "role") || null; await call("/admin/fondateur", "team_set", { p_email: str(f, "email"), p_role: r }, (who) => (r ? `${who} a maintenant l'accès ${STAFF_LABELS[r] ?? r}.` : `${who} ne fait plus partie de l'équipe.`)); }
export async function sendMessage(f: FormData) {
  const t = str(f, "target");
  await call("/admin/ecrire", "team_send", { p_target: t, p_value: t === "role" ? str(f, "role") : str(f, "email"), p_title: str(f, "title"), p_body: str(f, "body") }, (n) => `Message envoyé à ${n} personne(s).`);
}
