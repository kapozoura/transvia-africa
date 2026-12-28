"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
// Toutes les décisions reviennent sur la fiche. Les règles restent dans la base, les mêmes que pour les listes.
async function call(f: FormData, fn: string, args: Record<string, unknown>, ok: string | ((data: unknown) => string)): Promise<never> {
  const id = str(f, "profile");
  const { data, error } = await createClient().rpc(fn, args);
  revalidatePath("/admin", "layout");
  const text = error ? frError(error) : typeof ok === "string" ? ok : ok(data);
  redirect(`${/^[0-9a-f-]{36}$/.test(id) ? `/admin/dossier/${id}` : "/admin/partenaires"}?${error ? "error" : "ok"}=${encodeURIComponent(text)}`);
}
const reason = (f: FormData) => str(f, "reason") || null;

export async function acceptAll(f: FormData) { await call(f, "dossier_accept", { p_id: str(f, "profile") }, (d) => `Accepté : ${d}. La personne est prévenue.`); }
export async function decideIdentity(f: FormData) { const v = str(f, "decision"); await call(f, "decide_identity", { p_profile: str(f, "profile"), p_decision: v, p_reason: reason(f) }, v === "verifie" ? "Identité validée." : "Identité refusée, la personne est prévenue."); }
export async function decideRole(f: FormData) { const v = str(f, "decision"); await call(f, "decide_role", { p_profile: str(f, "profile"), p_role: str(f, "role"), p_decision: v, p_reason: reason(f) }, v === "actif" ? "Rôle activé." : "Décision enregistrée, la personne est prévenue."); }
export async function refuseDoc(f: FormData) { await call(f, "dossier_doc_refuse", { p_doc: str(f, "doc"), p_reason: str(f, "reason") }, "Pièce refusée : la personne sait quoi refaire."); }
export async function acceptDoc(f: FormData) { await call(f, "doc_decide", { p_id: str(f, "doc"), p_accept: true, p_reason: null }, "Document renouvelé accepté."); }
export async function addNote(f: FormData) { await call(f, "dossier_note", { p_id: str(f, "profile"), p_text: str(f, "text") }, "Note ajoutée."); }
const VEHICLE: Record<string, [string, string, string]> = { autocar: ["bus_approve_vehicle", "p_vehicle", "p_approved"], vtc: ["vtc_approve_vehicle", "p_vehicle", "p_approved"], covoiturage: ["carpool_vehicle_approve", "p_vehicle", "p_ok"], fret: ["fret_approve_truck", "p_truck", "p_approved"], location: ["rental_decide_vehicle", "p_vehicle", "p_accept"] };
export async function decideVehicle(f: FormData) {
  const v = VEHICLE[str(f, "kind")], ok = str(f, "decision") === "oui";
  if (!v) redirect("/admin/partenaires");
  await call(f, v[0], { [v[1]]: str(f, "vehicle"), [v[2]]: ok, ...(str(f, "kind") === "location" ? { p_reason: reason(f) } : {}) }, ok ? "Véhicule approuvé." : "Approbation retirée ou annonce refusée.");
}
