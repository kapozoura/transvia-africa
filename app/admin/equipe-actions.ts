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
export async function setCountry(f: FormData) { const open = str(f, "open") === "oui"; await call("/admin/pays", "country_set", { p_code: str(f, "code"), p_open: open }, (n) => (open ? `${n} est ouvert : ses villes apparaissent sur le site.` : `${n} est fermé : plus aucune nouvelle réservation. Ce qui est engagé continue.`)); }
export async function setNumbers(f: FormData) { await call("/admin/pays", "country_numbers", { p_code: str(f, "code"), p_numbers: Object.fromEntries(["urgences", "police", "gendarmerie", "pompiers", "medical"].map((k) => [k, str(f, k)])) }, () => "Numéros de secours enregistrés."); }
export async function setDistance(f: FormData) { await call("/admin/pays", "country_distance", { p_a: str(f, "a"), p_b: str(f, "b"), p_km: num(f, "km") }, () => "Distance enregistrée."); }
export async function markLaunch(f: FormData) { const done = str(f, "done") === "oui"; await call("/admin/ouverture", "launch_mark", { p_key: str(f, "key"), p_done: done, p_note: str(f, "note") }, () => (done ? "C'est noté." : "Remis dans la liste à faire.")); }
export async function decidePayment(f: FormData) { const ok = str(f, "answer") === "oui"; await call("/admin/paiements", "pay_decide", { p_id: str(f, "id"), p_ok: ok, p_note: str(f, "note") }, () => (ok ? "C'est validé." : "C'est noté.")); }
export async function setPayMode(f: FormData) { const m = str(f, "mode"); await call("/admin/paiements", "pay_mode_set", { p_mode: m }, () => (m === "ferme" ? "Recharges et retraits fermés." : "Recharges et retraits rouverts en essai.")); }
export async function setSim(f: FormData) { const on = str(f, "on") === "oui"; await call("/admin/retours", "sim_set", { p_on: on }, () => (on ? "Les partenaires d'essai répondent de nouveau." : "Les partenaires d'essai ne répondent plus.")); }
export async function fixError(f: FormData) { await call("/admin/retours", "err_fix", { p_id: Number(str(f, "id")) }, () => "Panne marquée réglée."); }
