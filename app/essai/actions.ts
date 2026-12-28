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
