"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

function done(path: string, key: "ok" | "error", msg: string): never {
  revalidatePath("/admin", "layout");
  redirect(`${path}${path.includes("?") ? "&" : "?"}${key}=${encodeURIComponent(msg)}`);
}
const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
const users = (f: FormData) => `/admin/utilisateurs?q=${encodeURIComponent(str(f, "q"))}`;

export async function closeSos(formData: FormData) {
  const { error } = await createClient().rpc("sec_sos_close", { p_id: str(formData, "id"), p_note: str(formData, "note") });
  if (error) done("/admin/securite", "error", frError(error));
  done("/admin/securite", "ok", "Alerte marquée comme traitée.");
}
export async function decideIncident(formData: FormData) {
  const { error } = await createClient().rpc("sec_decide", {
    p_incident: str(formData, "incident"), p_confirm: formData.get("decision") === "confirm", p_refund: Number(formData.get("refund") || 0),
    p_charge_driver: formData.get("charge") === "on", p_note: str(formData, "note"),
  });
  if (error) done("/admin/securite", "error", frError(error));
  done("/admin/securite", "ok", "Décision enregistrée, les personnes sont prévenues.");
}
export async function setBlocked(formData: FormData) {
  const block = formData.get("block") === "yes";
  const { error } = await createClient().rpc("sec_set_blocked", { p_profile: str(formData, "profile"), p_blocked: block, p_reason: str(formData, "reason") || null });
  if (error) done(users(formData), "error", frError(error));
  done(users(formData), "ok", block ? "Compte bloqué." : "Compte débloqué.");
}
export async function setRole(formData: FormData) {
  const { error } = await createClient().rpc("decide_role", { p_profile: str(formData, "profile"), p_role: str(formData, "role"), p_decision: str(formData, "decision"), p_reason: str(formData, "reason") || null });
  if (error) done(users(formData), "error", frError(error));
  done(users(formData), "ok", "Rôle mis à jour.");
}

export async function renameUser(formData: FormData) {
  const { error } = await createClient().rpc("sec_rename", { p_profile: str(formData, "profile"), p_name: str(formData, "name"), p_reason: str(formData, "reason") });
  if (error) done(users(formData), "error", frError(error));
  done(users(formData), "ok", "Nom corrigé, la personne est prévenue.");
}
