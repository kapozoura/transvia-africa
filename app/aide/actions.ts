"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

function done(path: string, key: "ok" | "error", msg: string): never {
  revalidatePath("/aide");
  revalidatePath("/admin/messages");
  redirect(`${path}?${key}=${encodeURIComponent(msg)}`);
}
const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
const back = (f: FormData) => (str(f, "from") === "admin" ? "/admin/messages" : "/aide");

export async function createTicket(formData: FormData) {
  const { data, error } = await createClient().rpc("sup_create", {
    p_category: str(formData, "category"), p_message: str(formData, "message"), p_service_ref: str(formData, "service_ref") || null,
    p_name: str(formData, "name") || null, p_contact: str(formData, "contact") || null,
  });
  if (error) done("/aide", "error", frError(error));
  done("/aide", "ok", `Message envoyé. Votre numéro de demande : ${data}.`);
}
export async function replyTicket(formData: FormData) {
  const { error } = await createClient().rpc("sup_reply", { p_ticket: str(formData, "ticket"), p_message: str(formData, "message") });
  if (error) done(back(formData), "error", frError(error));
  done(back(formData), "ok", "Message envoyé.");
}
export async function closeTicket(formData: FormData) {
  const { error } = await createClient().rpc("sup_close", { p_ticket: str(formData, "ticket") });
  if (error) done(back(formData), "error", frError(error));
  done(back(formData), "ok", "Demande terminée.");
}
