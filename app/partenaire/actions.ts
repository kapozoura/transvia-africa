"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { jobOf } from "@/lib/partenaires";
import { createClient } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
async function call(f: FormData, fn: string, args: (role: string) => Record<string, unknown>, ok: string, home = false): Promise<never> {
  const role = jobOf(str(f, "role"))?.role;
  if (!role) redirect("/partenaire");
  const { error } = await createClient().rpc(fn, args(role));
  const path = home && !error ? "/partenaire" : `/partenaire/${role}`;
  revalidatePath(path);
  redirect(ok || error ? `${path}?${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : ok)}` : path);
}
export async function startJob(f: FormData) { await call(f, "partner_start", (r) => ({ p_role: r }), ""); }
export async function stopJob(f: FormData) { await call(f, "partner_stop", (r) => ({ p_role: r }), "Démarche retirée de votre liste.", true); }
export async function sendIdentity(f: FormData) { await call(f, "submit_identity", () => ({ p_doc_type: str(f, "doc_type"), p_doc_number: str(f, "doc_number") }), "Pièce d'identité envoyée : elle sera examinée par l'équipe Transvia."); }
export async function askRole(f: FormData) { await call(f, "request_role", (r) => ({ p_role: r, p_documents: [] }), "Demande envoyée : l'équipe Transvia va la valider."); }
