"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { fcfa } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

async function call(fn: string, args: Record<string, unknown>, ok: (data: unknown) => string) {
  const { data, error } = await createClient().rpc(fn, args);
  revalidatePath("/avantages");
  redirect(`/avantages?${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : ok(data))}`);
}
export async function convertPoints(f: FormData) { await call("adv_convert", { p_points: Math.round(Number(f.get("points"))) }, (n) => `${fcfa(Number(n))} ajoutés à votre Wallet.`); }
export async function addSponsor(f: FormData) { await call("adv_set_sponsor", { p_code: String(f.get("code") ?? "") }, (who) => `C'est noté : ${who} est votre parrain.`); }
