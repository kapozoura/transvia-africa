"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
async function call(fn: string, args: Record<string, unknown>, ok: string): Promise<never> {
  const { error } = await createClient().rpc(fn, args);
  revalidatePath("/favoris");
  redirect(`/favoris?${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : ok)}`);
}
export async function saveFavorite(f: FormData) {
  const city = str(f, "city");
  await call("fav_save", {
    p_id: str(f, "id") || null, p_kind: str(f, "kind"), p_name: str(f, "name"), p_phone: str(f, "phone") || null, p_city: city || null, p_zone: (city === "Abidjan" ? str(f, "zone") : str(f, "zone_other")) || null,
    p_address: str(f, "address") || null, p_landmark: str(f, "landmark") || null,
  }, "Favori enregistré.");
}
export async function removeFavorite(f: FormData) { await call("fav_remove", { p_id: str(f, "id") }, "Favori retiré."); }
