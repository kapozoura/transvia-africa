"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

export async function testIdentity() {
  const { error } = await createClient().rpc("guide_identity");
  revalidatePath("/", "layout");
  redirect(`/essai?${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : "Identité d'essai activée.")}`);
}
export async function toggleSpace(f: FormData) {
  const role = String(f.get("role") ?? ""), open = f.get("on") === "oui", only = f.get("metier") === role ? `metier=${encodeURIComponent(role)}&` : "";
  const { error } = await createClient().rpc(open ? "space_open" : "space_close", { p_role: role });
  revalidatePath("/", "layout");
  redirect(`/essai?${only}${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : open ? "Espace d'essai ouvert." : "Espace d'essai fermé.")}#partenaire`);
}
