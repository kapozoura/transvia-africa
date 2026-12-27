"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
async function call(path: string, fn: string, args: Record<string, unknown>, ok: string): Promise<never> {
  const { error } = await createClient().rpc(fn, args);
  revalidatePath(path);
  redirect(error || ok ? `${path}?${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : ok)}` : path);
}
export async function sendIdea(f: FormData) { await call("/idees", "idea_send", { p_topic: str(f, "topic"), p_body: str(f, "body") }, "Merci ! Votre idée est envoyée à l'équipe Transvia."); }
export async function voteIdea(f: FormData) { await call("/idees", "idea_vote", { p_id: str(f, "id") }, ""); }
export async function decideIdea(f: FormData) { await call("/admin/idees", "idea_decide", { p_id: str(f, "id"), p_status: str(f, "status"), p_answer: str(f, "answer"), p_published: f.get("published") === "on" }, "Réponse enregistrée."); }
