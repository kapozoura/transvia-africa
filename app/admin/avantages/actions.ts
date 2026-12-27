"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const HERE = "/admin/avantages";
const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
const num = (f: FormData, k: string) => (str(f, k) === "" ? null : Math.round(Number(str(f, k).replace(/\s/g, ""))));

async function call(fn: string, args: Record<string, unknown>, ok: string, keep = "") {
  const { error } = await createClient().rpc(fn, args);
  revalidatePath(HERE);
  redirect(`${HERE}?${error ? `${keep}error` : "ok"}=${encodeURIComponent(error ? frError(error) : ok)}`);
}
export async function saveCode(f: FormData) {
  const id = str(f, "id") || null, percent = str(f, "kind") === "percent";
  await call("adv_code_save", {
    p_id: id, p_code: str(f, "code"), p_name: str(f, "name"), p_percent: percent ? num(f, "value") : null, p_amount: percent ? null : num(f, "value"), p_max: num(f, "max"), p_min: num(f, "min"), p_services: f.getAll("service").map(String),
    p_first: f.get("first") === "on", p_person: num(f, "person"), p_budget: num(f, "budget"), p_from: str(f, "from") || null, p_to: str(f, "to") || null, p_listed: f.get("listed") === "on",
  }, "Brouillon enregistré. Envoyez-le en validation quand il est prêt.", id ? `modifier=${id}&` : "");
}
export async function submitCode(f: FormData) { await call("adv_code_submit", { p_id: str(f, "id") }, "Code envoyé au Fondateur pour validation."); }
export async function decideCode(f: FormData) { const y = str(f, "answer") === "oui"; await call("adv_code_decide", { p_id: str(f, "id"), p_accept: y, p_note: str(f, "note") || null }, y ? "Code lancé : il marche dès sa date de début." : "Code refusé."); }
export async function stopCode(f: FormData) { await call("adv_code_stop", { p_id: str(f, "id") }, "Code arrêté. Les réductions déjà données restent acquises."); }
export async function saveSettings(f: FormData) {
  await call("adv_settings_save", { p_points: f.get("points") === "on", p_ref: f.get("ref") === "on", p_sponsor: num(f, "sponsor"), p_friend: num(f, "friend"), p_min: num(f, "min"), p_max: num(f, "max"), p_budget: num(f, "budget") }, "Réglages enregistrés.");
}
