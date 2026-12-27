"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const HERE = "/admin/croissance";
const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
const num = (f: FormData, k: string) => Math.round(Number(str(f, k).replace(/\s/g, "") || 0));
const go = (key: "ok" | "error", msg: string, extra = ""): never => redirect(`${HERE}?${extra}${key}=${encodeURIComponent(msg)}`);

async function call(fn: string, args: Record<string, unknown>, ok: string | ((d: unknown) => string)) {
  const { data, error } = await createClient().rpc(fn, args);
  revalidatePath(HERE);
  if (error) go("error", frError(error));
  go("ok", typeof ok === "string" ? ok : ok(data));
}
export async function saveCampaign(f: FormData) {
  const id = str(f, "id") || null, audience = str(f, "audience");
  const value = audience === "clients" ? str(f, "client_service") : audience === "role" ? str(f, "role") : null;
  const supabase = createClient();
  const { error } = await supabase.rpc("growth_save", { p_id: id, p_name: str(f, "name"), p_code: str(f, "code"), p_page: str(f, "page"), p_audience: audience, p_value: value, p_title: str(f, "title"), p_body: str(f, "body"), p_cost: num(f, "cost") });
  revalidatePath(HERE);
  if (error) go("error", frError(error), id ? `modifier=${id}&` : "");
  const n = audience === "lien" ? null : (await supabase.rpc("growth_count", { p_audience: audience, p_value: value })).data;
  go("ok", `Brouillon enregistré.${n === null ? "" : ` ${n} personne(s) recevraient le message aujourd'hui.`} Envoyez-le en validation quand il est prêt.`);
}
export async function submitCampaign(f: FormData) { await call("growth_submit", { p_id: str(f, "id") }, "Campagne envoyée au Fondateur pour validation."); }
export async function decideCampaign(f: FormData) { const y = str(f, "answer") === "oui"; await call("growth_decide", { p_id: str(f, "id"), p_accept: y, p_note: str(f, "note") || null }, (n) => (y ? `Campagne lancée : le lien est actif, ${n} message(s) envoyé(s).` : "Campagne refusée.")); }
export async function stopCampaign(f: FormData) { await call("growth_stop", { p_id: str(f, "id") }, "Campagne terminée. Ses résultats restent visibles."); }
export async function costCampaign(f: FormData) { await call("growth_cost", { p_id: str(f, "id"), p_cost: num(f, "cost") }, "Coût enregistré."); }
