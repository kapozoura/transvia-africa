"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
async function call(fn: string, args: Record<string, unknown>, ok: string): Promise<never> {
  const { error } = await createClient().rpc(fn, args);
  revalidatePath("/prevenez-moi");
  redirect(`/prevenez-moi?${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : ok)}`);
}
export async function saveWish(f: FormData) {
  const rent = str(f, "type") === "location";
  await call("wish_save", { p_kind: rent ? "location" : "trajet", p_from: str(f, "de"), p_to: rent ? null : str(f, "a"), p_day: str(f, "jour") || null, p_end: rent ? str(f, "fin") || null : null }, "C'est noté : nous vous préviendrons.");
}
export async function removeWish(f: FormData) { await call("wish_remove", { p_id: str(f, "id") }, "Recherche retirée."); }
